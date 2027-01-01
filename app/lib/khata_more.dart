import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'khata_data.dart';
import 'sheet.dart';
import 'theme.dart';
import 'wallet.dart';
import 'lang.dart';

const _monS = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
const _monF = ['जनवरी', 'फ़रवरी', 'मार्च', 'अप्रैल', 'मई', 'जून', 'जुलाई', 'अगस्त', 'सितंबर', 'अक्टूबर', 'नवंबर', 'दिसंबर'];
const _wk = ['सो', 'मं', 'बु', 'गु', 'शु', 'श', 'र'];
Color get _red => B.dark ? const Color(0xFFF07B6E) : const Color(0xFFC8432F);
Color get _green => B.dark ? const Color(0xFF6FD39B) : const Color(0xFF1F8A4C);

/// "1 जन · 1:26 सुबह"
String stamp(DateTime t) => '${t.day} ${_monS[t.month - 1]} · ${hhmm(t)}';
String _ds(DateTime t) => '${t.day} ${_monS[t.month - 1]}';
String _dsy(DateTime t) => '${t.day} ${_monS[t.month - 1]} ${t.year}';

/// फ़ोटो पर 🔔 का निशान
Widget remBadge(Widget avatar, bool on) => !on
    ? avatar
    : Stack(clipBehavior: Clip.none, children: [
        avatar,
        Positioned(
          right: -3,
          top: -3,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(color: B.gold, shape: BoxShape.circle, border: Border.all(color: B.ink, width: 2)),
            child: Icon(Icons.notifications_rounded, size: 10, color: B.onGold),
          ),
        ),
      ]);

Widget _head(BuildContext context, String title, {String sub = '', VoidCallback? onClose}) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 6, 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: B.gold2, fontSize: 17, fontWeight: FontWeight.w800)),
            if (sub.isNotEmpty) Text(sub, style: TextStyle(color: B.dim, fontSize: 12)),
          ]),
        ),
        closeX(context, onTap: onClose),
      ]),
    );

// ═════════════ याद दिलाने का कैलेंडर ═════════════
class ReminderSheet extends StatefulWidget {
  final KCustomer c;
  final Khata k;
  final VoidCallback? onDone; // पॉपअप में: Navigator की जगह
  final bool compact;
  const ReminderSheet({super.key, required this.c, required this.k, this.onDone, this.compact = false});
  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<ReminderSheet> {
  KCustomer get c => widget.c;
  late DateTime month;
  final sel = <int, Map<String, dynamic>>{}; // दिन (आधी रात ms) → {h, mi, m}
  int? active;
  String defMsg = '';
  final msgC = TextEditingController();

  static int _key(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    month = DateTime(n.year, n.month);
    for (final r in c.upcoming) {
      final t = DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt());
      sel[_key(t)] = {'h': t.hour, 'mi': t.minute, 'm': '${r['m'] ?? ''}'};
    }
    Wallet.load().then((w) {
      final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
      if (mounted) setState(() => defMsg = Khata.defaultMsg(c, shop, w.cur?.upi ?? ''));
    });
  }

  void _activate(int? k) {
    if (active != null && sel.containsKey(active)) sel[active]!['m'] = msgC.text.trim() == defMsg.trim() ? '' : msgC.text.trim();
    active = k;
    if (k != null) {
      final m = '${sel[k]!['m']}';
      msgC.text = m.isEmpty ? defMsg : m;
    }
  }

  void _tap(DateTime d) {
    final k = _key(d);
    setState(() {
      if (!sel.containsKey(k)) {
        sel[k] = {'h': 10, 'mi': 0, 'm': ''};
        _activate(k);
      } else if (active == k) {
        sel.remove(k);
        active = null;
      } else {
        _activate(k);
      }
    });
  }

  Future<void> _time() async {
    if (active == null) return;
    final s = sel[active]!;
    if (widget.compact) {
      // पॉपअप छोटा है — टैप करते ही अगला समय
      const pre = [(9, 0), (10, 0), (13, 0), (16, 0), (18, 0), (20, 0)];
      final i = pre.indexWhere((p) => p.$1 == s['h'] && p.$2 == s['mi']);
      final n = pre[(i + 1) % pre.length];
      setState(() {
        s['h'] = n.$1;
        s['mi'] = n.$2;
      });
      return;
    }
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s['h'] as int, minute: s['mi'] as int));
    if (t == null) return;
    setState(() {
      s['h'] = t.hour;
      s['mi'] = t.minute;
    });
  }

  Future<void> _save() async {
    _activate(active);
    final keep = c.rems.where((r) => !c.upcoming.contains(r)).toList(); // बीती हुई रहने दें
    c.rems = [
      ...keep,
      for (final e in sel.entries)
        {
          't': DateTime.fromMillisecondsSinceEpoch(e.key).add(Duration(hours: e.value['h'] as int, minutes: e.value['mi'] as int)).millisecondsSinceEpoch,
          'm': e.value['m'],
        }
    ];
    await widget.k.save();
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1;
    final keys = sel.keys.toList()..sort();
    return Scaffold(
      backgroundColor: B.ink,
      body: Column(children: [
        _head(context, L('🔔 याद दिलाएँ', '🔔 Remind'), sub: '${c.name} · ${rs(c.bal.abs())} ${c.bal >= 0 ? 'बाकी' : 'देने हैं'}', onClose: widget.onDone),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
              child: Column(children: [
                Row(children: [
                  IconButton(
                    onPressed: (month.year == n.year && month.month == n.month) ? null : () => setState(() => month = DateTime(month.year, month.month - 1)),
                    icon: Icon(Icons.chevron_left_rounded, color: B.gold2),
                  ),
                  Expanded(child: Text('${_monF[month.month - 1]} ${month.year}', textAlign: TextAlign.center, style: TextStyle(color: B.txt, fontSize: 16, fontWeight: FontWeight.w700))),
                  IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month + 1)), icon: Icon(Icons.chevron_right_rounded, color: B.gold2)),
                ]),
                Row(children: [for (final w in _wk) Expanded(child: Center(child: Text(w, style: TextStyle(color: B.dim, fontSize: 12))))]),
                const SizedBox(height: 4),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: 1.08,
                  children: [
                    for (var i = 0; i < lead; i++) const SizedBox(),
                    for (var d = 1; d <= days; d++) _day(DateTime(month.year, month.month, d), today),
                  ],
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(sel.isEmpty ? L('तारीख़ों पर टैप करें — एक से ज़्यादा चुन सकते हैं', 'Tap dates — you can pick many') : L('चुनी गई तारीख़ पर दोबारा टैप करें तो हट जाएगी', 'Tap a chosen date again to remove it'),
                textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 12)),
            if (keys.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final k in keys)
                  GestureDetector(
                    onTap: () => setState(() => _activate(k)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: active == k ? B.gold : B.panel2,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: active == k ? B.gold : B.line),
                      ),
                      child: Text(
                        '${_ds(DateTime.fromMillisecondsSinceEpoch(k))} · ${hhmm(DateTime(2000, 1, 1, sel[k]!['h'] as int, sel[k]!['mi'] as int))}',
                        style: TextStyle(color: active == k ? B.onGold : B.txt, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ]),
            ],
            if (active != null && sel.containsKey(active)) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.goldDeep)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text('${_dsy(DateTime.fromMillisecondsSinceEpoch(active!))} का संदेश', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    InkWell(
                      onTap: _time,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          Icon(Icons.schedule_rounded, size: 15, color: B.gold2),
                          const SizedBox(width: 4),
                          Text(hhmm(DateTime(2000, 1, 1, sel[active]!['h'] as int, sel[active]!['mi'] as int)), style: TextStyle(color: B.txt, fontSize: 12.5)),
                        ]),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  TextField(
                    controller: msgC,
                    maxLines: 5,
                    minLines: 3,
                    style: TextStyle(color: B.txt, fontSize: 13.5),
                    decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 4),
                  Text(L('इसी समय फ़ोन पर सूचना आएगी — "WhatsApp पर भेजें" दबाते ही ये संदेश तैयार मिलेगा', 'You get a phone notification at this time — tap "Send on WhatsApp" and this message is ready'), style: TextStyle(color: B.dim, fontSize: 11.5)),
                ]),
              ),
            ],
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: Text(sel.isEmpty ? L('कोई याद नहीं — सेव करें', 'No reminder — Save') : '✓ ${sel.length} याद सेट करें', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _day(DateTime d, DateTime today) {
    final past = d.isBefore(today);
    final k = _key(d);
    final on = sel.containsKey(k);
    final act = active == k;
    final isToday = d == today;
    return GestureDetector(
      onTap: past ? null : () => _tap(d),
      child: Container(
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? (act ? B.gold : B.gold.withValues(alpha: 0.28)) : null,
          shape: BoxShape.circle,
          border: isToday && !on ? Border.all(color: B.gold2) : (act ? Border.all(color: B.gold2, width: 2) : null),
        ),
        child: Text('${d.day}',
            style: TextStyle(
              color: past ? B.dim.withValues(alpha: 0.45) : (act ? B.onGold : B.txt),
              fontWeight: on || isToday ? FontWeight.w800 : FontWeight.w500,
              fontSize: 14,
            )),
      ),
    );
  }
}

// ═════════════ ग्राहक की पूरी जानकारी + विज़िटिंग कार्ड ═════════════
class CustomerProfile extends StatefulWidget {
  final KCustomer c;
  final Khata k;
  const CustomerProfile({super.key, required this.c, required this.k});
  @override
  State<CustomerProfile> createState() => _CustomerProfileState();
}

class _CustomerProfileState extends State<CustomerProfile> {
  KCustomer get c => widget.c;
  final card = GlobalKey();
  late final name = TextEditingController(text: c.name);
  late final phone = TextEditingController(text: c.phone);
  late final firm = TextEditingController(text: c.x['firm'] ?? '');
  late final phone2 = TextEditingController(text: c.x['phone2'] ?? '');
  late final email = TextEditingController(text: c.x['email'] ?? '');
  late final addr = TextEditingController(text: c.x['addr'] ?? '');
  late final gst = TextEditingController(text: c.x['gst'] ?? '');
  late final limit = TextEditingController(text: c.limit > 0 ? c.limit.toStringAsFixed(0) : '');
  late String cat = c.cat;
  bool dirty = false;

  void _ch(_) => setState(() => dirty = true);

  Future<void> _save({bool close = false}) async {
    c.name = name.text.trim().isEmpty ? c.name : name.text.trim();
    c.phone = phone.text.replaceAll(RegExp(r'\D'), '');
    c.cat = cat;
    c.x = {
      'firm': firm.text.trim(),
      'phone2': phone2.text.replaceAll(RegExp(r'\D'), ''),
      'email': email.text.trim(),
      'addr': addr.text.trim(),
      'gst': gst.text.trim().toUpperCase(),
    }..removeWhere((_, v) => v.isEmpty);
    c.limit = double.tryParse(limit.text.trim()) ?? 0;
    await widget.k.save();
    if (!mounted) return;
    setState(() => dirty = false);
    if (close) {
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('✓ जानकारी सेव हो गई', '✓ Details saved'))));
    }
  }

  String get _vcard => [
        'BEGIN:VCARD',
        'VERSION:3.0',
        'FN:${c.name}',
        if ((c.x['firm'] ?? '').isNotEmpty) 'ORG:${c.x['firm']}',
        if (c.phone.isNotEmpty) 'TEL;TYPE=CELL:${c.phone}',
        if ((c.x['phone2'] ?? '').isNotEmpty) 'TEL:${c.x['phone2']}',
        if ((c.x['email'] ?? '').isNotEmpty) 'EMAIL:${c.x['email']}',
        if ((c.x['addr'] ?? '').isNotEmpty) 'ADR:;;${c.x['addr']};;;;',
        if ((c.x['gst'] ?? '').isNotEmpty) 'NOTE:GSTIN ${c.x['gst']}',
        'END:VCARD',
      ].join('\n');

  Future<void> _shareCard() async {
    if (dirty) await _save();
    await Future.delayed(const Duration(milliseconds: 120));
    final ro = card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (ro == null) return;
    final img = await ro.toImage(pixelRatio: 3);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/card_${c.id}.png');
    await f.writeAsBytes(bd!.buffer.asUint8List());
    await Share.shareXFiles([XFile(f.path)], text: '${c.name}${(c.x['firm'] ?? '').isNotEmpty ? ' — ${c.x['firm']}' : ''}');
  }

  Widget _field(TextEditingController t, String label, IconData i, {TextInputType? kb, int lines = 1, String hint = ''}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: t,
          keyboardType: kb,
          maxLines: lines,
          onChanged: _ch,
          textCapitalization: kb == null ? TextCapitalization.words : TextCapitalization.none,
          style: TextStyle(color: B.txt),
          decoration: InputDecoration(labelText: label, hintText: hint, isDense: true, prefixIcon: Icon(i, size: 19, color: B.gold2)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final b = c.bal;
    final over = c.limit > 0 && b > c.limit;
    return Scaffold(
      backgroundColor: B.ink,
      body: Column(children: [
        _head(context, L('ग्राहक की जानकारी', 'Customer details')),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 16), children: [
            RepaintBoundary(key: card, child: _visitingCard()),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _pill(Icons.share_outlined, L('कार्ड भेजें', 'Send card'), _shareCard)),
              const SizedBox(width: 8),
              Expanded(child: _pill(Icons.picture_as_pdf_outlined, L('हिसाब PDF', 'Statement PDF'), () => shareStatement(context, c))),
              const SizedBox(width: 8),
              _round(Icons.call_outlined, c.phone.isEmpty ? null : () => AndroidIntent(action: 'android.intent.action.DIAL', data: 'tel:${c.phone}').launch()),
              const SizedBox(width: 8),
              _round(Icons.chat_outlined, c.phone.isEmpty ? null : () => launchUrl(Uri.parse(Khata.waLink(c, 'नमस्ते ${c.name} जी 🙏')), mode: LaunchMode.externalApplication)),
            ]),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: over ? _red : B.line)),
              child: Row(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(b >= 0 ? L('बाकी (लेने हैं)', 'Due (to get)') : 'देने हैं', style: TextStyle(color: B.dim, fontSize: 12)),
                  Text(rs(b.abs()), style: TextStyle(color: b > 0 ? _red : _green, fontSize: 20, fontWeight: FontWeight.w800)),
                ]),
                const Spacer(),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${c.live.length} लेन-देन', style: TextStyle(color: B.dim, fontSize: 12)),
                  if (over) Text(L('⚠ उधार सीमा पार', '⚠ Credit limit crossed'), style: TextStyle(color: _red, fontSize: 12.5, fontWeight: FontWeight.w700)),
                ]),
              ]),
            ),
            const SizedBox(height: 16),
            Text(L('जानकारी', 'Details'), style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            _field(name, 'नाम', Icons.person_outline_rounded),
            _field(firm, L('दुकान / फ़र्म का नाम', 'Shop / firm name'), Icons.storefront_outlined),
            _field(phone, L('मोबाइल', 'Mobile'), Icons.phone_android_rounded, kb: TextInputType.phone),
            _field(phone2, L('दूसरा नंबर', 'Second number'), Icons.phone_outlined, kb: TextInputType.phone),
            _field(email, L('ईमेल', 'Email'), Icons.mail_outline_rounded, kb: TextInputType.emailAddress),
            _field(addr, L('पता', 'Address'), Icons.location_on_outlined, lines: 2),
            _field(gst, L('GST नंबर', 'GST number'), Icons.receipt_long_outlined, kb: TextInputType.text, hint: '07ABCDE1234F1Z5'),
            _field(limit, L('उधार सीमा (₹) — इससे ऊपर जाए तो चेतावनी', 'Credit limit (₹) — warn above this'), Icons.speed_rounded, kb: TextInputType.number, hint: L('खाली = कोई सीमा नहीं', 'Empty = no limit')),
            Text('श्रेणी', style: TextStyle(color: B.dim, fontSize: 12.5)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final ct in widget.k.cats)
                ChoiceChip(
                  label: Text(ct.$2),
                  selected: cat == ct.$1,
                  showCheckmark: false,
                  selectedColor: B.gold,
                  backgroundColor: B.panel2,
                  labelStyle: TextStyle(color: cat == ct.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600),
                  onSelected: (_) => setState(() {
                    cat = ct.$1;
                    dirty = true;
                  }),
                ),
            ]),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: () => _save(close: true),
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: Text(L('✓ सेव करें', '✓ Save'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _pill(IconData i, String t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 44,
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, size: 18, color: B.gold2),
            const SizedBox(width: 6),
            Text(t, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 13)),
          ]),
        ),
      );

  Widget _round(IconData i, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Opacity(
          opacity: onTap == null ? 0.35 : 1,
          child: Container(width: 44, height: 44, decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14)), child: Icon(i, size: 19, color: B.gold2)),
        ),
      );

  Widget _visitingCard() {
    final f = c.x['firm'] ?? '';
    const ink = Color(0xFF1D1609);
    const sub = Color(0xFF6E5F43);
    Widget line(IconData i, String t) => t.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(i, size: 13, color: const Color(0xFF8A6A22)),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: const TextStyle(color: ink, fontSize: 12, height: 1.3))),
            ]),
          );
    return AspectRatio(
      aspectRatio: 1.75,
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFBF6EA), Color(0xFFF1E4C4)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFD6B25E), width: 1.2),
        ),
        child: Stack(children: [
          Positioned(left: 0, top: 18, bottom: 18, child: Container(width: 5, decoration: const BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.horizontal(right: Radius.circular(4))))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w800)),
                  if (f.isNotEmpty) Text(f, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: sub, fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  line(Icons.phone_android_rounded, [c.phone, c.x['phone2'] ?? ''].where((e) => e.isNotEmpty).join(' · ')),
                  line(Icons.mail_outline_rounded, c.x['email'] ?? ''),
                  line(Icons.location_on_outlined, c.x['addr'] ?? ''),
                  if ((c.x['gst'] ?? '').isNotEmpty) line(Icons.receipt_long_outlined, 'GST: ${c.x['gst']}'),
                ]),
              ),
              const SizedBox(width: 8),
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                  child: QrImageView(data: _vcard, size: 84, padding: EdgeInsets.zero, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: ink), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: ink)),
                ),
                const SizedBox(height: 4),
                Text(L('स्कैन — नंबर सेव', 'Scan — save number'), style: TextStyle(color: sub, fontSize: 9.5)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ═════════════ हिसाब पर्ची (PDF) ═════════════
Future<void> shareStatement(BuildContext context, KCustomer c) async {
  final msgr = ScaffoldMessenger.of(context);
  msgr.showSnackBar(SnackBar(content: Text(L('PDF बन रहा है…', 'Making PDF…')), duration: Duration(seconds: 1)));
  try {
    final w = await Wallet.load();
    final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'मेरी दुकान';
    final es = [...c.live]..sort((a, b) => a.bd != b.bd ? a.bd.compareTo(b.bd) : a.t.compareTo(b.t));
    const W = 1240.0, H = 1754.0, per = 26;
    final pages = <Uint8List>[];
    double run = 0;
    final total = es.isEmpty ? 1 : (es.length / per).ceil();
    for (var p = 0; p < total; p++) {
      final rec = ui.PictureRecorder();
      final cv = Canvas(rec);
      cv.drawRect(const Rect.fromLTWH(0, 0, W, H), Paint()..color = Colors.white);
      void t(String s, double x, double y, double size, {Color col = const Color(0xFF1D1609), FontWeight fw = FontWeight.w500, TextAlign al = TextAlign.left, double maxW = 600}) {
        final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(fontSize: size, color: col, fontWeight: fw)), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
          ..layout(maxWidth: maxW);
        final dx = al == TextAlign.right ? x - tp.width : (al == TextAlign.center ? x - tp.width / 2 : x);
        tp.paint(cv, Offset(dx, y));
      }

      // ऊपर
      cv.drawRect(const Rect.fromLTWH(0, 0, W, 190), Paint()..color = const Color(0xFF1D1609));
      t(shop, 70, 50, 46, col: const Color(0xFFF0D999), fw: FontWeight.w800, maxW: 1000);
      t('हिसाब पर्ची', 70, 118, 28, col: Colors.white70);
      t('${_dsy(DateTime.now())} · पेज ${p + 1}/$total', W - 70, 124, 24, col: Colors.white70, al: TextAlign.right);
      t(c.name, 70, 230, 38, fw: FontWeight.w800, maxW: 700);
      final info = [c.x['firm'] ?? '', c.phone, if ((c.x['gst'] ?? '').isNotEmpty) 'GST ${c.x['gst']}'].where((e) => e.isNotEmpty).join(' · ');
      t(info, 70, 282, 24, col: const Color(0xFF6E5F43), maxW: 760);
      t(c.bal >= 0 ? 'कुल बाकी' : 'कुल देने हैं', W - 70, 226, 24, col: const Color(0xFF6E5F43), al: TextAlign.right);
      t(rs(c.bal.abs()), W - 70, 258, 44, col: c.bal > 0 ? const Color(0xFFC8432F) : const Color(0xFF1F8A4C), fw: FontWeight.w800, al: TextAlign.right);
      // तालिका
      const y0 = 360.0;
      cv.drawRect(const Rect.fromLTWH(50, y0, W - 100, 60), Paint()..color = const Color(0xFFF5EEDC));
      t('तारीख़', 70, y0 + 16, 24, fw: FontWeight.w700);
      t('विवरण', 260, y0 + 16, 24, fw: FontWeight.w700);
      t(c.uLabel, 860, y0 + 16, 24, fw: FontWeight.w700, al: TextAlign.right);
      t(c.mLabel, 1020, y0 + 16, 24, fw: FontWeight.w700, al: TextAlign.right);
      t('बाकी', W - 70, y0 + 16, 24, fw: FontWeight.w700, al: TextAlign.right);
      var y = y0 + 60;
      for (final e in es.skip(p * per).take(per)) {
        run += (e.k == 'u' ? e.a : -e.a) * (c.supplier ? -1 : 1);
        t(_dsy(e.billTime), 70, y + 15, 22);
        t(e.note.isEmpty ? (e.auto ? 'UPI से' : '—') : e.note, 260, y + 15, 22, col: const Color(0xFF6E5F43), maxW: 470);
        if (e.k == 'u') t(rs(e.a), 860, y + 15, 22, col: const Color(0xFFC8432F), fw: FontWeight.w700, al: TextAlign.right);
        if (e.k != 'u') t(rs(e.a), 1020, y + 15, 22, col: const Color(0xFF1F8A4C), fw: FontWeight.w700, al: TextAlign.right);
        t(rs(run.abs()), W - 70, y + 15, 22, fw: FontWeight.w700, al: TextAlign.right);
        y += 50;
        cv.drawLine(Offset(50, y), Offset(W - 50, y), Paint()..color = const Color(0xFFE8DFC8));
      }
      if (es.isEmpty) t('अभी कोई लेन-देन नहीं', W / 2, y + 30, 24, col: const Color(0xFF6E5F43), al: TextAlign.center);
      if (p == total - 1 && (w.cur?.upi ?? '').isNotEmpty && c.bal > 0) {
        t('भुगतान UPI: ${w.cur!.upi}', 70, H - 150, 26, fw: FontWeight.w700, maxW: 1000);
      }
      t('बोलो ऐप से बनी · धन्यवाद 🙏', W / 2, H - 80, 20, col: const Color(0xFF9A8B6C), al: TextAlign.center);
      final img = await rec.endRecording().toImage(W.toInt(), H.toInt());
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      pages.add(bd!.buffer.asUint8List());
    }
    final doc = pw.Document();
    for (final png in pages) {
      doc.addPage(pw.Page(pageFormat: pdf.PdfPageFormat.a4, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill)));
    }
    final dir = await getTemporaryDirectory();
    final safe = c.name.replaceAll(RegExp(r'[^\w\u0900-\u097F]+'), '_');
    final f = File('${dir.path}/हिसाब_$safe.pdf');
    await f.writeAsBytes(await doc.save());
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: '${c.name} जी — आपका हिसाब 🙏');
  } catch (e) {
    msgr.showSnackBar(SnackBar(content: Text('PDF नहीं बना: $e')));
  }
}

// ═════════════ पुराने बाकी — सबको एक साथ याद ═════════════
class BulkRemind extends StatefulWidget {
  final Khata k;
  const BulkRemind({super.key, required this.k});
  @override
  State<BulkRemind> createState() => _BulkRemindState();
}

class _BulkRemindState extends State<BulkRemind> {
  int days = 30;
  int after = 1; // कितने दिन बाद याद
  int hour = 10;
  final off = <String>{}; // जिन्हें हटाया

  List<KCustomer> get match {
    final cut = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    return widget.k.list.where((c) => !c.supplier && c.bal > 0 && c.last < cut).toList()..sort((a, b) => b.bal.compareTo(a.bal));
  }

  Widget _chips<T>(List<(T, String)> o, T cur, void Function(T) on) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final x in o)
          ChoiceChip(
            label: Text(x.$2),
            selected: cur == x.$1,
            showCheckmark: false,
            selectedColor: B.gold,
            backgroundColor: B.panel2,
            labelStyle: TextStyle(color: cur == x.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600),
            onSelected: (_) => setState(() => on(x.$1)),
          ),
      ]);

  Future<void> _save() async {
    final n = DateTime.now();
    final at = DateTime(n.year, n.month, n.day + after, hour).millisecondsSinceEpoch;
    var cnt = 0;
    for (final c in match) {
      if (off.contains(c.id)) continue;
      c.rems.removeWhere((r) => (r['t'] as num).toInt() == at);
      c.rems.add({'t': at, 'm': ''});
      cnt++;
    }
    await widget.k.save();
    if (!mounted) return;
    Navigator.pop(context, cnt);
  }

  @override
  Widget build(BuildContext context) {
    final m = match;
    final on = m.where((c) => !off.contains(c.id)).toList();
    final sum = on.fold<double>(0, (a, c) => a + c.bal);
    return Scaffold(
      backgroundColor: B.ink,
      body: Column(children: [
        _head(context, L('🔔 सबको एक साथ याद', '🔔 Remind everyone'), sub: L('जिनका बाकी पुराना हो गया', 'Whose dues are old')),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), children: [
            Text(L('कितने दिन से कोई लेन-देन नहीं?', 'No entry for how many days?'), style: TextStyle(color: B.dim, fontSize: 12.5)),
            const SizedBox(height: 6),
            _chips<int>([(7, L('7 दिन', '7 days')), (15, L('15 दिन', '15 days')), (30, L('30 दिन', '30 days')), (60, L('60 दिन', '60 days'))], days, (v) => days = v),
            const SizedBox(height: 12),
            Text(L('कब याद दिलाएँ?', 'When to remind?'), style: TextStyle(color: B.dim, fontSize: 12.5)),
            const SizedBox(height: 6),
            _chips<int>([(0, L('आज', 'Today')), (1, L('कल', 'Yesterday')), (3, L('3 दिन बाद', 'After 3 days')), (7, L('7 दिन बाद', 'After 7 days'))], after, (v) => after = v),
            const SizedBox(height: 6),
            _chips<int>([(10, L('सुबह 10', '10 AM')), (13, L('दोपहर 1', '1 PM')), (18, L('शाम 6', '6 PM')), (20, L('रात 8', '8 PM'))], hour, (v) => hour = v),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
              child: Text(m.isEmpty ? L('ऐसा कोई ग्राहक नहीं ✓', 'No such customer ✓') : '${on.length} ग्राहक · कुल ${rs(sum)} बाकी', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800)),
            ),
            for (final c in m)
              CheckboxListTile(
                value: !off.contains(c.id),
                onChanged: (v) => setState(() => v == true ? off.remove(c.id) : off.add(c.id)),
                activeColor: B.gold,
                checkColor: B.onGold,
                contentPadding: EdgeInsets.zero,
                title: Text(c.name, style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
                subtitle: Text('आख़िरी लेन-देन ${_dsy(DateTime.fromMillisecondsSinceEpoch(c.last))}', style: TextStyle(color: B.dim, fontSize: 11.5)),
                secondary: Text(rs(c.bal), style: TextStyle(color: _red, fontWeight: FontWeight.w800)),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: on.isEmpty ? null : _save,
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: Text('✓ ${on.length} को याद लगाएँ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
