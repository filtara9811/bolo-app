import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'theme.dart';
import 'wallet.dart';

/// गैलरी की फ़ोटो से QR पढ़ें
Future<String?> qrFromGallery() async {
  final x = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (x == null) return null;
  final c = MobileScannerController(autoStart: false);
  try {
    final cap = await c.analyzeImage(x.path);
    for (final b in cap?.barcodes ?? const <Barcode>[]) {
      if (b.rawValue != null) return b.rawValue;
    }
    return '';
  } catch (_) {
    return '';
  } finally {
    c.dispose();
  }
}

/// UPI ID जोड़ें / बदलें — कैमरे या गैलरी से QR, जाँचें, बीच का निशान
class UpiEditPage extends StatefulWidget {
  final UpiAcc? initial;
  final String? start; // 'scan' | 'gallery'
  final String shop;
  const UpiEditPage({super.key, this.initial, this.start, this.shop = ''});
  @override
  State<UpiEditPage> createState() => _UpiEditPageState();
}

class _UpiEditPageState extends State<UpiEditPage> with WidgetsBindingObserver {
  late final upiC = TextEditingController(text: widget.initial?.upi ?? '');
  late final nameC = TextEditingController(text: widget.initial?.name ?? widget.shop);
  late String mk = widget.initial?.mk ?? '';
  late String img = widget.initial?.img ?? '';
  late bool ok = widget.initial?.ok ?? false;
  String qrName = '';
  bool askAfterCheck = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.start == 'scan') _scan();
      if (widget.start == 'gallery') _gallery();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // UPI ऐप से नाम देखकर लौटे → पूछें
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && askAfterCheck) {
      askAfterCheck = false;
      _askName();
    }
  }

  bool get _good => RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(upiC.text.trim());

  UpiAcc get _acc => UpiAcc(upiC.text.trim(), nameC.text.trim(), mk: mk, img: img, ok: ok);

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  void _apply(String? raw) {
    if (raw == null) return;
    final r = parseUpiQr(raw);
    if (r == null) {
      _snack('इस QR में UPI ID नहीं मिली');
      return;
    }
    setState(() {
      upiC.text = r.$1;
      qrName = r.$2;
      if (nameC.text.trim().isEmpty && r.$2.isNotEmpty) nameC.text = r.$2;
      ok = false;
    });
    _snack('QR मिल गया ✓');
  }

  Future<void> _scan() async {
    final raw = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (mounted) _apply(raw);
  }

  Future<void> _gallery() async {
    final raw = await qrFromGallery();
    if (!mounted || raw == null) return;
    if (raw.isEmpty) {
      _snack('इस फ़ोटो में QR नहीं मिला');
      return;
    }
    _apply(raw);
  }

  Future<void> _check() async {
    if (!_good) return;
    final link = Wallet().upiLink(_acc, 0);
    try {
      askAfterCheck = true;
      await AndroidIntent(action: 'android.intent.action.VIEW', data: link, flags: const [Flag.FLAG_ACTIVITY_NEW_TASK]).launch();
    } catch (_) {
      askAfterCheck = false;
      _snack('फ़ोन में कोई UPI ऐप नहीं मिला');
    }
  }

  Future<void> _askName() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: B.panel,
        title: const Text('UPI ऐप में नाम सही दिखा?', style: TextStyle(color: B.gold2)),
        content: const Text('अगर वहाँ आपका या आपकी दुकान का नाम दिखा, तो पैसा सही जगह जाएगा।', style: TextStyle(color: B.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('नहीं')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: const Text('हाँ, नाम सही है'),
          ),
        ],
      ),
    );
    if (r != null) setState(() => ok = r);
  }

  Future<void> _pickLogo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 300, maxHeight: 300);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final f = await File(x.path).copy('${dir.path}/logo_${DateTime.now().millisecondsSinceEpoch}.png');
    setState(() {
      img = f.path;
      mk = 'img';
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = _acc;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text(widget.initial == null ? 'नई UPI ID' : 'UPI ID बदलें', style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 30), children: [
        Row(children: [
          Expanded(child: _big(Icons.photo_camera_outlined, 'कैमरे से QR स्कैन', _scan)),
          const SizedBox(width: 10),
          Expanded(child: _big(Icons.image_outlined, 'गैलरी से QR फ़ोटो', _gallery)),
        ]),
        const SizedBox(height: 18),
        TextField(
          controller: upiC,
          keyboardType: TextInputType.emailAddress,
          style: const TextStyle(color: B.txt, fontSize: 16),
          onChanged: (_) => setState(() => ok = false),
          decoration: InputDecoration(
            labelText: 'UPI ID',
            hintText: 'जैसे 98xxxxxx@ybl',
            helperText: _good ? '${a.mark.name}${ok ? ' · ✓ नाम जाँचा' : ''}' : null,
            prefixIcon: Padding(padding: const EdgeInsets.all(9), child: UpiBadge(a, size: 28)),
            suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'कैमरे से', icon: const Icon(Icons.qr_code_scanner_rounded, color: B.gold), onPressed: _scan),
              IconButton(tooltip: 'गैलरी से', icon: const Icon(Icons.image_outlined, color: B.gold), onPressed: _gallery),
            ]),
          ),
        ),
        if (qrName.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('QR में लिखा नाम: $qrName', style: const TextStyle(color: B.dim, fontSize: 13)),
        ],
        const SizedBox(height: 14),
        TextField(
          controller: nameC,
          style: const TextStyle(color: B.txt, fontSize: 16),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'दुकान का नाम (QR पर दिखेगा)', hintText: 'जैसे Filtara Fashion'),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _good ? _check : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: B.gold,
            side: const BorderSide(color: B.goldDeep),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: Icon(ok ? Icons.verified_outlined : Icons.shield_outlined),
          label: Text(ok ? 'नाम जाँच लिया ✓ (दोबारा जाँचें)' : 'जाँचें — पैसा किसके नाम जाएगा', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 6),
        const Text('आपका UPI ऐप खुलेगा और बैंक में दर्ज असली नाम दिखाएगा। नाम देखकर वापस आ जाएँ, कोई पैसा नहीं कटेगा।',
            style: TextStyle(color: B.dim, fontSize: 12.5, height: 1.4)),
        const SizedBox(height: 20),
        const Text('QR के बीच का निशान', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _mkChip('', 'अपने आप'),
          _mkChip('pe', 'PhonePe'),
          _mkChip('pt', 'Paytm'),
          _mkChip('gp', 'Google Pay'),
          _mkChip('bh', 'BHIM'),
          _mkChip('bank', 'बैंक'),
          ChoiceChip(
            avatar: Icon(Icons.add_photo_alternate_outlined, size: 18, color: mk == 'img' ? B.onGold : B.gold),
            label: const Text('अपनी फ़ोटो / लोगो'),
            selected: mk == 'img',
            showCheckmark: false,
            selectedColor: B.gold,
            backgroundColor: B.panel2,
            labelStyle: TextStyle(color: mk == 'img' ? B.onGold : B.txt, fontWeight: FontWeight.w600),
            onSelected: (_) => _pickLogo(),
          ),
        ]),
        const SizedBox(height: 18),
        if (_good)
          Center(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
              child: BadgeQr(
                data: Wallet().upiLink(a, 0),
                badge: a.mark.short,
                color: a.mark.color,
                img: a.hasImg ? a.img : '',
                size: 170,
              ),
            ),
          ),
        const SizedBox(height: 20),
        GoldButton(ok ? '✓ नाम सही है — सेव करें' : 'सेव करें', onTap: () {
          if (!_good) {
            _snack('UPI ID सही नहीं लग रही (उसमें @ होना चाहिए)');
            return;
          }
          Navigator.pop(context, _acc);
        }),
      ]),
    );
  }

  Widget _big(IconData i, String t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
          child: Column(children: [
            Icon(i, color: B.gold, size: 28),
            const SizedBox(height: 6),
            Text(t, textAlign: TextAlign.center, style: const TextStyle(color: B.txt, fontSize: 13)),
          ]),
        ),
      );

  Widget _mkChip(String k, String t) {
    final on = mk == k;
    final u = UpiAcc(upiC.text.trim(), '', mk: k);
    return ChoiceChip(
      avatar: UpiBadge(u, size: 20),
      label: Text(t),
      selected: on,
      showCheckmark: false,
      selectedColor: B.gold,
      backgroundColor: B.panel2,
      labelStyle: TextStyle(color: on ? B.onGold : B.txt, fontWeight: FontWeight.w600),
      onSelected: (_) => setState(() => mk = k),
    );
  }
}

/// कैमरे से QR स्कैन — मिलते ही वापस
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final c = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool done = false;
  bool torch = false;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _found(String v) {
    if (done) return;
    done = true;
    Navigator.pop(context, v);
  }

  Future<void> _gallery() async {
    final raw = await qrFromGallery();
    if (!mounted || raw == null) return;
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('इस फ़ोटो में QR नहीं मिला')));
      return;
    }
    _found(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('QR स्कैन करें'),
      ),
      body: Stack(children: [
        MobileScanner(
          controller: c,
          onDetect: (cap) {
            for (final b in cap.barcodes) {
              if (b.rawValue != null) {
                _found(b.rawValue!);
                return;
              }
            }
          },
          errorBuilder: (_, e, __) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.no_photography_outlined, color: B.gold2, size: 40),
                const SizedBox(height: 10),
                Text(
                  e.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'कैमरे की अनुमति नहीं मिली। नीचे "अनुमति दें" दबाकर बोलो को कैमरा चालू करें।'
                      : 'कैमरा नहीं खुला। "दोबारा कोशिश" दबाएँ, या गैलरी से QR फ़ोटो चुनें।',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, height: 1.4),
                ),
                const SizedBox(height: 4),
                Text('(${e.errorCode.name}${e.errorDetails?.message != null ? ': ${e.errorDetails!.message}' : ''})',
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                const SizedBox(height: 14),
                Wrap(spacing: 10, children: [
                  FilledButton(
                    onPressed: () async {
                      try {
                        await c.stop();
                      } catch (_) {}
                      try {
                        await c.start();
                      } catch (_) {}
                    },
                    style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
                    child: const Text('दोबारा कोशिश'),
                  ),
                  OutlinedButton(
                    onPressed: () => const AndroidIntent(action: 'android.settings.APPLICATION_DETAILS_SETTINGS', data: 'package:com.filipra.bolo').launch(),
                    style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: const BorderSide(color: B.goldDeep)),
                    child: const Text('अनुमति दें'),
                  ),
                ]),
              ]),
            ),
          ),
        ),
        // चौखटा
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(border: Border.all(color: B.gold2, width: 3), borderRadius: BorderRadius.circular(24)),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          top: 24,
          child: Text('दुकान पर लगा PhonePe / Paytm / GPay का QR\nचौखटे में लाएँ',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 36,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _btn(Icons.image_outlined, 'गैलरी', _gallery),
            _btn(torch ? Icons.flash_on_rounded : Icons.flash_off_rounded, 'टॉर्च', () {
              c.toggleTorch();
              setState(() => torch = !torch);
            }),
          ]),
        ),
      ]),
    );
  }

  Widget _btn(IconData i, String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle, border: Border.all(color: B.line)),
            child: Icon(i, color: B.gold2),
          ),
          const SizedBox(height: 6),
          Text(t, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ]),
      );
}
