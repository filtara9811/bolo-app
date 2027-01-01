import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'native.dart';
import 'sheet.dart';
import 'theme.dart';
import 'wallet.dart';

/// कार्ड की जानकारी
class BizCard {
  String shop = '', person = '', phone = '', addr = '', work = '', web = '', logo = '';
  int design = 0;
  String size = 'card'; // card | status | poster
  String qr = 'contact'; // contact | wa | upi

  Map<String, dynamic> toJson() => {'s': shop, 'p': person, 'ph': phone, 'a': addr, 'w': work, 'web': web, 'l': logo, 'd': design, 'sz': size, 'qr': qr};

  static Future<BizCard> load() async {
    final p = await SharedPreferences.getInstance();
    final c = BizCard();
    final raw = p.getString('bizCard');
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map;
        c
          ..shop = '${m['s'] ?? ''}'
          ..person = '${m['p'] ?? ''}'
          ..phone = '${m['ph'] ?? ''}'
          ..addr = '${m['a'] ?? ''}'
          ..work = '${m['w'] ?? ''}'
          ..web = '${m['web'] ?? ''}'
          ..logo = '${m['l'] ?? ''}'
          ..design = (m['d'] as num?)?.toInt() ?? 0
          ..size = '${m['sz'] ?? 'card'}'
          ..qr = '${m['qr'] ?? 'contact'}';
      } catch (_) {}
    } else {
      // पहली बार: QR ऐप से दुकान का नाम
      final w = await Wallet.load();
      c.shop = w.cur?.name ?? '';
    }
    return c;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('bizCard', jsonEncode(toJson()));
  }

  String get digits {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }
}

/// 6 डिज़ाइन
class CardLook {
  final String name;
  final List<Color> bg;
  final Color title, text, accent, border;
  final bool light;
  const CardLook(this.name, this.bg, this.title, this.text, this.accent, this.border, {this.light = false});
}

const kLooks = [
  CardLook('शाही काला-सुनहरा', [Color(0xFF1F1A12), Color(0xFF2E2616)], Color(0xFFF0D999), Color(0xFFE9DFC8), Color(0xFFD6B25E), Color(0xFFD6B25E)),
  CardLook('क्रीम सादा', [Color(0xFFFBF6EA), Color(0xFFF3E9D2)], Color(0xFF1D1609), Color(0xFF3A3020), Color(0xFF8A6A22), Color(0xFFE2D4B0), light: true),
  CardLook('हरा भरोसा', [Color(0xFF0F4A33), Color(0xFF1F6F4E)], Colors.white, Color(0xFFE3F4E9), Color(0xFFBFE8CF), Color(0xFF2C7A57)),
  CardLook('मैरून शादी', [Color(0xFF5A1629), Color(0xFF9E2F4A)], Colors.white, Color(0xFFF6E3E8), Color(0xFFF0D999), Color(0xFFB8485F)),
  CardLook('नीला दफ़्तर', [Color(0xFF22407A), Color(0xFF3C6DB5)], Colors.white, Color(0xFFE2EBFA), Color(0xFFBFD3F5), Color(0xFF4A78BF)),
  CardLook('लाल दुकान', [Colors.white, Colors.white], Color(0xFFC8432F), Color(0xFF3A2A26), Color(0xFFC8432F), Color(0xFFC8432F), light: true),
];

const kSizes = [('card', 'विज़िटिंग कार्ड'), ('status', 'WhatsApp स्टेटस'), ('poster', 'दुकान पोस्टर (A4)')];
const kQrKinds = [('contact', 'नंबर सेव हो'), ('wa', 'WhatsApp चैट'), ('upi', 'UPI भुगतान')];

// ═════════════ मुख्य स्क्रीन ═════════════
class CardScreen extends StatefulWidget {
  const CardScreen({super.key});
  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  BizCard c = BizCard();
  Wallet w = Wallet();
  bool ready = false;
  final boundary = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final nc = await BizCard.load();
    final nw = await Wallet.load();
    if (!mounted) return;
    setState(() {
      c = nc;
      w = nw;
      ready = true;
    });
    if (c.phone.isEmpty && c.person.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _edit());
  }

  String get _qrData {
    switch (c.qr) {
      case 'wa':
        return c.digits.isEmpty ? 'https://wa.me/' : 'https://wa.me/91${c.digits}?text=${Uri.encodeComponent('नमस्ते ${c.shop} 🙏')}';
      case 'upi':
        return w.cur == null ? 'upi://pay' : w.upiLink(w.cur, 0);
      default:
        return cardVcard(c);
    }
  }

  String get _qrHint => switch (c.qr) {
        'wa' => 'ग्राहक स्कैन करे → सीधा आपकी WhatsApp चैट खुले',
        'upi' => w.cur == null ? 'पहले "QR और पैसे" में UPI ID जोड़ें' : 'ग्राहक स्कैन करे → सीधा आपको भुगतान (${w.cur!.upi})',
        _ => 'ग्राहक स्कैन करे → आपका नाम, नंबर, पता सीधा उसके फ़ोन में सेव हो जाए',
      };

  Future<File?> _png() async {
    await Future.delayed(const Duration(milliseconds: 60));
    final ro = boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (ro == null) return null;
    final img = await ro.toImage(pixelRatio: c.size == 'poster' ? 6 : 4);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/bolo_card_${c.size}.png');
    await f.writeAsBytes(bd!.buffer.asUint8List());
    return f;
  }

  Future<void> _share() async {
    final f = await _png();
    if (f == null) return;
    await Share.shareXFiles([XFile(f.path)], text: c.shop);
  }

  Future<void> _saveImg() async {
    final f = await _png();
    if (f == null) return;
    final ok = await Native.saveImage(await f.readAsBytes(), 'बोलो_कार्ड_${DateTime.now().millisecondsSinceEpoch}.png');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? '✓ गैलरी में सेव हो गया (Pictures › Bolo)' : 'सेव नहीं हुआ — "भेजें" से सेव करें')));
  }

  Future<void> _edit() async {
    final r = await openSheet<bool>(context, CardEdit(c: c), h: 0.94);
    if (r == true) {
      await c.save();
      if (mounted) setState(() {});
    }
  }

  Future<void> _design() async {
    await openSheet(context, CardDesign(c: c, onChange: () => setState(() {})), h: 0.9);
    await c.save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: Text('डिजिटल कार्ड', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
      body: !ready
          ? const SizedBox()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16), children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.52),
                  child: FittedBox(
                    child: RepaintBoundary(key: boundary, child: CardView(c: c, qr: _qrData)),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: _b('WhatsApp पर भेजें', _share, bg: const Color(0xFF1D3B2C), fg: const Color(0xFFBFE8CF), icon: Icons.share_outlined)),
                const SizedBox(width: 10),
                Expanded(child: _b('फ़ोटो सेव करें', _saveImg, border: B.goldDeep, fg: B.gold2, icon: Icons.download_rounded)),
              ]),
              const SizedBox(height: 16),
              Text('QR क्या करे?', style: TextStyle(color: B.dim, fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final q in kQrKinds)
                  ChoiceChip(
                    label: Text(q.$2),
                    selected: c.qr == q.$1,
                    showCheckmark: false,
                    selectedColor: B.gold.withValues(alpha: 0.2),
                    backgroundColor: B.panel,
                    side: BorderSide(color: c.qr == q.$1 ? B.gold : B.line),
                    labelStyle: TextStyle(color: c.qr == q.$1 ? B.gold2 : B.txt, fontWeight: FontWeight.w700),
                    onSelected: (_) {
                      setState(() => c.qr = q.$1);
                      c.save();
                    },
                  ),
              ]),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
                child: Text(_qrHint, style: TextStyle(color: B.dim, height: 1.45)),
              ),
            ]),
      bottomNavigationBar: !ready
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Row(children: [
                  Expanded(child: _b('जानकारी बदलें', _edit, border: B.goldDeep, fg: B.gold2, icon: Icons.edit_outlined, h: 52)),
                  const SizedBox(width: 10),
                  Expanded(child: _b('डिज़ाइन बदलें', _design, gold: true, icon: Icons.palette_outlined, h: 52)),
                ]),
              ),
            ),
    );
  }

  Widget _b(String t, VoidCallback onTap, {Color? bg, Color? fg, Color? border, IconData? icon, bool gold = false, double h = 48}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: h,
          decoration: BoxDecoration(
            gradient: gold ? B.goldGrad : null,
            color: gold ? null : (bg ?? B.panel),
            borderRadius: BorderRadius.circular(16),
            border: border == null ? null : Border.all(color: border),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: gold ? B.onGold : fg), const SizedBox(width: 6)],
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: gold ? B.onGold : fg, fontWeight: FontWeight.w800, fontSize: 14))),
          ]),
        ),
      );
}

String cardVcard(BizCard c) => [
      'BEGIN:VCARD',
      'VERSION:3.0',
      'FN:${c.person.split('·').first.trim().isEmpty ? c.shop : c.person.split('·').first.trim()}',
      if (c.shop.isNotEmpty) 'ORG:${c.shop}',
      if (c.digits.isNotEmpty) 'TEL;TYPE=CELL:+91${c.digits}',
      if (c.addr.isNotEmpty) 'ADR:;;${c.addr};;;;',
      if (c.web.isNotEmpty) 'URL:${c.web}',
      if (c.work.isNotEmpty) 'NOTE:${c.work}',
      'END:VCARD',
    ].join('\n');

// ═════════════ कार्ड की बनावट (तीनों आकार) ═════════════
class CardView extends StatelessWidget {
  final BizCard c;
  final String qr;
  final double scale;
  const CardView({super.key, required this.c, required this.qr, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final L = kLooks[c.design.clamp(0, kLooks.length - 1)];
    final size = switch (c.size) {
      'status' => const Size(270, 480),
      'poster' => const Size(300, 424),
      _ => const Size(350, 200),
    };
    final logo = Container(
      width: c.size == 'card' ? 46 : 64,
      height: c.size == 'card' ? 46 : 64,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: L.light ? L.accent.withValues(alpha: 0.15) : const Color(0xFFF0D999), borderRadius: BorderRadius.circular(12)),
      child: c.logo.isNotEmpty && File(c.logo).existsSync()
          ? Image.file(File(c.logo), fit: BoxFit.cover, width: 64, height: 64)
          : Text(c.shop.isEmpty ? 'B' : c.shop.characters.first.toUpperCase(),
              style: TextStyle(color: L.light ? L.accent : const Color(0xFF1D1609), fontWeight: FontWeight.w800, fontSize: c.size == 'card' ? 20 : 28)),
    );
    Widget line(IconData i, String t, {double fs = 11}) => t.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: fs + 2, color: L.accent),
              const SizedBox(width: 6),
              Flexible(child: Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.text, fontSize: fs, height: 1.25))),
            ]),
          );
    final qrBox = Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
      child: QrImageView(
        data: qr,
        size: c.size == 'card' ? 78 : (c.size == 'status' ? 130 : 140),
        padding: EdgeInsets.zero,
        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF1D1609)),
        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF1D1609)),
      ),
    );
    final qrCap = switch (c.qr) { 'wa' => 'स्कैन करें — WhatsApp पर बात करें', 'upi' => 'स्कैन करें — भुगतान करें', _ => 'स्कैन करें — नंबर सेव करें' };
    final phone = c.digits.isEmpty ? '' : '+91 ${c.digits.length == 10 ? '${c.digits.substring(0, 5)} ${c.digits.substring(5)}' : c.digits}';

    final Widget inner = c.size == 'card'
        ? Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  logo,
                  const SizedBox(height: 8),
                  Text(c.shop.isEmpty ? 'दुकान का नाम' : c.shop, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.title, fontSize: 18, fontWeight: FontWeight.w800)),
                  if (c.person.isNotEmpty) Text(c.person, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.text.withValues(alpha: 0.85), fontSize: 11.5)),
                  line(Icons.phone_outlined, phone),
                  line(Icons.location_on_outlined, c.addr),
                  if (c.web.isNotEmpty) line(Icons.language_rounded, c.web),
                ]),
              ),
              Column(mainAxisAlignment: MainAxisAlignment.end, children: [qrBox]),
            ]),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
            child: Column(children: [
              if (c.size == 'poster') Text('हमसे जुड़ें', style: TextStyle(color: L.accent, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
              if (c.size == 'poster') const SizedBox(height: 8),
              logo,
              const SizedBox(height: 10),
              Text(c.shop.isEmpty ? 'दुकान का नाम' : c.shop, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(color: L.title, fontSize: 24, fontWeight: FontWeight.w800, height: 1.15)),
              if (c.person.isNotEmpty) Text(c.person, textAlign: TextAlign.center, style: TextStyle(color: L.text.withValues(alpha: 0.85), fontSize: 13)),
              if (c.work.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: L.accent.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
                  child: Text(c.work, textAlign: TextAlign.center, style: TextStyle(color: L.title, fontSize: 11.5, fontWeight: FontWeight.w600)),
                ),
              ],
              const Spacer(),
              qrBox,
              const SizedBox(height: 6),
              Text(qrCap, style: TextStyle(color: L.text, fontSize: 11)),
              const Spacer(),
              line(Icons.phone_outlined, phone, fs: 13),
              line(Icons.location_on_outlined, c.addr, fs: 12),
              if (c.web.isNotEmpty) line(Icons.language_rounded, c.web, fs: 12),
              const SizedBox(height: 10),
              Text('बोलो ऐप से बना', style: TextStyle(color: L.text.withValues(alpha: 0.45), fontSize: 8.5)),
            ]),
          );

    return Container(
      width: size.width,
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(c.size == 'card' ? 18 : 22),
        border: Border.all(color: L.border, width: c.design == 5 ? 2.5 : 1.3),
      ),
      child: Stack(children: [
        Positioned(
          right: -50,
          top: -60,
          child: Container(width: 170, height: 170, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: L.accent.withValues(alpha: 0.22)))),
        ),
        Positioned.fill(child: inner),
      ]),
    );
  }
}

// ═════════════ डिज़ाइन चुनें ═════════════
class CardDesign extends StatefulWidget {
  final BizCard c;
  final VoidCallback onChange;
  const CardDesign({super.key, required this.c, required this.onChange});
  @override
  State<CardDesign> createState() => _CardDesignState();
}

class _CardDesignState extends State<CardDesign> {
  BizCard get c => widget.c;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Text('डिज़ाइन चुनें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 20), children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.6,
          children: [
            for (var i = 0; i < kLooks.length; i++)
              GestureDetector(
                onTap: () {
                  setState(() => c.design = i);
                  widget.onChange();
                },
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.design == i ? B.gold : Colors.transparent, width: 2.5),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: kLooks[i].bg, begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: kLooks[i].border, width: i == 5 ? 2 : 1),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(kLooks[i].name, style: TextStyle(color: kLooks[i].title, fontWeight: FontWeight.w800, fontSize: 14)),
                      Text(c.shop.isEmpty ? 'आपकी दुकान' : c.shop, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kLooks[i].text, fontSize: 11.5)),
                      const Spacer(),
                      if (c.design == i) Align(alignment: Alignment.bottomRight, child: Icon(Icons.check_circle_rounded, color: kLooks[i].accent, size: 20)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text('कार्ड का आकार', style: TextStyle(color: B.dim, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in kSizes)
            ChoiceChip(
              label: Text(s.$2),
              selected: c.size == s.$1,
              showCheckmark: false,
              selectedColor: B.gold.withValues(alpha: 0.2),
              backgroundColor: B.panel,
              side: BorderSide(color: c.size == s.$1 ? B.gold : B.line),
              labelStyle: TextStyle(color: c.size == s.$1 ? B.gold2 : B.txt, fontWeight: FontWeight.w700),
              onSelected: (_) {
                setState(() => c.size = s.$1);
                widget.onChange();
              },
            ),
        ]),
        const SizedBox(height: 10),
        Text('एक ही जानकारी से तीनों बनें — स्टेटस में लगाएँ, या A4 छापकर काउंटर पर।', style: TextStyle(color: B.dim, height: 1.5)),
      ]),
    );
  }
}

// ═════════════ जानकारी बदलें ═════════════
class CardEdit extends StatefulWidget {
  final BizCard c;
  const CardEdit({super.key, required this.c});
  @override
  State<CardEdit> createState() => _CardEditState();
}

class _CardEditState extends State<CardEdit> {
  BizCard get c => widget.c;
  late final shop = TextEditingController(text: c.shop);
  late final person = TextEditingController(text: c.person);
  late final phone = TextEditingController(text: c.phone);
  late final addr = TextEditingController(text: c.addr);
  late final work = TextEditingController(text: c.work);
  late final web = TextEditingController(text: c.web);
  late String logo = c.logo;

  Future<void> _logo() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.photo_library_outlined, color: B.gold2), title: Text('गैलरी से', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.gallery)),
          ListTile(leading: Icon(Icons.photo_camera_outlined, color: B.gold2), title: Text('कैमरे से', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.camera)),
          if (logo.isNotEmpty)
            ListTile(leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent), title: Text('लोगो हटाएँ', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, null)),
        ]),
      ),
    );
    if (src == null) {
      if (mounted && logo.isNotEmpty) setState(() => logo = '');
      return;
    }
    final x = await ImagePicker().pickImage(source: src, maxWidth: 600, maxHeight: 600);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/card_logo_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(x.path).copy(f.path);
    if (mounted) setState(() => logo = f.path);
  }

  Future<void> _mic(TextEditingController t) async {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('बोलिए…'), duration: Duration(seconds: 2)));
    final r = await Native.listen();
    if (r != null && mounted) setState(() => t.text = r);
  }

  Widget _f(TextEditingController t, String label, {TextInputType? kb, bool mic = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: t,
          keyboardType: kb,
          style: TextStyle(color: B.txt, fontSize: 15),
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: mic ? IconButton(onPressed: () => _mic(t), icon: Icon(Icons.mic_none_rounded, color: B.gold2)) : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Text('जानकारी बदलें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
        InkWell(
          onTap: _logo,
          borderRadius: BorderRadius.circular(16),
          child: Row(children: [
            Container(
              width: 64,
              height: 64,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFF0D999), borderRadius: BorderRadius.circular(16)),
              child: logo.isNotEmpty ? Image.file(File(logo), fit: BoxFit.cover, width: 64, height: 64) : Icon(Icons.add_photo_alternate_outlined, color: B.onGold),
            ),
            const SizedBox(width: 14),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('लोगो / फ़ोटो बदलें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
              Text('गैलरी या कैमरे से', style: TextStyle(color: B.dim, fontSize: 12)),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        _f(shop, 'दुकान का नाम', mic: true),
        _f(person, 'आपका नाम · पद (जैसे आशु कुरैशी · मालिक)', mic: true),
        _f(phone, 'मोबाइल / WhatsApp', kb: TextInputType.phone),
        _f(addr, 'पता', mic: true),
        _f(work, 'काम (एक लाइन) — जैसे लहंगा, सूट — थोक और खुदरा', mic: true),
        _f(web, 'Instagram / वेबसाइट (ज़रूरी नहीं)', kb: TextInputType.url),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 12 + MediaQuery.of(context).viewInsets.bottom * 0),
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: () {
                c
                  ..shop = shop.text.trim()
                  ..person = person.text.trim()
                  ..phone = phone.text.trim()
                  ..addr = addr.text.trim()
                  ..work = work.text.trim()
                  ..web = web.text.trim()
                  ..logo = logo;
                Navigator.pop(context, true);
              },
              style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              icon: const Icon(Icons.check_rounded),
              label: const Text('कार्ड बनाएँ', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            ),
          ),
        ),
      ),
    );
  }
}
