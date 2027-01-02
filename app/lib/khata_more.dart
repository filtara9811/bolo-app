import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'bill.dart';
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
import 'native.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  (int, int) cnt = (0, 0);

  static int _key(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    month = DateTime(n.year, n.month);
    for (final r in c.upcoming) {
      final t = DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt());
      sel[_key(t)] = {'h': t.hour, 'mi': t.minute, 'm': '${r['m'] ?? ''}', 'a': [for (final a in (r['a'] as List? ?? [])) Map<String, dynamic>.from(a as Map)], 'v': r['v'] == true, if (r['sent'] != null) 'sent': r['sent'], if (r['rp'] != null) 'rp': r['rp'], if (r['on'] == false) 'on': false, if (r['ps'] == true) 'ps': true, if (r['t2'] != null) 't2': r['t2']};
    }
    Wallet.load().then((w) {
      final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
      if (mounted) setState(() => defMsg = Khata.defaultMsg(c, shop, w.cur?.upi ?? ''));
    });
    MsgCount.get().then((v) {
      if (mounted) setState(() => cnt = v);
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
        sel[k] = {'h': 10, 'mi': 0, 'm': '', 'a': <Map<String, dynamic>>[]};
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
          if ((e.value['a'] as List?)?.isNotEmpty ?? false) 'a': e.value['a'],
          if (e.value['v'] == true) 'v': true,
          if (e.value['sent'] != null) 'sent': e.value['sent'],
          if (e.value['rp'] != null) 'rp': e.value['rp'],
          if (e.value['on'] == false) 'on': false,
          if (e.value['ps'] == true) 'ps': true,
          if (e.value['t2'] != null) 't2': e.value['t2'],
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

  bool listening = false, speaking = false, recording = false;
  final rec = AudioRecorder();

  @override
  void dispose() {
    rec.dispose();
    Native.ttsStop();
    super.dispose();
  }
  DateTime? recStart;

  List<Map<String, dynamic>> get _att => (sel[active]!['a'] as List).cast<Map<String, dynamic>>();

  Widget _tool(IconData i, String tip, VoidCallback f, {bool hot = false, bool on = false}) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: f,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: 36,
            height: 36,
            margin: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(
              color: on ? const Color(0xFFD9433A) : (hot ? B.gold : B.panel2),
              shape: BoxShape.circle,
              boxShadow: hot ? [BoxShadow(color: B.gold.withValues(alpha: 0.35), blurRadius: 8)] : null,
            ),
            child: Icon(i, size: 18, color: on ? Colors.white : (hot ? B.onGold : B.gold2)),
          ),
        ),
      );

  Widget _pill(IconData i, String t, VoidCallback f, {bool hot = false, bool on = false}) => Expanded(
        child: InkWell(
          onTap: f,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: on ? const Color(0xFFD9433A) : (hot ? B.gold : B.panel2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? const Color(0xFFD9433A) : (hot ? B.gold : B.line)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(i, size: 17, color: on ? Colors.white : (hot ? B.onGold : B.gold2)),
              const SizedBox(width: 5),
              Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: on ? Colors.white : (hot ? B.onGold : B.txt), fontWeight: FontWeight.w700, fontSize: 12))),
            ]),
          ),
        ),
      );

  // ── ⋮ मेनू: बार-बार भेजें / रोकें / हटाएँ ──
  Future<void> _repMenu() async {
    if (active == null || !sel.containsKey(active)) {
      if (sel.isEmpty) return;
      setState(() => _activate((sel.keys.toList()..sort()).first));
    }
    final m = sel[active]!;
    const blue = Color(0xFF2E5FA8);
    final cur = m['rp'] != null && m['on'] != false ? '${m['rp']}' : '';
    String hm(int min) => hhmm(DateTime(2000, 1, 1, min ~/ 60, min % 60));
    final mor = (m['h'] as int) * 60 + (m['mi'] as int);
    final ev = (m['t2'] as int?) ?? 18 * 60;
    Widget item(String v, String icon, String t, String sub) => ListTile(
          dense: true,
          tileColor: cur == v ? blue.withValues(alpha: 0.08) : null,
          leading: Text(icon, style: const TextStyle(fontSize: 20)),
          title: Text(t, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 14)),
          subtitle: sub.isEmpty ? null : Text(sub, style: TextStyle(color: B.dim, fontSize: 11.5)),
          trailing: cur == v ? const Icon(Icons.check_rounded, color: blue) : null,
          onTap: () => Navigator.pop(context, v),
        );
    final v = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (d) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
              child: Row(children: [
                Text(L('बार-बार भेजें', 'Repeat'), style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(width: 6),
                Text(L('⭐ प्रीमियम', '⭐ Premium'), style: const TextStyle(color: Color(0xFFB8862B), fontSize: 11, fontWeight: FontWeight.w800)),
              ]),
            ),
            item('ms', '🌅', L('सुबह-शाम, रोज़', 'Morning & evening'), '${hm(mor)} · ${hm(ev)}'),
            item('d', '☀️', L('रोज़ एक बार', 'Once a day'), hm(mor)),
            item('h3', '⏱️', L('हर 3 घंटे', 'Every 3 hours'), L('सिर्फ़ दिन में (सुबह 9 से रात 9)', 'Daytime only (9 to 9)')),
            item('w', '📅', L('हर हफ़्ते', 'Weekly'), ''),
            item('m', '🗓️', L('हर महीने', 'Monthly'), ''),
            item('once', '1️⃣', L('सिर्फ़ एक बार', 'Only once'), ''),
            item('time', '🕐', L('सुबह का समय बदलें…', 'Change morning time…'), hm(mor)),
            if (cur == 'ms') item('time2', '🌇', L('शाम का समय बदलें…', 'Change evening time…'), hm(ev)),
            Divider(color: B.line, height: 10),
            item(m['ps'] == true ? 'resume' : 'pause', m['ps'] == true ? '▶️' : '⏸️', m['ps'] == true ? L('फिर चालू करें', 'Resume') : L('याद रोकें', 'Pause'), m['ps'] == true ? '' : L('बाद में फिर चालू कर सकते हैं', 'Resume any time')),
            ListTile(
              dense: true,
              leading: const Text('🗑️', style: TextStyle(fontSize: 20)),
              title: Text(L('सारी याद हटाएँ', 'Delete all reminders'), style: const TextStyle(color: Color(0xFFC0392B), fontWeight: FontWeight.w700, fontSize: 14)),
              onTap: () => Navigator.pop(d, 'del'),
            ),
            const SizedBox(height: 6),
          ]),
        ),
      ),
    );
    if (v == null || !mounted) return;
    if (v == 'time') return _time();
    if (v == 'time2') {
      final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: ev ~/ 60, minute: ev % 60));
      if (t != null) setState(() => m['t2'] = t.hour * 60 + t.minute);
      return;
    }
    setState(() {
      switch (v) {
        case 'once':
          m['on'] = false;
        case 'pause':
          m['ps'] = true;
        case 'resume':
          m.remove('ps');
        case 'del':
          sel.clear();
          active = null;
        default:
          m['rp'] = v;
          m.remove('on');
          m.remove('ps');
      }
    });
  }

  Widget _repeat() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(children: [
          Icon(Icons.mark_chat_read_outlined, size: 15, color: B.gold2),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${L('अब तक', 'Sent')} ${c.sent.length} ${L('बार भेजा', 'times')}  ·  ${L('इस महीने कुल', 'this month')} ${cnt.$1}',
                style: TextStyle(color: B.dim, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
        ]),
      );

  Widget _orderHint() {
    final m = sel[active]!;
    final a = (m['a'] as List).cast<Map>();
    final hasQr = a.any((x) => x['k'] == 'qr');
    final extras = a.where((x) => x['k'] != 'qr').length;
    final parts = [
      hasQr ? L('QR + संदेश', 'QR + text') : L('संदेश', 'Text'),
      if (m['v'] == true) L('आवाज़', 'voice'),
      if (extras > 0) extras > 1 ? L('1 फ़ाइल (हर बार अगली)', '1 file (next one each time)') : L('फ़ाइल', 'file'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text('${L('हर बार जाएगा:', 'Each time:')} ${parts.join('  →  ')}', style: TextStyle(color: B.gold2, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }

  Future<void> _sendNow() async {
    _activate(active);
    final m = sel[active]!;
    final r = {
      't': DateTime.fromMillisecondsSinceEpoch(active!).add(Duration(hours: m['h'] as int, minutes: m['mi'] as int)).millisecondsSinceEpoch,
      'm': m['m'],
      'a': m['a'],
      'v': m['v'] == true,
      if (m['rp'] != null) 'rp': m['rp'],
    };
    final ok = await sendReminder(context, widget.k, c, r);
    MsgCount.get().then((v) {
      if (mounted) setState(() => cnt = v);
    });
    if (!mounted) return;
    if (ok) {
      setState(() => m['sent'] = DateTime.now().millisecondsSinceEpoch);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('WhatsApp नहीं खुला — ग्राहक का नंबर देखें', 'WhatsApp did not open'))));
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData('text/plain');
    final t = d?.text ?? '';
    if (t.isEmpty) return;
    final sel0 = msgC.selection;
    final base = msgC.text;
    final at = sel0.isValid ? sel0.start : base.length;
    final end = sel0.isValid ? sel0.end : base.length;
    msgC.text = base.replaceRange(at, end, t);
    msgC.selection = TextSelection.collapsed(offset: at + t.length);
    setState(() {});
  }

  Future<void> _dictate() async {
    if (listening) {
      Native.stopListen();
      return;
    }
    setState(() => listening = true);
    final t = await Native.listen();
    if (!mounted) return;
    setState(() => listening = false);
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('आवाज़ नहीं आई — फिर से दबाएँ', 'No voice — try again'))));
      return;
    }
    final cur = msgC.text.trimRight();
    msgC.text = cur.isEmpty ? t : '$cur $t';
    msgC.selection = TextSelection.collapsed(offset: msgC.text.length);
    setState(() {});
  }

  Future<void> _listenMsg() async {
    if (speaking) {
      await Native.ttsStop();
      setState(() => speaking = false);
      return;
    }
    setState(() => speaking = true);
    await Native.tts(msgC.text.replaceAll('*', ''));
    Future.delayed(Duration(milliseconds: 600 + msgC.text.length * 70), () {
      if (mounted) setState(() => speaking = false);
    });
  }

  Future<String> _keep(String src, String ext) async {
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/rem_${DateTime.now().microsecondsSinceEpoch}.$ext');
    await File(src).copy(f.path);
    return f.path;
  }

  void _addAtt(Map<String, dynamic> a) {
    if ((a['k'] == 'qr' || a['k'] == 'pdf') && _att.any((x) => x['k'] == a['k'])) return;
    setState(() => _att.add(a));
  }

  Future<void> _addPhoto(bool video) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.photo_camera_outlined, color: B.gold2), title: Text(L('कैमरे से', 'Camera'), style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.camera)),
          ListTile(leading: Icon(Icons.photo_library_outlined, color: B.gold2), title: Text(L('गैलरी से', 'Gallery'), style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null) return;
    final x = video ? await ImagePicker().pickVideo(source: src, maxDuration: const Duration(minutes: 2)) : await ImagePicker().pickImage(source: src, imageQuality: 85, maxWidth: 1800);
    if (x == null) return;
    final ext = x.path.split('.').last.toLowerCase();
    _addAtt({'k': video ? 'vid' : 'img', 'p': await _keep(x.path, ext.length <= 4 ? ext : (video ? 'mp4' : 'jpg'))});
  }

  Future<void> _record() async {
    if (!await rec.hasPermission()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('माइक की अनुमति दें', 'Allow microphone'))));
      return;
    }
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/rem_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000), path: path);
    recStart = DateTime.now();
    setState(() => recording = true);
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (d) => StatefulBuilder(builder: (d, set) {
        Future.delayed(const Duration(seconds: 1), () {
          if (d.mounted) set(() {});
        });
        final sec = DateTime.now().difference(recStart!).inSeconds;
        return AlertDialog(
          backgroundColor: B.panel,
          title: Text(L('🎤 बोलिए…', '🎤 Speak…'), style: TextStyle(color: B.gold2)),
          content: Text('${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}', textAlign: TextAlign.center, style: TextStyle(color: B.txt, fontSize: 34, fontWeight: FontWeight.w800)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(L('रद्द करें', 'Cancel'), style: TextStyle(color: B.dim))),
            FilledButton(onPressed: () => Navigator.pop(d, true), style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD9433A)), child: Text(L('■ रोकें और जोड़ें', '■ Stop & add'))),
          ],
        );
      }),
    ).then((ok) async {
      final p = await rec.stop();
      setState(() => recording = false);
      final sec = DateTime.now().difference(recStart!).inSeconds;
      if (ok == true && p != null) _addAtt({'k': 'aud', 'p': p, 'n': '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}'});
    });
  }

  Future<void> _ttsAudio() async {
    final t = msgC.text.replaceAll('*', '').trim();
    if (t.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('आवाज़ बन रही है…', 'Making audio…')), duration: const Duration(seconds: 1)));
    final dir = await getApplicationDocumentsDirectory();
    final p = await Native.ttsFile(t, '${dir.path}/rem_tts_${DateTime.now().millisecondsSinceEpoch}.wav');
    if (!mounted) return;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('आवाज़ नहीं बनी — फ़ोन में हिंदी आवाज़ (Google TTS) चालू करें', 'Could not make audio'))));
      return;
    }
    _addAtt({'k': 'aud', 'p': p, 'n': L('लिखे की आवाज़', 'Text voice')});
  }

  Future<void> _addBill() async {
    final bb = await BillBook.load();
    final mine = bb.bills.where((x) => x.custId == c.id).toList()..sort((a, b) => b.t.compareTo(a.t));
    if (!mounted) return;
    if (mine.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L('इस ग्राहक का कोई बिल नहीं ("बिल बनाओ" में बनाएँ)', 'No bills for this customer'))));
      return;
    }
    final pick = await showModalBottomSheet<Bill>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final x in mine.take(20))
            ListTile(
              leading: Icon(Icons.receipt_long_outlined, color: B.gold2),
              title: Text('बिल #${x.no} · ${rs(x.total)}', style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
              subtitle: Text('${x.time.day}/${x.time.month} · ${x.lines.map((l) => l.name).take(3).join(', ')}', style: TextStyle(color: B.dim, fontSize: 12)),
              onTap: () => Navigator.pop(s, x),
            ),
        ]),
      ),
    );
    if (pick == null || !mounted) return;
    final path = await openSheet<String>(context, BillView(b: bb, bill: pick, pick: true), h: 0.96);
    if (path != null) _addAtt({'k': 'file', 'p': await _keep(path, 'pdf'), 'n': 'बिल #${pick.no}'});
  }

  Widget _attachments() {
    final a = _att;
    Widget tile(Map<String, dynamic> x) {
      final k = x['k'];
      final p = '${x['p'] ?? ''}';
      Widget inner;
      if (k == 'img' && File(p).existsSync()) {
        inner = Image.file(File(p), fit: BoxFit.cover, width: 62, height: 62, cacheWidth: 180);
      } else {
        final (ic, t, bg, fg) = switch (k) {
          'qr' => (Icons.qr_code_2_rounded, 'UPI QR', Colors.white, const Color(0xFF1D1609)),
          'pdf' => (Icons.picture_as_pdf_outlined, L('हिसाब', 'Ledger'), const Color(0xFFFDECEA), const Color(0xFFB3321F)),
          'file' => (Icons.receipt_long_outlined, '${x['n'] ?? 'बिल'}', const Color(0xFFFFF4DC), const Color(0xFF8A5A12)),
          'vid' => (Icons.videocam_outlined, L('वीडियो', 'Video'), const Color(0xFF2A2214), Colors.white),
          _ => (Icons.graphic_eq_rounded, '${x['n'] ?? ''}', const Color(0xFFE8F1FB), const Color(0xFF2E5FA8)),
        };
        inner = Container(
          color: bg,
          alignment: Alignment.center,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(ic, color: fg, size: 22),
            Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 9.5, fontWeight: FontWeight.w800)),
          ]),
        );
      }
      return Container(
        width: 62,
        height: 62,
        margin: const EdgeInsets.only(right: 7),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: B.line)),
        child: Stack(fit: StackFit.expand, children: [
          inner,
          Positioned(
            right: 2,
            top: 2,
            child: GestureDetector(
              onTap: () => setState(() => a.remove(x)),
              child: Container(width: 18, height: 18, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.close_rounded, size: 12, color: Colors.white)),
            ),
          ),
        ]),
      );
    }

    Widget add(IconData i, String t, VoidCallback f, {bool red = false}) => SizedBox(
          width: 62,
          child: GestureDetector(
            onTap: f,
            child: Column(children: [
              Container(
                width: 50,
                height: 46,
                decoration: BoxDecoration(color: red ? const Color(0xFFD9433A).withValues(alpha: 0.12) : B.panel2, borderRadius: BorderRadius.circular(12), border: Border.all(color: B.line)),
                child: Icon(i, size: 19, color: red ? const Color(0xFFD9433A) : B.gold2),
              ),
              const SizedBox(height: 3),
              Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 9.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(L('साथ में भेजें', 'Send along'), style: TextStyle(color: B.dim, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      if (a.isNotEmpty) SizedBox(height: 62, child: ListView(scrollDirection: Axis.horizontal, children: [for (final x in a) tile(x)])),
      if (a.isNotEmpty) const SizedBox(height: 8),
      SizedBox(
        height: 70,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          add(Icons.qr_code_2_rounded, 'UPI QR', () => _addAtt({'k': 'qr'})),
          add(Icons.picture_as_pdf_outlined, L('हिसाब', 'Ledger'), () => _addAtt({'k': 'pdf'})),
          add(Icons.receipt_long_outlined, L('बिल', 'Bill'), _addBill),
          add(Icons.image_outlined, L('फ़ोटो', 'Photo'), () => _addPhoto(false)),
          add(Icons.videocam_outlined, L('वीडियो', 'Video'), () => _addPhoto(true)),
          add(Icons.mic_rounded, L('रिकॉर्ड', 'Record'), _record, red: true),
        ]),
      ),
      if (a.any((x) => x['k'] == 'qr' || x['k'] == 'pdf'))
        Padding(padding: const EdgeInsets.only(top: 5), child: Text(L('QR और हिसाब भेजते समय ताज़ा बनेंगे', 'QR & ledger are made fresh when sending'), style: TextStyle(color: B.dim, fontSize: 10.5))),
    ]);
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
        if (c.bal <= 0 && !c.supplier)
          Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFE09A1B).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE09A1B))),
            child: Text(
              c.bal < 0 ? L('ध्यान दें: इस ग्राहक के ${rs(-c.bal)} आपकी तरफ़ जमा हैं — पैसे माँगने वाला संदेश नहीं जाएगा', 'Note: you owe this customer ${rs(-c.bal)}') : L('इस ग्राहक पर अभी कुछ बाकी नहीं', 'Nothing due from this customer'),
              style: TextStyle(color: B.txt, fontSize: 12),
            ),
          ),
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
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: [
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
                if (active != null && sel.containsKey(active) && (sel[active]!['rp'] != null && sel[active]!['on'] != false || sel[active]!['ps'] == true))
                  GestureDetector(
                    onTap: _repMenu,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2E5FA8).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF2E5FA8)),
                      ),
                      child: Text(sel[active]!['ps'] == true ? '⏸ ${L('रुकी है', 'Paused')}' : '🔁 ${KCustomer.repLabel('${sel[active]!['rp']}')}',
                          style: const TextStyle(color: Color(0xFF2E5FA8), fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ])),
              const SizedBox(width: 6),
              InkWell(
                onTap: _repMenu,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle, border: Border.all(color: B.gold, width: 1.3)),
                  child: Icon(Icons.more_vert_rounded, size: 20, color: B.gold2),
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
                    maxLines: 6,
                    minLines: 3,
                    style: TextStyle(color: B.txt, fontSize: 13.5),
                    decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    _pill(Icons.content_paste_rounded, L('चिपकाएँ', 'Paste'), _paste),
                    const SizedBox(width: 6),
                    _pill(speaking ? Icons.stop_rounded : Icons.volume_up_rounded, speaking ? L('रोकें', 'Stop') : L('सुनें', 'Listen'), _listenMsg),
                    const SizedBox(width: 6),
                    _pill(listening ? Icons.graphic_eq_rounded : Icons.mic_rounded, listening ? L('सुन रहे…', 'Listening…') : L('बोलकर लिखें', 'Dictate'), _dictate, hot: true, on: listening),
                  ]),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => setState(() => sel[active]!['v'] = !(sel[active]!['v'] == true)),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: sel[active]!['v'] == true ? const Color(0xFF2F9E5F).withValues(alpha: 0.12) : B.panel2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: sel[active]!['v'] == true ? const Color(0xFF2F9E5F) : B.line),
                      ),
                      child: Row(children: [
                        Icon(Icons.record_voice_over_outlined, size: 20, color: sel[active]!['v'] == true ? const Color(0xFF2F9E5F) : B.gold2),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(L('संदेश की आवाज़ भी भेजें', 'Also send message as voice'), style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 13)),
                            Text(L('ऊपर लिखा संदेश ही आवाज़ में बोलकर साथ जाएगा', 'The text above goes as an audio too'), style: TextStyle(color: B.dim, fontSize: 11)),
                          ]),
                        ),
                        Icon(sel[active]!['v'] == true ? Icons.check_circle_rounded : Icons.circle_outlined, color: sel[active]!['v'] == true ? const Color(0xFF2F9E5F) : B.dim),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _repeat(),
                  const SizedBox(height: 10),
                  _attachments(),
                  _orderHint(),
                  const SizedBox(height: 6),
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
            child: Row(children: [
              if (active != null && sel.containsKey(active)) ...[
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _sendNow,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1F8A4C), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(sel[active]!['sent'] != null ? L('फिर भेजें', 'Resend') : L('अभी भेजें', 'Send now'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(child: SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: Text(sel.isEmpty ? L('कोई याद नहीं — सेव करें', 'No reminder — Save') : '✓ ${sel.length} ${L('याद सेट करें', 'set')}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            )),
            ]),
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
/// हिसाब पर्ची PDF बनाएँ (शेयर नहीं)
Future<File> statementPdf(KCustomer c) async {
  {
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
    return f;
  }
}

Future<void> shareStatement(BuildContext context, KCustomer c) async {
  final msgr = ScaffoldMessenger.of(context);
  msgr.showSnackBar(SnackBar(content: Text(L('PDF बन रहा है…', 'Making PDF…')), duration: const Duration(seconds: 1)));
  try {
    final f = await statementPdf(c);
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: '${c.name} जी — आपका हिसाब 🙏');
  } catch (e) {
    msgr.showSnackBar(SnackBar(content: Text('PDF नहीं बना: $e')));
  }
}

/// UPI QR की तस्वीर (सफ़ेद पर, नीचे रकम और UPI ID)
Future<File?> qrPng(KCustomer c) async {
  final w = await Wallet.load();
  final u = w.cur;
  if (u == null) return null;
  final amt = c.bal > 0 && !c.supplier ? c.bal.round() : 0;
  const W = 900.0, H = 1100.0;
  final rec = ui.PictureRecorder();
  final cv = Canvas(rec);
  cv.drawRect(const Rect.fromLTWH(0, 0, W, H), Paint()..color = Colors.white);
  final qp = QrPainter(data: w.upiLink(u, amt), version: QrVersions.auto, gapless: true, errorCorrectionLevel: QrErrorCorrectLevel.M, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF111111)), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF111111)));
  cv.save();
  cv.translate(110, 90);
  qp.paint(cv, const Size(680, 680));
  cv.restore();
  void t(String s, double y, double sz, {FontWeight fw = FontWeight.w600, Color col = const Color(0xFF1D1609)}) {
    final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(fontSize: sz, color: col, fontWeight: fw)), textDirection: TextDirection.ltr, textAlign: TextAlign.center, maxLines: 1, ellipsis: '…')..layout(maxWidth: W - 80);
    tp.paint(cv, Offset((W - tp.width) / 2, y));
  }

  t(u.name.isNotEmpty ? u.name : 'UPI', 800, 46, fw: FontWeight.w800);
  if (amt > 0) t(rs(amt.toDouble()), 870, 60, fw: FontWeight.w800, col: const Color(0xFFC8432F));
  t(u.upi, amt > 0 ? 960 : 880, 32, col: const Color(0xFF6E5F43));
  final img = await rec.endRecording().toImage(W.toInt(), H.toInt());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  final f = File('${(await getTemporaryDirectory()).path}/UPI_QR_${c.id}.png');
  await f.writeAsBytes(bd!.buffer.asUint8List());
  return f;
}

/// याद एक-एक करके: हर कदम में एक ही चीज़ (सीधे उसी ग्राहक की चैट)
/// 1) QR + संदेश  2) संदेश की आवाज़  3) बाकी फ़ाइलों में से एक (हर बार अगली)
class SendChain {
  static String cid = '', name = '', phone = '', pkg = '';
  static final steps = <(String path, String text, String label)>[];
  static int total = 0;
  static String err = '';
  static bool stop = false;
  static void clear() {
    steps.clear();
    total = 0;
  }
}

Future<String> _waPkg(BuildContext? context) async {
  final apps = await Native.waApps();
  if (apps.isEmpty) return '';
  final p = await SharedPreferences.getInstance();
  var pkg = p.getString('waPkg') ?? '';
  if (!apps.contains(pkg)) pkg = '';
  if (pkg.isEmpty && apps.length > 1 && context != null && context.mounted) {
    pkg = await showDialog<String>(
          context: context,
          builder: (d) => SimpleDialog(
            backgroundColor: B.panel,
            title: Text('किससे भेजें?', style: TextStyle(color: B.gold2)),
            children: [
              SimpleDialogOption(onPressed: () => Navigator.pop(d, 'com.whatsapp'), child: Text('WhatsApp', style: TextStyle(color: B.txt, fontSize: 16))),
              SimpleDialogOption(onPressed: () => Navigator.pop(d, 'com.whatsapp.w4b'), child: Text('WhatsApp Business', style: TextStyle(color: B.txt, fontSize: 16))),
            ],
          ),
        ) ??
        '';
    if (pkg.isNotEmpty) await p.setString('waPkg', pkg);
  }
  return pkg.isEmpty ? apps.first : pkg;
}

/// एक कदम भेजें → "ok" / "err:…"
Future<String> _fire(KCustomer? c, (String, String, String) st) async {
  final (path, text, _) = st;
  if (path.isEmpty) {
    // सिर्फ़ संदेश — wa.me सीधे उसी नंबर पर खुलता है
    final ok = c != null ? await Native.view(Khata.waLink(c, text)) : false;
    return ok ? 'ok' : 'err:WhatsApp नहीं खुला';
  }
  if (SendChain.pkg.isEmpty) {
    await Share.shareXFiles([XFile(path)], text: text.isEmpty ? null : text);
    return 'ok';
  }
  // एक फ़ाइल + संदेश (कैप्शन) — एक फ़ाइल पर WhatsApp सीधे उसी चैट में खोलता है
  final r = await Native.shareWa(SendChain.phone, text, [path], pkg: SendChain.pkg);
  return r.startsWith('ok') ? 'ok' : r;
}

/// याद भेजें — पहला कदम अभी, बाकी बोलो में लौटते ही अपने आप
Future<bool> sendReminder(BuildContext? context, Khata k, KCustomer c, Map<String, dynamic>? r) async {
  final w = await Wallet.load();
  final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
  final msg = '${r?['m'] ?? ''}'.isEmpty ? Khata.defaultMsg(c, shop, w.cur?.upi ?? '') : '${r!['m']}';
  final att = [for (final a in ((r?['a'] as List?) ?? [])) Map<String, dynamic>.from(a as Map)];
  // नंबर नहीं तो WhatsApp पूरी लिस्ट खोलता है — पहले नंबर लें
  if (Khata.waNum(c.phone).isEmpty) {
    if (context == null || !context.mounted) return false;
    final p = await askPhone(context, c);
    if (p == null) return false;
    c.phone = p;
    await k.save();
  }
  final ph = Khata.waNum(c.phone);
  final tmp = Directory('${(await getTemporaryDirectory()).path}/remshare');
  if (await tmp.exists()) await tmp.delete(recursive: true);
  await tmp.create(recursive: true);
  final fails = <String>[];
  Future<String?> make(Map<String, dynamic> a) async {
    try {
      File? f;
      if (a['k'] == 'qr') f = await qrPng(c);
      if (a['k'] == 'pdf') f = await statementPdf(c);
      if (a['k'] == 'voice') {
        final p = await Native.ttsFile(msg.replaceAll('*', ''), '${tmp.path}/voice_${DateTime.now().millisecondsSinceEpoch}.wav').timeout(const Duration(seconds: 25), onTimeout: () => null);
        if (p != null) f = File(p);
      }
      if (a['p'] != null && File('${a['p']}').existsSync()) f = File('${a['p']}');
      if (f == null || !f.existsSync() || f.lengthSync() == 0) {
        fails.add(_attName('${a['k']}'));
        return null;
      }
      final ext = f.path.split('.').last;
      final dst = '${tmp.path}/${a['k']}_${DateTime.now().microsecondsSinceEpoch}.$ext';
      await f.copy(dst);
      return dst;
    } catch (_) {
      fails.add(_attName('${a['k']}'));
      return null;
    }
  }

  // QR, आवाज़, और बाकी में से बारी वाली एक फ़ाइल
  final qrA = att.where((a) => a['k'] == 'qr').firstOrNull;
  final extras = att.where((a) => a['k'] != 'qr').toList();
  final extra = extras.isEmpty ? null : extras[c.sent.length % extras.length];
  final steps = <(String, String, String)>[];
  final qr = qrA == null ? null : await make(qrA);
  final ex = extra == null ? null : await make(extra);
  final exVisual = ex != null && RegExp(r'\.(png|jpe?g|webp|mp4|pdf)$', caseSensitive: false).hasMatch(ex);
  if (qr != null) {
    steps.add((qr, msg, 'QR + संदेश'));
  } else if (exVisual) {
    steps.add((ex, msg, '${_attName('${extra!['k']}')} + संदेश'));
  } else {
    steps.add(('', msg, 'संदेश'));
  }
  if (r?['v'] == true) {
    final v = await make({'k': 'voice'});
    if (v != null) steps.add((v, '', 'संदेश की आवाज़'));
  }
  if (ex != null && !(qr == null && exVisual)) steps.add((ex, '', _attName('${extra!['k']}')));

  SendChain.clear();
  SendChain.cid = c.id;
  SendChain.name = c.name;
  SendChain.phone = ph;
  SendChain.pkg = steps.any((s) => s.$1.isNotEmpty) ? await _waPkg(context) : '';
  SendChain.err = fails.join(', ');
  SendChain.total = steps.length;
  SendChain.stop = false;

  var res = await _fire(c, steps.first);
  if (!res.startsWith('ok') && steps.first.$1.isNotEmpty) {
    // फ़ाइल वाला नहीं चला → कम से कम संदेश तो जाए
    res = await _fire(c, ('', msg, 'संदेश'));
  }
  final ok = res.startsWith('ok');
  if (ok) {
    SendChain.steps.addAll(steps.skip(1));
    final now = DateTime.now().millisecondsSinceEpoch;
    c.remind = now;
    c.sent.add(now);
    if (r != null && r['t'] != null) {
      final orig = c.rems.where((x) => x['t'] == r['t']).firstOrNull;
      if (orig != null) orig['sent'] = now;
    }
    await k.save();
    await MsgCount.add();
  }
  return ok;
}

/// ग्राहक का मोबाइल नंबर माँगें (लिखें या फ़ोन के संपर्क से)
Future<String?> askPhone(BuildContext context, KCustomer c) async {
  final t = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        final ok = Khata.waNum(t.text).isNotEmpty;
        return AlertDialog(
          backgroundColor: B.panel,
          title: Text('📱 ${c.name} ${L('का नंबर', '— phone number')}', style: TextStyle(color: B.gold2, fontSize: 17)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(L('नंबर नहीं है, इसलिए WhatsApp सबकी लिस्ट खोल देता है। नंबर डालें — फिर सीधे इन्हीं की चैट खुलेगी।', 'No number saved, so WhatsApp shows the whole list. Add it to open their chat directly.'),
                style: TextStyle(color: B.dim, fontSize: 12.5, height: 1.4)),
            const SizedBox(height: 12),
            TextField(
              controller: t,
              autofocus: true,
              keyboardType: TextInputType.phone,
              style: TextStyle(color: B.txt, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 1),
              decoration: InputDecoration(hintText: '98XXXXXXXX', prefixText: '+91  ', filled: true, fillColor: B.panel2, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
              onChanged: (_) => set(() {}),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                final r = await Native.pickContact();
                if (r != null && r.$2.isNotEmpty) set(() => t.text = r.$2);
              },
              icon: const Icon(Icons.contacts_outlined, size: 18),
              label: Text(L('फ़ोन के संपर्क से चुनें', 'Pick from contacts')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text(L('रहने दें', 'Cancel'), style: TextStyle(color: B.dim))),
            FilledButton(
              onPressed: ok ? () => Navigator.pop(d, Khata.waNum(t.text).substring(Khata.waNum(t.text).length - 10)) : null,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1F8A4C)),
              child: Text(L('सेव करके भेजें', 'Save & send')),
            ),
          ],
        );
      },
    ),
  );
}

String _attName(String k) => switch (k) {
      'qr' => 'QR',
      'pdf' => 'हिसाब',
      'voice' => 'आवाज़',
      'aud' => 'आवाज़',
      'img' => 'फ़ोटो',
      'vid' => 'वीडियो',
      'file' => 'बिल',
      _ => k,
    };

/// बोलो में लौटे — अगला कदम अपने आप (1.5 सेकंड में "रोकें" दबा सकते हैं)
bool _chainBusy = false;
Future<void> continueChain(BuildContext context) async {
  if (SendChain.steps.isEmpty || _chainBusy) return;
  _chainBusy = true;
  try {
    final st = SendChain.steps.first;
    final n = SendChain.total - SendChain.steps.length + 1;
    SendChain.stop = false;
    final sm = ScaffoldMessenger.of(context);
    sm.hideCurrentSnackBar();
    sm.showSnackBar(SnackBar(
      duration: const Duration(milliseconds: 1600),
      backgroundColor: const Color(0xFF1F8A4C),
      content: Text('$n/${SendChain.total} · ${SendChain.name} को ${st.$3} भेज रहे हैं…${SendChain.err.isNotEmpty && n == 2 ? '\n⚠ नहीं बनीं: ${SendChain.err}' : ''}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      action: SnackBarAction(label: 'रोकें', textColor: Colors.white, onPressed: () {
        SendChain.stop = true;
        SendChain.clear();
      }),
    ));
    await Future.delayed(const Duration(milliseconds: 1700));
    if (SendChain.stop || SendChain.steps.isEmpty) return;
    SendChain.steps.removeAt(0);
    final res = await _fire(null, st);
    if (!res.startsWith('ok')) {
      SendChain.clear();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${st.$3} नहीं गई: ${res.length > 4 ? res.substring(4) : res}'), duration: const Duration(seconds: 6)));
      }
    }
  } finally {
    _chainBusy = false;
  }
}

/// सूचना से आया "cid|समय" → वो याद भेजें
Future<void> sendFromLaunch(BuildContext? context, String key) async {
  final parts = key.split('|');
  if (parts.length < 2) return;
  final k = await Khata.load();
  final c = k.list.where((x) => x.id == parts[0]).firstOrNull;
  if (c == null) return;
  final t = int.tryParse(parts[1]) ?? 0;
  final r = c.rems.where((x) => (x['t'] as num).toInt() == t).firstOrNull ?? c.rems.where((x) => KCustomer.isRep(x)).firstOrNull;
  await sendReminder(context, k, c, r);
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
