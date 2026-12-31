import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'patti_ctl.dart';
import 'theme.dart';
import 'upi_edit.dart';
import 'native.dart';
import 'wallet.dart';

/// ऐप 1: QR और पैसे — कई UPI ID, Wi-Fi/लिंक/फ़ोन QR, पैसा मिलने की आवाज़
class QrScreen extends StatefulWidget {
  final String? action; // पट्टी से: addUpi, edit:N, extra, share, setup
  const QrScreen({super.key, this.action});
  @override
  State<QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends State<QrScreen> with WidgetsBindingObserver {
  Wallet w = Wallet();
  bool ready = false;
  bool lockOn = false;
  final qrKey = GlobalKey();
  final setupKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load().then((_) => _act());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load(); // अनुमति देकर लौटे
  }

  Future<void> _load() async {
    final nw = await Wallet.load();
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() {
      w = nw;
      lockOn = p.getBool('lockQr') ?? false;
      ready = true;
    });
  }

  Future<void> _act() async {
    final a = widget.action;
    if (a == null) return;
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    if (a == 'addUpi') _editUpi(null);
    if (a == 'scan') _editUpi(null, 'scan');
    if (a == 'gallery') _editUpi(null, 'gallery');
    if (a.startsWith('edit:')) _editUpi(int.tryParse(a.substring(5)));
    if (a == 'extra') _addExtra();
    if (a == 'share') _share();
    if (a == 'setup') {
      final c = setupKey.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 400));
    }
  }

  Future<void> _share() async {
    try {
      final b = qrKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/bolo_qr.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      await Share.shareXFiles([XFile(f.path)], text: w.amt > 0 ? '₹${w.amt} का भुगतान इस QR से करें' : 'भुगतान इस QR से करें');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('QR शेयर नहीं हो पाया')));
    }
  }

  // ───── UPI ID जोड़ें / बदलें (पूरा पेज: कैमरा, गैलरी, जाँचें, निशान) ─────
  Future<void> _editUpi(int? i, [String? start]) async {
    final old = i != null && i < w.upis.length ? w.upis[i] : null;
    final r = await Navigator.push<UpiAcc>(
      context,
      MaterialPageRoute(builder: (_) => UpiEditPage(initial: old, start: start, shop: w.upis.isNotEmpty ? w.upis.first.name : '')),
    );
    if (r == null) return;
    setState(() {
      if (old != null) {
        w.upis[i!] = r;
      } else {
        w.upis.add(r);
        w.sel = w.upis.length - 1;
      }
    });
    await w.save();
    if (lockOn) Native.lockNotify(true, _shop);
  }

  Future<void> _deleteUpi(int i) async {
    setState(() {
      w.upis.removeAt(i);
      if (w.sel >= w.upis.length) w.sel = 0;
    });
    await w.save();
  }

  // ───── Wi-Fi / लिंक / फ़ोन QR ─────
  Future<void> _addExtra() async {
    final k = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('कौन सा QR बनाना है?', style: TextStyle(color: B.gold2, fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          for (final t in [
            ('wifi', Icons.wifi_rounded, 'दुकान का Wi-Fi', 'स्कैन करते ही Wi-Fi जुड़ जाए'),
            ('link', Icons.link_rounded, 'लिंक', 'वेबसाइट, Instagram, Google रिव्यू'),
            ('phone', Icons.call_outlined, 'फ़ोन नंबर', 'स्कैन करते ही आपको कॉल'),
          ])
            ListTile(
              leading: Icon(t.$2, color: B.gold),
              title: Text(t.$3, style: const TextStyle(color: B.txt)),
              subtitle: Text(t.$4, style: const TextStyle(color: B.dim)),
              onTap: () => Navigator.pop(c, t.$1),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (k != null) _editExtra(ExtraQr(k, '', ''), null);
  }

  Future<void> _editExtra(ExtraQr e, int? i) async {
    final tC = TextEditingController(text: e.title);
    final aC = TextEditingController(text: e.a);
    final bC = TextEditingController(text: e.b);
    final (la, ha, ka) = switch (e.kind) {
      'wifi' => ('Wi-Fi का नाम', 'जैसे Filtara-Guest', TextInputType.text),
      'phone' => ('फ़ोन नंबर', 'जैसे 98xxxxxxxx', TextInputType.phone),
      _ => ('लिंक', 'जैसे instagram.com/filtara', TextInputType.url),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: B.panel,
        title: Text(e.kindName, style: const TextStyle(color: B.gold2)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: tC, style: const TextStyle(color: B.txt), decoration: InputDecoration(labelText: 'नाम (ऊपर दिखेगा)', hintText: e.kindName)),
          const SizedBox(height: 10),
          TextField(controller: aC, keyboardType: ka, style: const TextStyle(color: B.txt), decoration: InputDecoration(labelText: la, hintText: ha)),
          if (e.kind == 'wifi') ...[
            const SizedBox(height: 10),
            TextField(controller: bC, style: const TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'पासवर्ड', hintText: 'बिना पासवर्ड हो तो खाली छोड़ें')),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('रद्द करें')),
          FilledButton(
            onPressed: () => Navigator.pop(c, aC.text.trim().isNotEmpty),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: const Text('सेव करें'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = ExtraQr(e.kind, tC.text.trim(), aC.text.trim(), bC.text.trim());
    setState(() => i == null ? w.extras.add(n) : w.extras[i] = n);
    await w.save();
  }

  // ───── पैसा मिलने की आवाज़ ─────
  Future<void> _openListenSettings() async {
    try {
      await const AndroidIntent(action: 'android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS').launch();
    } catch (_) {}
  }

  Future<void> _openAppInfo() async {
    try {
      await const AndroidIntent(action: 'android.settings.APPLICATION_DETAILS_SETTINGS', data: 'package:$kAppId').launch();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = w.cur;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: const Text('QR और पैसे', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'History',
            icon: const Icon(Icons.receipt_long_outlined, color: B.gold2),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HistoryScreen())),
          ),
        ],
      ),
      body: !ready
          ? const SizedBox()
          : w.upis.isEmpty
              ? _welcome()
              : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 30), children: [
              if (c != null) ...[
                _card(c),
                const SizedBox(height: 10),
                _amtChips(),
                const SizedBox(height: 12),
                GoldButton('WhatsApp पर भेजें / सेव करें', onTap: _share),
              ],
              _title('UPI ID', Icons.account_balance_wallet_outlined),
              _upiField(),
              _title('दूसरे QR (पॉपअप में खिसकाकर)', Icons.qr_code_2_rounded),
              for (int i = 0; i < w.extras.length; i++) _extraTile(i),
              _addBtn('Wi-Fi / लिंक / फ़ोन QR जोड़ें', _addExtra),
              _title('पैसा मिलने की आवाज़', Icons.volume_up_outlined),
              _listenCard(),
              _title('लॉक स्क्रीन पर QR', Icons.lock_outline_rounded),
              _lockCard(),
            ]),
    );
  }

  Widget _title(String t, IconData i) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 8),
        child: Row(children: [
          Icon(i, size: 18, color: B.gold),
          const SizedBox(width: 8),
          Text(t, style: const TextStyle(color: B.gold2, fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _addBtn(String t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.add_rounded, color: B.gold, size: 19),
            const SizedBox(width: 6),
            Text(t, style: const TextStyle(color: B.gold, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  // UPI ID वाली जगह: टैप = सारी ID की शीट · कैमरा = QR से जोड़ें
  Widget _upiField() {
    final u = w.cur!;
    return InkWell(
      onTap: _sheet,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
        child: Row(children: [
          UpiBadge(u, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(u.upi, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: B.txt, fontSize: 15.5)),
              Text.rich(TextSpan(children: [
                TextSpan(text: '${u.mark.name} · '),
                TextSpan(text: u.ok ? '✓ नाम जाँचा' : 'नाम नहीं जाँचा', style: TextStyle(color: u.ok ? B.ok : B.gold)),
              ]), style: const TextStyle(color: B.dim, fontSize: 12)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(12), border: Border.all(color: B.goldDeep)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('${w.upis.length} ID', style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 12.5)),
              const Icon(Icons.expand_more_rounded, color: B.gold2, size: 18),
            ]),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _editUpi(null, 'scan'),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.photo_camera_outlined, color: B.onGold, size: 20),
            ),
          ),
        ]),
      ),
    );
  }

  // नीचे की शीट: कैमरा / गैलरी + सारी UPI ID
  Future<void> _sheet() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: B.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sc) => StatefulBuilder(builder: (sc, set) {
        Future<void> go(Future<void> Function() f) async {
          Navigator.pop(sc);
          await f();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: B.line, borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 12),
              Row(children: [
                const Text('मेरी UPI ID', style: TextStyle(color: B.gold2, fontSize: 17, fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(onPressed: () => Navigator.pop(sc), icon: const Icon(Icons.close_rounded, color: B.dim)),
              ]),
              Row(children: [
                Expanded(child: _sheetBtn(Icons.photo_camera_outlined, 'कैमरे से QR स्कैन', () => go(() => _editUpi(null, 'scan')))),
                const SizedBox(width: 10),
                Expanded(child: _sheetBtn(Icons.image_outlined, 'गैलरी से QR फ़ोटो', () => go(() => _editUpi(null, 'gallery')))),
              ]),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(sc).size.height * 0.45),
                child: SingleChildScrollView(
                  child: Column(children: [
                    for (int i = 0; i < w.upis.length; i++)
                      InkWell(
                        onTap: () async {
                          setState(() => w.sel = i);
                          await w.save();
                          if (sc.mounted) Navigator.pop(sc);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.line))),
                          child: Row(children: [
                            UpiBadge(w.upis[i], size: 34),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(i == 0 ? '${w.upis[i].mark.name} · मुख्य' : w.upis[i].mark.name,
                                    style: const TextStyle(color: B.txt, fontWeight: FontWeight.w600, fontSize: 14)),
                                Text(w.upis[i].upi, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: B.dim, fontSize: 12)),
                              ]),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: (w.upis[i].ok ? B.ok : B.gold).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(w.upis[i].ok ? '✓ नाम सही' : 'जाँचें',
                                  style: TextStyle(color: w.upis[i].ok ? B.ok : B.gold, fontSize: 11)),
                            ),
                            if (i == w.sel) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check_circle_outline_rounded, color: B.ok, size: 20)),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert_rounded, color: B.dim),
                              color: B.panel2,
                              onSelected: (v) async {
                                if (v == 'e') return go(() => _editUpi(i));
                                if (v == 'd') await _deleteUpi(i);
                                if (v == 'm') {
                                  setState(() {
                                    w.upis.insert(0, w.upis.removeAt(i));
                                    w.sel = 0;
                                  });
                                  await w.save();
                                }
                                set(() {});
                                if (w.upis.isEmpty && sc.mounted) Navigator.pop(sc);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'e', child: _MenuRow(Icons.edit_outlined, 'Edit / जाँचें')),
                                PopupMenuItem(value: 'm', child: _MenuRow(Icons.star_outline_rounded, 'मुख्य बनाएँ')),
                                PopupMenuItem(value: 'd', child: _MenuRow(Icons.delete_outline_rounded, 'Delete', red: true)),
                              ],
                            ),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 10),
              _addBtn('हाथ से UPI ID लिखें', () => go(() => _editUpi(null))),
            ]),
          ),
        );
      }),
    );
  }

  Widget _sheetBtn(IconData i, String t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
          child: Column(children: [
            Icon(i, color: B.gold, size: 26),
            const SizedBox(height: 5),
            Text(t, style: const TextStyle(color: B.txt, fontSize: 12.5)),
          ]),
        ),
      );

  // पहली बार: सिर्फ़ 2 कदम
  Widget _welcome() => ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 30), children: [
        const Center(child: BoloLogo(size: 56)),
        const SizedBox(height: 12),
        const Text('बोलो में आपका स्वागत है', textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontSize: 21, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('बस 2 कदम — फिर पैसा लेना शुरू', textAlign: TextAlign.center, style: TextStyle(color: B.dim)),
        const SizedBox(height: 22),
        _step('1', 'अपना QR जोड़ें', 'दुकान का QR स्कैन करें — UPI ID और नाम अपने आप भर जाएँगे', Icons.photo_camera_outlined, 'QR स्कैन करें',
            () => _editUpi(null, 'scan'),
            extra: TextButton(onPressed: () => _editUpi(null), child: const Text('या हाथ से UPI ID लिखें', style: TextStyle(color: B.gold)))),
        _step('2', 'पैसा मिलने की आवाज़', '"आपको 500 रुपये प्राप्त हुए" — हर भुगतान पर बोलेगा और हिसाब रखेगा', Icons.notifications_active_outlined,
            w.listenOn ? '✓ चालू है' : 'चालू करें', _openListenSettings,
            done: w.listenOn),
      ]);

  Widget _step(String n, String t, String s, IconData i, String btn, VoidCallback onTap, {Widget? extra, bool done = false}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: done ? null : B.goldGrad, color: done ? B.ok : null),
            child: done ? const Icon(Icons.check_rounded, size: 18, color: B.ink) : Text(n, style: const TextStyle(color: B.onGold, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: const TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 15.5)),
              const SizedBox(height: 3),
              Text(s, style: const TextStyle(color: B.dim, fontSize: 12.5, height: 1.4)),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: onTap,
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
                icon: Icon(i, size: 18),
                label: Text(btn, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (extra != null) extra,
            ]),
          ),
        ]),
      );

  Widget _extraTile(int i) {
    final e = w.extras[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: B.panel2, child: Icon(e.iconData, color: B.gold)),
        title: Text(e.title.isEmpty ? e.kindName : e.title, style: const TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
        subtitle: Text(e.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: B.dim, fontSize: 12.5)),
        trailing: PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: B.dim),
          color: B.panel2,
          onSelected: (v) async {
            if (v == 'e') _editExtra(e, i);
            if (v == 'd') {
              setState(() => w.extras.removeAt(i));
              await w.save();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'e', child: _MenuRow(Icons.edit_outlined, 'Edit')),
            PopupMenuItem(value: 'd', child: _MenuRow(Icons.delete_outline_rounded, 'Delete', red: true)),
          ],
        ),
      ),
    );
  }

  Widget _amtChips() => Row(children: [
        for (final v in [0, 100, 200, 500, 1000])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  setState(() => w.amt = v);
                  await w.save();
                },
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: w.amt == v ? B.gold : B.panel2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: w.amt == v ? B.gold : B.line),
                  ),
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(v == 0 ? 'खुली' : '₹$v',
                          style: TextStyle(color: w.amt == v ? B.onGold : B.txt, fontWeight: FontWeight.w600, fontSize: 13.5)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]);

  Widget _card(UpiAcc c) {
    final m = c.mark;
    return RepaintBoundary(
      key: qrKey,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(color: B.cream, borderRadius: BorderRadius.circular(26)),
        child: Column(children: [
          Text(c.name.isEmpty ? 'मेरी दुकान' : c.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1D1609))),
          Text(w.amt > 0 ? '₹ ${w.amt}' : 'रकम ग्राहक भरेगा',
              style: TextStyle(fontSize: w.amt > 0 ? 36 : 16, fontWeight: FontWeight.w800, color: const Color(0xFF1D1609))),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: BadgeQr(data: w.upiLink(), badge: m.short, color: m.color, img: c.hasImg ? c.img : '', size: 220),
          ),
          const SizedBox(height: 8),
          Text(c.upi, style: const TextStyle(fontSize: 11.5, color: Color(0xFF8A7B5C))),
        ]),
      ),
    );
  }

  Widget _listenCard() {
    final on = w.listenOn;
    return Container(
      key: setupKey,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? B.ok : B.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(on ? Icons.check_circle_rounded : Icons.notifications_off_outlined, color: on ? B.ok : B.dim),
          const SizedBox(width: 8),
          Expanded(
            child: Text(on ? 'चालू है — पैसा आते ही बोलेगा' : 'अभी बंद है',
                style: TextStyle(color: on ? B.ok : B.txt, fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ]),
        const SizedBox(height: 8),
        const Text(
          'PhonePe, Google Pay, Paytm, BHIM या बैंक SMS की "पैसा मिला" सूचना पढ़कर बोलो आवाज़ में बताएगा और History में लिखेगा। सब कुछ सिर्फ़ आपके फ़ोन में रहता है।',
          style: TextStyle(color: B.dim, fontSize: 13, height: 1.4),
        ),
        if (!on) ...[
          const SizedBox(height: 12),
          GoldButton('अनुमति दें  ›', onTap: _openListenSettings),
          const SizedBox(height: 10),
          const Text('खुलने वाली लिस्ट में "बोलो" चालू करें।', style: TextStyle(color: B.txt, fontSize: 13)),
          const SizedBox(height: 6),
          const Text(
            'अगर "Restricted setting" लिखा आए: नीचे वाले बटन से ऐप की जानकारी खोलें → ऊपर ⋮ → "Allow restricted settings" दबाएँ, फिर दोबारा अनुमति दें।',
            style: TextStyle(color: B.dim, fontSize: 12.5, height: 1.4),
          ),
          TextButton.icon(
            onPressed: _openAppInfo,
            icon: const Icon(Icons.info_outline_rounded, color: B.gold, size: 18),
            label: const Text('ऐप की जानकारी खोलें', style: TextStyle(color: B.gold)),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: w.speak,
          activeColor: B.gold,
          onChanged: (v) async {
            await w.setSpeak(v);
            setState(() {});
          },
          title: const Text('बोलकर बताए', style: TextStyle(color: B.txt)),
          subtitle: const Text('"आपको 500 रुपये प्राप्त हुए, रमेश से"', style: TextStyle(color: B.dim, fontSize: 12.5)),
        ),
        TextButton.icon(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PayCheckScreen())),
          icon: const Icon(Icons.fact_check_outlined, color: B.gold, size: 18),
          label: const Text('सूचना जाँच — कौन सा भुगतान पकड़ा, कौन सा नहीं', style: TextStyle(color: B.gold)),
        ),
      ]),
    );
  }
}

extension _Lock on _QrScreenState {
  String get _shop => w.cur?.name.isNotEmpty == true ? w.cur!.name : 'बोलो';

  Future<void> _setLock(bool v) async {
    final p = await SharedPreferences.getInstance();
    if (v && !await Native.notifOk()) {
      try {
        await const AndroidIntent(
          action: 'android.settings.APP_NOTIFICATION_SETTINGS',
          arguments: {'android.provider.extra.APP_PACKAGE': kAppId},
        ).launch();
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('बोलो की सूचनाएँ चालू करें, फिर दोबारा यह बटन दबाएँ')));
      }
      return;
    }
    final ok = await Native.lockNotify(v, _shop);
    await p.setBool('lockQr', v && ok);
    // ignore: invalid_use_of_protected_member
    setState(() => lockOn = v && ok);
  }

  Future<void> _addTile() async {
    final r = await Native.addTile();
    if (r == false && mounted) {
      await showDialog(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: B.panel,
          title: const Text('"बोलो QR" बटन ऐसे जोड़ें', style: TextStyle(color: B.gold2)),
          content: const Text(
            '1. स्क्रीन के ऊपर से दो बार नीचे खींचें\n2. ✏️ (Edit) दबाएँ\n3. "बोलो QR" को खींचकर ऊपर वाले बटनों में रखें\n\nअब लॉक फ़ोन पर भी नीचे खींचकर QR खोल सकते हैं।',
            style: TextStyle(color: B.txt, height: 1.6),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('ठीक है'))],
        ),
      );
    }
  }

  Widget _lockCard() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: lockOn ? B.goldDeep : B.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: lockOn,
            activeColor: B.gold,
            onChanged: _setLock,
            title: const Text('लॉक स्क्रीन पर "QR दिखाएँ"', style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
            subtitle: const Text('फ़ोन खोले बिना ग्राहक को बड़ा QR दिखाएँ। लॉक पर सिर्फ़ QR खुलेगा — History और कमाई नहीं।',
                style: TextStyle(color: B.dim, fontSize: 12.5, height: 1.4)),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _addTile,
            style: OutlinedButton.styleFrom(
              foregroundColor: B.gold,
              side: const BorderSide(color: B.goldDeep),
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.qr_code_2_rounded),
            label: const Text('ऊपर वाले बटनों में "बोलो QR" जोड़ें'),
          ),
        ]),
      );
}

class _MenuRow extends StatelessWidget {
  final IconData i;
  final String t;
  final bool red;
  const _MenuRow(this.i, this.t, {this.red = false});
  @override
  Widget build(BuildContext context) {
    final c = red ? B.due : B.txt;
    return Row(children: [Icon(i, size: 19, color: c), const SizedBox(width: 10), Text(t, style: TextStyle(color: c))]);
  }
}

/// History — सारे भुगतान, तारीख़ के हिसाब से
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  Wallet w = Wallet();
  DateTime? day;
  String? app;
  Timer? t;

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(seconds: 4), (_) => _load());
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final nw = await Wallet.load();
    if (mounted) setState(() => w = nw);
  }

  bool _same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final apps = {for (final x in w.log) x.app}.toList()..sort();
    final list = w.log.where((x) => (day == null || _same(x.t, day!)) && (app == null || x.app == app)).toList();
    final sum = list.fold<double>(0, (a, b) => a + b.amt);
    final rows = <Widget>[];
    DateTime? last;
    for (final x in list) {
      if (last == null || !_same(last, x.t)) {
        final tot = list.where((y) => _same(y.t, x.t)).fold<double>(0, (a, b) => a + b.amt);
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          child: Row(children: [
            Text(dayName(x.t), style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(rs(tot), style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
          ]),
        ));
        last = x.t;
      }
      rows.add(Container(
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: B.panel2,
            child: x.from.isEmpty
                ? const Icon(Icons.person_outline_rounded, color: B.gold)
                : Text(x.from.characters.first.toUpperCase(), style: const TextStyle(color: B.gold, fontWeight: FontWeight.w800)),
          ),
          title: Text(x.from.isEmpty ? 'नाम नहीं आया' : x.from, style: const TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
          subtitle: Text('${x.app} · ${hhmm(x.t)}', style: const TextStyle(color: B.dim, fontSize: 12.5)),
          trailing: Text('+${rs(x.amt)}', style: const TextStyle(color: B.ok, fontWeight: FontWeight.w800, fontSize: 15)),
        ),
      ));
    }

    Widget chip(String t, bool on, VoidCallback f, {IconData? i}) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            avatar: i == null ? null : Icon(i, size: 16, color: on ? B.onGold : B.gold),
            label: Text(t),
            selected: on,
            showCheckmark: false,
            selectedColor: B.gold,
            backgroundColor: B.panel2,
            labelStyle: TextStyle(color: on ? B.onGold : B.txt, fontWeight: FontWeight.w600),
            onSelected: (_) => f(),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: const Text('History', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'सूचना जाँच',
            icon: const Icon(Icons.fact_check_outlined, color: B.gold2),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PayCheckScreen())),
          ),
          IconButton(
            tooltip: 'तारीख़ चुनें',
            icon: const Icon(Icons.calendar_month_outlined, color: B.gold2),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: day ?? today,
                firstDate: DateTime(2025),
                lastDate: today,
              );
              if (d != null) setState(() => day = d);
            },
          ),
        ],
      ),
      body: Column(children: [
        SizedBox(
          height: 50,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 6, 12, 6), children: [
            chip('All', day == null, () => setState(() => day = null)),
            for (int i = 0; i < 14; i++)
              chip(dayName(today.subtract(Duration(days: i))), day != null && _same(day!, today.subtract(Duration(days: i))),
                  () => setState(() => day = today.subtract(Duration(days: i)))),
          ]),
        ),
        if (apps.length > 1)
          SizedBox(
            height: 46,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 2, 12, 6), children: [
              chip('सभी ऐप', app == null, () => setState(() => app = null)),
              for (final a in apps) chip(a, app == a, () => setState(() => app = a)),
            ]),
          ),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            const Icon(Icons.account_balance_wallet_outlined, color: B.onGold, size: 28),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(rs(sum), style: const TextStyle(color: B.onGold, fontSize: 26, fontWeight: FontWeight.w800)),
              Text('${list.length} भुगतान · ${day == null ? 'सभी दिन' : dayName(day!)}', style: const TextStyle(color: B.onGold)),
            ]),
          ]),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(w.listenOn ? 'कोई भुगतान नहीं मिला' : 'पहले "QR और पैसे" में पैसा मिलने की आवाज़ चालू करें',
                      textAlign: TextAlign.center, style: const TextStyle(color: B.dim)),
                )
              : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: rows),
        ),
      ]),
    );
  }
}

/// सूचना जाँच — फ़ोन पर आई पैसे वाली सूचनाएँ और बोलो ने क्या किया
class PayCheckScreen extends StatefulWidget {
  const PayCheckScreen({super.key});
  @override
  State<PayCheckScreen> createState() => _PayCheckScreenState();
}

class _PayCheckScreenState extends State<PayCheckScreen> {
  List<Map> items = [];
  List<Map> pkgs = [];
  int beat = 0;
  bool on = false;
  Timer? t;

  @override
  void initState() {
    super.initState();
    _load();
    t = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    List<Map> l = [];
    try {
      l = (jsonDecode(p.getString('payDebug') ?? '[]') as List).cast<Map>().reversed.toList();
    } catch (_) {}
    List<Map> pk = [];
    try {
      pk = (jsonDecode(p.getString('payPkgs') ?? '[]') as List).cast<Map>().reversed.toList();
    } catch (_) {}
    if (mounted) setState(() {
      items = l;
      pkgs = pk;
      beat = p.getInt('nlBeat') ?? 0;
      on = p.getBool('nlOn') ?? false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: const Text('सूचना जाँच', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? B.ok : B.due)),
          child: Text(
            on
                ? 'सूचना पढ़ने की अनुमति चालू है। अब किसी से ₹1 भेजवाएँ — नीचे दिखेगा कि सूचना आई या नहीं।'
                : 'सूचना पढ़ने की अनुमति बंद है या फ़ोन ने बोलो को रोक दिया है। "QR और पैसे" में दोबारा अनुमति दें।',
            style: TextStyle(color: on ? B.ok : B.due, height: 1.4),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              beat == 0
                  ? 'बोलो को अभी तक एक भी सूचना नहीं मिली — फ़ोन ने सूचना पढ़ने वाली सेवा रोकी हुई है।'
                  : 'आख़िरी सूचना मिली: ${hhmm(DateTime.fromMillisecondsSinceEpoch(beat))} (${dayName(DateTime.fromMillisecondsSinceEpoch(beat))})',
              style: TextStyle(color: beat == 0 ? B.due : B.ok, fontWeight: FontWeight.w600),
            ),
            if (pkgs.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('हाल में इन ऐप की सूचना आई (सिर्फ़ नाम):', style: TextStyle(color: B.dim, fontSize: 12)),
              const SizedBox(height: 4),
              Text(pkgs.map((e) => '${e['p']}').join('\n'), style: const TextStyle(color: B.txt, fontSize: 11.5, height: 1.45)),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        const Text('यहाँ सिर्फ़ रकम (₹) वाली सूचनाएँ दिखती हैं। OTP वाली कभी नहीं रखी जातीं। कुछ गड़बड़ लगे तो इस स्क्रीन का स्क्रीनशॉट भेजें।',
            style: TextStyle(color: B.dim, fontSize: 12.5, height: 1.4)),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 30),
            child: Text('अभी तक कोई पैसे वाली सूचना नहीं आई।\nजिस फ़ोन में बोलो है, पैसा उसी फ़ोन के UPI ऐप में आना चाहिए।',
                textAlign: TextAlign.center, style: TextStyle(color: B.dim, height: 1.5)),
          ),
        for (final m in items)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('${m['app']}', style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Text(hhmm(DateTime.fromMillisecondsSinceEpoch((m['t'] as num).toInt())), style: const TextStyle(color: B.dim, fontSize: 12)),
                const Spacer(),
                Flexible(
                  child: Text('${m['r']}',
                      textAlign: TextAlign.right,
                      style: TextStyle(color: '${m['r']}'.startsWith('✓') ? B.ok : B.gold, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ]),
              const SizedBox(height: 6),
              Text('${m['ti']}', style: const TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
              Text('${m['tx']}', style: const TextStyle(color: B.dim, fontSize: 12.5)),
            ]),
          ),
      ]),
    );
  }
}
