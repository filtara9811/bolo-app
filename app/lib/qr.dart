import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

/// ऐप 1: UPI QR — रकम डालो, तुरंत QR (रकम फ़िक्स)
class QrScreen extends StatefulWidget {
  const QrScreen({super.key});
  @override
  State<QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends State<QrScreen> {
  final upiC = TextEditingController();
  final nameC = TextEditingController();
  final amtC = TextEditingController();
  final noteC = TextEditingController();
  final qrKey = GlobalKey();
  bool fixed = true;
  bool showForm = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      upiC.text = p.getString('qrUpi') ?? '';
      nameC.text = p.getString('qrName') ?? '';
      final a = p.getInt('qrAmt') ?? 0;
      amtC.text = a > 0 ? '$a' : '';
      fixed = p.getBool('qrFixed') ?? true;
      showForm = upiC.text.isEmpty;
    });
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('qrUpi', upiC.text.trim());
    await p.setString('qrName', nameC.text.trim());
    await p.setInt('qrAmt', int.tryParse(amtC.text.trim()) ?? 0);
    await p.setBool('qrFixed', fixed);
  }

  bool get _upiOk => RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(upiC.text.trim());
  int get _amt => int.tryParse(amtC.text.trim()) ?? 0;

  String get _link {
    final q = <String, String>{
      'pa': upiC.text.trim(),
      'pn': nameC.text.trim().isEmpty ? 'दुकान' : nameC.text.trim(),
      'cu': 'INR',
    };
    if (fixed && _amt > 0) q['am'] = _amt.toStringAsFixed(2);
    if (noteC.text.trim().isNotEmpty) q['tn'] = noteC.text.trim();
    return Uri(scheme: 'upi', host: 'pay', queryParameters: q).toString();
  }

  Future<void> _share() async {
    try {
      final b = qrKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/bolo_qr.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      await Share.shareXFiles([XFile(f.path)], text: _amt > 0 ? '₹$_amt का भुगतान इस QR से करें' : 'भुगतान इस QR से करें');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('QR शेयर नहीं हो पाया')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: const Text('🔳 UPI QR', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 30), children: [
        if (_upiOk) ...[
          _card(),
          const SizedBox(height: 12),
          GoldButton('📤 WhatsApp पर भेजें / शेयर', onTap: _share),
        ],
        const SizedBox(height: 14),
        GestureDetector(
          onTap: () => setState(() => showForm = !showForm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
            child: Row(children: [
              const Text('✏️  जानकारी बदलें', style: TextStyle(fontSize: 15, color: B.txt)),
              const Spacer(),
              Icon(showForm ? Icons.expand_less : Icons.expand_more, color: B.dim),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          child: !showForm
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(children: [
                    _field(upiC, 'UPI ID', 'जैसे naam@okaxis', TextInputType.emailAddress),
                    _field(nameC, 'दुकान का नाम', 'जैसे Filtara fashion', TextInputType.text),
                    _field(noteC, 'किस लिए (ज़रूरी नहीं)', 'जैसे बिल नंबर 12', TextInputType.text),
                    if (upiC.text.isNotEmpty && !_upiOk)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('UPI ID सही नहीं लग रही (उसमें @ होना चाहिए)', style: TextStyle(color: B.due)),
                      ),
                  ]),
                ),
        ),
        const SizedBox(height: 12),
        _field(amtC, 'रकम (₹)', 'खाली छोड़ें तो ग्राहक ख़ुद भरेगा', TextInputType.number),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: fixed,
          activeColor: B.gold,
          onChanged: (v) {
            setState(() => fixed = v);
            _save();
          },
          title: const Text('रकम फ़िक्स रखें', style: TextStyle(color: B.txt)),
          subtitle: const Text('ज़्यादातर UPI ऐप में ग्राहक रकम नहीं बदल पाएगा', style: TextStyle(color: B.dim, fontSize: 12.5)),
        ),
        const SizedBox(height: 8),
        const Text('ध्यान दें: कुछ UPI ऐप फिर भी रकम बदलने देते हैं, इसलिए पैसा आने पर रकम एक बार ज़रूर जाँचें।',
            style: TextStyle(color: B.dim, fontSize: 12.5)),
      ]),
    );
  }

  Widget _card() {
    return RepaintBoundary(
      key: qrKey,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(color: B.cream, borderRadius: BorderRadius.circular(26)),
        child: Column(children: [
          Text(nameC.text.isEmpty ? 'मेरी दुकान' : nameC.text,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1D1609))),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Text(
              fixed && _amt > 0 ? '₹ $_amt' : 'रकम ग्राहक भरेगा',
              key: ValueKey('$fixed$_amt'),
              style: TextStyle(fontSize: fixed && _amt > 0 ? 40 : 18, fontWeight: FontWeight.w800, color: const Color(0xFF1D1609)),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: QrImageView(data: _link, version: QrVersions.auto, size: 230, backgroundColor: Colors.white),
          ),
          const SizedBox(height: 8),
          Text('${upiC.text.trim()}${fixed && _amt > 0 ? ' · रकम फ़िक्स' : ''}', style: const TextStyle(fontSize: 13, color: Color(0xFF6F6247))),
        ]),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, String hint, TextInputType t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: t,
          style: const TextStyle(color: B.txt, fontSize: 16),
          decoration: InputDecoration(labelText: label, hintText: hint),
          onChanged: (_) {
            setState(() {});
            _save();
          },
        ),
      );
}
