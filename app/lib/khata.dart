import 'dart:io';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'khata_data.dart';
import 'backup.dart';
import 'theme.dart';
import 'wallet.dart';

const _red = Color(0xFFE5534B);
const _green = Color(0xFF3FBF7F);
const _mon = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
String _d(DateTime t) => '${t.day} ${_mon[t.month - 1]}';
String _ago(int ms) {
  if (ms == 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final n = DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days <= 0) return 'आज';
  if (days == 1) return 'कल';
  return '$days दिन पहले';
}

/// ऐप: खाता — किसका कितना बाकी
class KhataScreen extends StatefulWidget {
  final bool startVoice;
  const KhataScreen({super.key, this.startVoice = false});
  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen> with WidgetsBindingObserver {
  Khata k = Khata();
  bool ready = false;
  String q = '';
  final stt = SpeechToText();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load().then((_) {
      if (widget.startVoice && mounted) _voice();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final nk = await Khata.load();
    if (!mounted) return;
    setState(() {
      k = nk;
      ready = true;
    });
    for (final m in nk.autoMsgs) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: B.ok, content: Text('✓ $m — अपने आप')));
    }
  }

  Future<KCustomer?> _addCustomer({String name = ''}) async {
    final nC = TextEditingController(text: name);
    final pC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: B.panel,
        title: const Text('नया ग्राहक', style: TextStyle(color: B.gold2)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nC, autofocus: name.isEmpty, style: const TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'नाम', hintText: 'जैसे रमेश किराना')),
          const SizedBox(height: 10),
          TextField(
            controller: pC,
            keyboardType: TextInputType.phone,
            style: const TextStyle(color: B.txt),
            decoration: const InputDecoration(labelText: 'मोबाइल नंबर (WhatsApp के लिए)', hintText: '10 अंक'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('रद्द करें')),
          FilledButton(
            onPressed: () => Navigator.pop(c, nC.text.trim().isNotEmpty),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: const Text('जोड़ें'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    final c = KCustomer(DateTime.now().microsecondsSinceEpoch.toString(), nC.text.trim(), pC.text.replaceAll(RegExp(r'\D'), ''));
    setState(() => k.list.add(c));
    await k.save();
    return c;
  }

  // ───── बोलकर: "रमेश 500 उधार" ─────
  Future<void> _voice() async {
    final ok = await stt.initialize();
    if (!ok) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('माइक नहीं खुला — बोलो को माइक की अनुमति दें')));
      return;
    }
    if (!mounted) return;
    String heard = '';
    await showModalBottomSheet(
      context: context,
      backgroundColor: B.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sc) => StatefulBuilder(builder: (sc, set) {
        if (!stt.isListening && heard.isEmpty) {
          stt.listen(
            localeId: 'hi_IN',
            listenFor: const Duration(seconds: 8),
            onResult: (r) {
              set(() => heard = r.recognizedWords);
              if (r.finalResult) {
                Future.delayed(const Duration(milliseconds: 400), () {
                  if (sc.mounted) Navigator.pop(sc);
                });
              }
            },
          );
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 26),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 70,
                height: 70,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: B.goldGrad),
                child: const Icon(Icons.mic_rounded, color: B.onGold, size: 34),
              ),
              const SizedBox(height: 14),
              Text(heard.isEmpty ? 'बोलिए… जैसे "रमेश 500 उधार"' : heard,
                  textAlign: TextAlign.center, style: TextStyle(color: heard.isEmpty ? B.dim : B.txt, fontSize: 17)),
              const SizedBox(height: 6),
              const Text('या "सुनीता ने 200 दिए"', style: TextStyle(color: B.dim, fontSize: 12.5)),
            ]),
          ),
        );
      }),
    );
    await stt.stop();
    if (heard.isEmpty || !mounted) return;
    final v = VoiceEntry.parse(heard);
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('समझ नहीं आया: "$heard" — नाम और रकम बोलें')));
      return;
    }
    KCustomer? c;
    for (final x in k.list) {
      if (x.name.contains(v.name) || v.name.contains(x.name.split(' ').first)) {
        c = x;
        break;
      }
    }
    c ??= await _addCustomer(name: v.name);
    if (c == null || !mounted) return;
    final saved = await showEntrySheet(context, c, k, start: v.k, amount: v.amt, note: v.note);
    if (saved) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final list = k.list.where((c) => q.isEmpty || c.name.contains(q) || c.phone.contains(q)).toList()
      ..sort((a, b) {
        if ((a.bal == 0) != (b.bal == 0)) return a.bal == 0 ? 1 : -1;
        return b.last.compareTo(a.last);
      });
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: const Text('खाता', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'बैकअप',
            icon: const Icon(Icons.cloud_upload_outlined, color: B.gold2),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen())),
          ),
        ],
      ),
      floatingActionButton: !ready
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              FloatingActionButton.extended(
                heroTag: 'v',
                onPressed: _voice,
                backgroundColor: B.panel2,
                foregroundColor: B.gold2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: B.goldDeep)),
                icon: const Icon(Icons.mic_none_rounded),
                label: const Text('बोलो', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              FloatingActionButton.extended(
                heroTag: 'a',
                onPressed: () async {
                  final c = await _addCustomer();
                  if (c != null && mounted) {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerScreen(c: c, k: k)));
                    setState(() {});
                  }
                },
                backgroundColor: B.gold,
                foregroundColor: B.onGold,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('ग्राहक', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
      body: !ready
          ? const SizedBox()
          : ListView(padding: const EdgeInsets.only(bottom: 110), children: [
              Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(color: B.cream, borderRadius: BorderRadius.circular(20)),
                child: Row(children: [
                  Expanded(child: _sumBox('लेने हैं (उधार)', k.lene, const Color(0xFFC0392B))),
                  Container(width: 1, height: 40, color: const Color(0xFFEADFC6), margin: const EdgeInsets.symmetric(horizontal: 14)),
                  Expanded(child: _sumBox('देने हैं', k.dene, const Color(0xFF2F8A4F))),
                ]),
              ),
              for (final p in k.pending) _pendingCard(p),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  onChanged: (v) => setState(() => q = v.trim()),
                  style: const TextStyle(color: B.txt),
                  decoration: InputDecoration(
                    hintText: 'नाम या नंबर से खोजें',
                    prefixIcon: const Icon(Icons.search_rounded, color: B.dim),
                    filled: true,
                    fillColor: B.panel,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: B.line)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: B.line)),
                  ),
                ),
              ),
              if (k.list.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(30, 50, 30, 0),
                  child: Text('अभी कोई ग्राहक नहीं।\nनीचे "ग्राहक" दबाएँ, या "बोलो" दबाकर कहें "रमेश 500 उधार"।',
                      textAlign: TextAlign.center, style: TextStyle(color: B.dim, height: 1.6)),
                ),
              for (final c in list) _row(c),
            ]),
    );
  }

  Widget _sumBox(String t, double v, Color col) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: const TextStyle(fontSize: 12, color: Color(0xFF8A7B5C))),
        Text(rs(v), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: col)),
      ]);

  Widget _pendingCard(KPending p) => Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFF15301F), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF2C5A42))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.call_received_rounded, color: _green, size: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text('${rs(p.tx.amt)} आए · ${p.tx.from.isEmpty ? 'नाम नहीं आया' : p.tx.from}',
                  style: const TextStyle(color: Color(0xFFBFE8CF), fontWeight: FontWeight.w700)),
            ),
          ]),
          Text('${p.tx.app} · ${_d(p.tx.t)} ${hhmm(p.tx.t)} — किसके खाते में जोड़ें?', style: const TextStyle(color: B.dim, fontSize: 12)),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(
              onPressed: () => _assign(p),
              style: FilledButton.styleFrom(backgroundColor: _green, foregroundColor: B.ink, visualDensity: VisualDensity.compact),
              child: const Text('ग्राहक चुनें'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                await k.skip(p);
                setState(() {});
              },
              child: const Text('किसी खाते का नहीं', style: TextStyle(color: B.dim)),
            ),
          ]),
        ]),
      );

  Future<void> _assign(KPending p) async {
    final dues = k.list.where((c) => c.bal > 0).toList()..sort((a, b) => b.bal.compareTo(a.bal));
    final c = await showModalBottomSheet<KCustomer>(
      context: context,
      backgroundColor: B.panel,
      builder: (sc) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          const Padding(padding: EdgeInsets.all(8), child: Text('किसने भेजे?', style: TextStyle(color: B.gold2, fontSize: 16, fontWeight: FontWeight.w700))),
          for (final c in dues)
            ListTile(
              leading: _avatar(c.name),
              title: Text(c.name, style: const TextStyle(color: B.txt)),
              trailing: Text(rs(c.bal), style: const TextStyle(color: _red, fontWeight: FontWeight.w700)),
              onTap: () => Navigator.pop(sc, c),
            ),
        ]),
      ),
    );
    if (c == null) return;
    await k.assign(p, c);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ ${c.name} के खाते में ${rs(p.tx.amt)} जुड़ गए। अगली बार अपने आप पहचान लेगा।')));
  }

  Widget _row(KCustomer c) {
    final b = c.bal;
    final sub = [
      _ago(c.last),
      if (c.promise > 0) '${_d(DateTime.fromMillisecondsSinceEpoch(c.promise))} को देंगे',
      if (c.remind > 0) 'याद दिलाया',
    ].where((e) => e.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerScreen(c: c, k: k)));
        setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF221D14)))),
        child: Row(children: [
          _avatar(c.name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: const TextStyle(color: B.txt, fontSize: 15, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: B.dim, fontSize: 12)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rs(b.abs()), style: TextStyle(color: b > 0 ? _red : (b < 0 ? _green : B.dim), fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text(b > 0 ? 'लेने हैं' : (b < 0 ? 'देने हैं' : '✓ चुकता'), style: const TextStyle(color: B.dim, fontSize: 11)),
          ]),
        ]),
      ),
    );
  }
}

Widget _avatar(String name) => Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle, border: Border.all(color: B.line)),
      child: Text(name.isEmpty ? '?' : name.characters.first, style: const TextStyle(color: B.gold, fontWeight: FontWeight.w800, fontSize: 16)),
    );

/// एक ग्राहक का पूरा हिसाब
class CustomerScreen extends StatefulWidget {
  final KCustomer c;
  final Khata k;
  const CustomerScreen({super.key, required this.c, required this.k});
  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  KCustomer get c => widget.c;
  Khata get k => widget.k;

  String get _phone91 {
    final p = c.phone.replaceAll(RegExp(r'\D'), '');
    if (p.length == 10) return '91$p';
    return p;
  }

  Future<void> _remind() async {
    final w = await Wallet.load();
    final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
    final upi = w.cur?.upi ?? '';
    final msg = 'नमस्ते ${c.name} जी 🙏\n$shop में आपका *${rs(c.bal)}* बाकी है।'
        '${upi.isNotEmpty ? '\nUPI ID: $upi' : ''}\nधन्यवाद — $shop';
    final url = c.phone.isEmpty ? 'https://wa.me/?text=${Uri.encodeComponent(msg)}' : 'https://wa.me/$_phone91?text=${Uri.encodeComponent(msg)}';
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (ok) {
      c.remind = DateTime.now().millisecondsSinceEpoch;
      await k.save();
      if (mounted) setState(() {});
    }
  }

  /// QR की फ़ोटो (रकम के साथ) बनाकर शेयर करें
  Future<void> _sendQr() async {
    final w = await Wallet.load();
    final u = w.cur;
    if (u == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('पहले "QR और पैसे" में अपनी UPI ID जोड़ें')));
      return;
    }
    final amt = c.bal > 0 ? c.bal.round() : 0;
    final data = w.upiLink(u, amt);
    const W = 720.0, H = 960.0;
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, W, H), const Radius.circular(40)), Paint()..color = const Color(0xFFFBF6EA));
    void text(String s, double y, double size, {Color col = const Color(0xFF1D1609), FontWeight fw = FontWeight.w700}) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: size, color: col, fontWeight: fw)),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: W - 60);
      tp.paint(cv, Offset((W - tp.width) / 2, y));
    }

    text(u.name.isEmpty ? 'मेरी दुकान' : u.name, 50, 40);
    text(amt > 0 ? '₹ $amt' : 'रकम ग्राहक भरेगा', 110, amt > 0 ? 64 : 32);
    cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(110, 220, 500, 500), const Radius.circular(28)), Paint()..color = Colors.white);
    final qp = QrPainter(data: data, version: QrVersions.auto, errorCorrectionLevel: QrErrorCorrectLevel.M);
    cv.save();
    cv.translate(140, 250);
    qp.paint(cv, const Size(440, 440));
    cv.restore();
    text(u.upi, 740, 26, col: const Color(0xFF8A7B5C), fw: FontWeight.w400);
    text('${c.name} जी — स्कैन करके भुगतान करें', 800, 28, fw: FontWeight.w500);
    final img = await rec.endRecording().toImage(W.toInt(), H.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/khata_qr.png');
    await f.writeAsBytes(bytes!.buffer.asUint8List());
    await Share.shareXFiles([XFile(f.path)], text: '${c.name} जी, आपका ${rs(c.bal)} बाकी है — इस QR से भुगतान करें 🙏');
  }

  Future<void> _call() async {
    if (c.phone.isEmpty) return;
    try {
      await AndroidIntent(action: 'android.intent.action.DIAL', data: 'tel:${c.phone}').launch();
    } catch (_) {}
  }

  Future<void> _promise() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: now.add(const Duration(days: 3)), firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (d == null) return;
    c.promise = d.millisecondsSinceEpoch;
    await k.save();
    setState(() {});
  }

  Future<void> _edit() async {
    final nC = TextEditingController(text: c.name);
    final pC = TextEditingController(text: c.phone);
    final r = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        backgroundColor: B.panel,
        title: const Text('ग्राहक बदलें', style: TextStyle(color: B.gold2)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nC, style: const TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'नाम')),
          const SizedBox(height: 10),
          TextField(controller: pC, keyboardType: TextInputType.phone, style: const TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'मोबाइल नंबर')),
          if (c.alias.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('UPI में नाम: ${c.alias.join(', ')}', style: const TextStyle(color: B.dim, fontSize: 12)),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'del'), child: const Text('ग्राहक हटाएँ', style: TextStyle(color: _red))),
          FilledButton(
            onPressed: () => Navigator.pop(dc, 'ok'),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: const Text('सेव'),
          ),
        ],
      ),
    );
    if (r == 'ok') {
      c.name = nC.text.trim().isEmpty ? c.name : nC.text.trim();
      c.phone = pC.text.replaceAll(RegExp(r'\D'), '');
      await k.save();
      setState(() {});
    }
    if (r == 'del' && mounted) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (dc) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('${c.name} का पूरा खाता हटाएँ?', style: const TextStyle(color: B.txt)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('नहीं')),
            TextButton(onPressed: () => Navigator.pop(dc, true), child: const Text('हाँ, हटाएँ', style: TextStyle(color: _red))),
          ],
        ),
      );
      if (sure == true) {
        k.list.removeWhere((x) => x.id == c.id);
        await k.save();
        if (mounted) Navigator.pop(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = c.bal;
    final es = [...c.entries]..sort((a, b) => b.t.compareTo(a.t));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text(c.name, style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [IconButton(onPressed: _edit, icon: const Icon(Icons.edit_outlined, color: B.gold2))],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(children: [
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: B.line)),
              child: Column(children: [
                Text(c.name, style: const TextStyle(color: B.txt, fontSize: 17, fontWeight: FontWeight.w700)),
                if (c.phone.isNotEmpty) Text(c.phone, style: const TextStyle(color: B.dim, fontSize: 12.5)),
                const SizedBox(height: 6),
                Text(rs(b.abs()), style: TextStyle(color: b > 0 ? _red : (b < 0 ? _green : B.dim), fontSize: 34, fontWeight: FontWeight.w800)),
                Text(b > 0 ? 'आपको लेने हैं' : (b < 0 ? 'आपको देने हैं' : 'हिसाब बराबर ✓'), style: const TextStyle(color: B.dim, fontSize: 12.5)),
                if (c.promise > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('वादा: ${_d(DateTime.fromMillisecondsSinceEpoch(c.promise))} को देंगे', style: const TextStyle(color: B.gold, fontSize: 12.5)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _act(Icons.chat_outlined, 'याद दिलाएँ', _remind, wa: true),
                _act(Icons.qr_code_2_rounded, 'QR भेजें', _sendQr),
                _act(Icons.call_outlined, 'कॉल', c.phone.isEmpty ? null : _call),
                _act(Icons.event_outlined, 'तारीख़', _promise),
              ]),
            ),
            const Padding(padding: EdgeInsets.fromLTRB(18, 16, 18, 4), child: Text('हिसाब', style: TextStyle(color: B.dim, fontSize: 12.5))),
            if (es.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('अभी कोई लेन-देन नहीं', textAlign: TextAlign.center, style: TextStyle(color: B.dim))),
            for (final e in es)
              Dismissible(
                key: ValueKey('${e.t}_${e.a}_${e.k}'),
                direction: DismissDirection.endToStart,
                background: Container(color: const Color(0xFF3A1715), alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete_outline_rounded, color: _red)),
                confirmDismiss: (_) async =>
                    await showDialog<bool>(
                      context: context,
                      builder: (dc) => AlertDialog(
                        backgroundColor: B.panel,
                        title: Text('${rs(e.a)} वाली एंट्री हटाएँ?', style: const TextStyle(color: B.txt)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('नहीं')),
                          TextButton(onPressed: () => Navigator.pop(dc, true), child: const Text('हटाएँ', style: TextStyle(color: _red))),
                        ],
                      ),
                    ) ??
                    false,
                onDismissed: (_) async {
                  c.entries.remove(e);
                  await k.save();
                  setState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF221D14)))),
                  child: Row(children: [
                    SizedBox(width: 64, child: Text(_d(e.time), style: const TextStyle(color: B.dim, fontSize: 12))),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.k == 'u' ? 'उधार' : 'चुकाए', style: const TextStyle(color: B.txt, fontSize: 14)),
                        if (e.note.isNotEmpty || e.auto)
                          Text([e.note, if (e.auto) 'अपने आप ✓'].where((x) => x.isNotEmpty).join(' · '), style: const TextStyle(color: B.dim, fontSize: 11.5)),
                      ]),
                    ),
                    Text('${e.k == 'u' ? '+' : '−'}${rs(e.a)}',
                        style: TextStyle(color: e.k == 'u' ? _red : _green, fontWeight: FontWeight.w800, fontSize: 14.5)),
                  ]),
                ),
              ),
            const SizedBox(height: 20),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(child: _big('उधार दिया', const Color(0xFF3A1715), const Color(0xFFFF8A80), const Color(0xFF6B2A25), 'u')),
              const SizedBox(width: 10),
              Expanded(child: _big('पैसा मिला', const Color(0xFF15301F), const Color(0xFF7EE0A3), const Color(0xFF2C5A42), 'm')),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _act(IconData i, String t, VoidCallback? onTap, {bool wa = false}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Opacity(
              opacity: onTap == null ? 0.4 : 1,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: wa ? const Color(0xFF1D3B2C) : B.panel2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: wa ? const Color(0xFF2C5A42) : B.line),
                ),
                child: Column(children: [
                  Icon(i, color: wa ? const Color(0xFFBFE8CF) : B.txt, size: 21),
                  const SizedBox(height: 4),
                  FittedBox(child: Text(t, style: TextStyle(color: wa ? const Color(0xFFBFE8CF) : B.txt, fontSize: 12, fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _big(String t, Color bg, Color fg, Color br, String kind) => InkWell(
        onTap: () async {
          final ok = await showEntrySheet(context, c, k, start: kind);
          if (ok) setState(() {});
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 15),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: br)),
          child: Text(t, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 15.5)),
        ),
      );
}

/// उधार / पैसा जोड़ने की शीट — बड़ा पैड
Future<bool> showEntrySheet(BuildContext context, KCustomer c, Khata k, {String start = 'u', double amount = 0, String note = ''}) async {
  var kind = start;
  var buf = amount > 0 ? amount.toStringAsFixed(amount % 1 == 0 ? 0 : 2) : '';
  final noteC = TextEditingController(text: note);
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: B.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sc) => StatefulBuilder(builder: (sc, set) {
      Widget key(String x) => Expanded(
            child: Padding(
              padding: const EdgeInsets.all(3.5),
              child: InkWell(
                onTap: () => set(() {
                  if (x == '⌫') {
                    if (buf.isNotEmpty) buf = buf.substring(0, buf.length - 1);
                  } else if (buf.length < 7) {
                    buf = (buf == '0' ? '' : buf) + x;
                  }
                }),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(12)),
                  child: x == '⌫'
                      ? const Icon(Icons.backspace_outlined, color: B.txt, size: 20)
                      : Text(x, style: const TextStyle(color: B.txt, fontSize: 20, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          );
      final u = kind == 'u';
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(sc).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 42, height: 4, decoration: BoxDecoration(color: B.line, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 10),
              Text(c.name, style: const TextStyle(color: B.dim, fontSize: 13)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: B.ink, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  for (final t in [('u', 'उधार दिया'), ('m', 'पैसा मिला')])
                    Expanded(
                      child: GestureDetector(
                        onTap: () => set(() => kind = t.$1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: kind == t.$1 ? (t.$1 == 'u' ? const Color(0xFF3A1715) : const Color(0xFF15301F)) : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Text(t.$2,
                              style: TextStyle(
                                color: kind == t.$1 ? (t.$1 == 'u' ? const Color(0xFFFF8A80) : const Color(0xFF7EE0A3)) : B.dim,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              Text('₹ ${buf.isEmpty ? '0' : buf}', style: TextStyle(color: u ? const Color(0xFFFF8A80) : const Color(0xFF7EE0A3), fontSize: 40, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              TextField(
                controller: noteC,
                style: const TextStyle(color: B.txt, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'किस चीज़ का? (ज़रूरी नहीं) — जैसे "आटा 10 किलो"',
                  isDense: true,
                  filled: true,
                  fillColor: B.ink,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: B.line)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: B.line)),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [key('1'), key('2'), key('3')]),
              Row(children: [key('4'), key('5'), key('6')]),
              Row(children: [key('7'), key('8'), key('9')]),
              Row(children: [
                key('⌫'),
                key('0'),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3.5),
                    child: InkWell(
                      onTap: () {
                        final a = double.tryParse(buf) ?? 0;
                        if (a <= 0) return;
                        c.entries.add(KEntry(DateTime.now().millisecondsSinceEpoch, kind, a, note: noteC.text.trim()));
                        Navigator.pop(sc, true);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
                        child: const Text('✓ सेव', style: TextStyle(color: B.onGold, fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
    }),
  );
  if (r == true) {
    await k.save();
    return true;
  }
  return false;
}
