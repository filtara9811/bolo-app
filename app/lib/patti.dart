import 'dart:async';
import 'dart:math' as math;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'patti_ctl.dart';
import 'theme.dart';

/// हर ऐप के ऊपर तैरने वाली पट्टी (अलग इंजन में चलती है)
class PattiApp extends StatelessWidget {
  const PattiApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: boloTheme(),
        home: const _Patti(),
      );
}

enum _M { small, open, rani }

class _Patti extends StatefulWidget {
  const _Patti();
  @override
  State<_Patti> createState() => _PattiState();
}

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  _M mode = _M.small;
  int tab = 0; // 0 = QR, 1 = मेरे ऐप
  String upi = '', shop = '';
  int amt = 0;
  List<String> owned = [];
  double y = 0;
  late final AnimationController pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  String raniMsg = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    if (!mounted) return;
    setState(() {
      upi = p.getString('qrUpi') ?? '';
      shop = p.getString('qrName') ?? '';
      amt = p.getInt('qrAmt') ?? 0;
      owned = p.getStringList('owned') ?? kStarter;
      y = p.getDouble('ovY') ?? 0;
    });
  }

  Future<void> _size(_M m) async {
    await _load();
    if (!mounted) return;
    setState(() {
      mode = m;
      raniMsg = '';
    });
    try {
      if (m == _M.small) {
        await FlutterOverlayWindow.resizeOverlay(kSmallW, kSmallH, true);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
      } else {
        final w = m == _M.open ? kOpenW : kRaniW;
        final h = m == _M.open ? kOpenH : kRaniH;
        await FlutterOverlayWindow.resizeOverlay(w, h, false);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, 0));
      }
    } catch (_) {}
  }

  /// खींचकर छोड़ने के बाद पट्टी फिर दाएँ किनारे से चिपके
  Future<void> _snap() async {
    if (mode != _M.small) return;
    try {
      final pos = await FlutterOverlayWindow.getOverlayPosition();
      y = pos.y;
      final p = await SharedPreferences.getInstance();
      await p.setDouble('ovY', y);
      if (pos.x.abs() > 1) await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
    } catch (_) {}
  }

  Future<void> _openApp([String? target]) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (target != null) await p.setString('ovOpen', target);
    } catch (_) {}
    try {
      await const AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: kAppId,
        componentName: kActivity,
        flags: [Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_REORDER_TO_FRONT],
      ).launch();
    } catch (_) {}
    await _size(_M.small);
  }

  Future<void> _launchPkg(String pkg, String name) async {
    try {
      await AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: pkg,
        flags: const [Flag.FLAG_ACTIVITY_NEW_TASK],
      ).launch();
      await _size(_M.small);
    } catch (_) {
      setState(() => raniMsg = '$name इस फ़ोन में नहीं मिला');
    }
  }

  String get _upiLink {
    final q = <String, String>{'pa': upi, 'pn': shop.isEmpty ? 'दुकान' : shop, 'cu': 'INR'};
    if (amt > 0) q['am'] = amt.toStringAsFixed(2);
    return Uri(scheme: 'upi', host: 'pay', queryParameters: q).toString();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(a), alignment: Alignment.centerRight, child: c),
        ),
        child: switch (mode) {
          _M.small => KeyedSubtree(key: const ValueKey('s'), child: _small()),
          _M.open => KeyedSubtree(key: const ValueKey('o'), child: _panel()),
          _M.rani => KeyedSubtree(key: const ValueKey('r'), child: _rani()),
        },
      ),
    );
  }

  // ───── किनारे की पट्टी ─────
  Widget _small() {
    final now = DateTime.now();
    return Listener(
      onPointerUp: (_) => Future.delayed(const Duration(milliseconds: 120), _snap),
      child: GestureDetector(
        onTap: () => _size(_M.open),
        onLongPress: () => _size(_M.rani),
        child: Container(
          margin: const EdgeInsets.only(left: 4, top: 4, bottom: 4),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1D3B2C), Color(0xFF11241A)]),
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
            border: Border.all(color: const Color(0xFF2C5A42), width: 1.4),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 14, offset: Offset(-3, 5))],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            const Text('आज', style: TextStyle(fontSize: 10, color: Color(0xFFB9D8C6))),
            Text('${now.day}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white, height: 1.05)),
            const SizedBox(height: 2),
            const Text('🔳 QR', style: TextStyle(fontSize: 11, color: B.gold2)),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 3),
              decoration: const BoxDecoration(
                gradient: B.goldGrad,
                borderRadius: BorderRadius.only(bottomLeft: Radius.circular(16)),
              ),
              child: const Text('बोलो', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: B.onGold)),
            ),
          ]),
        ),
      ),
    );
  }

  // ───── टैप = बोलो पैनल ─────
  Widget _panel() {
    return Container(
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: B.cream,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(children: [
        Row(children: [
          const BoloLogo(size: 34),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('बोलो', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Color(0xFF1D1609))),
            Text('Powered by Filipra', style: TextStyle(fontSize: 10.5, color: Color(0xFF8A7B5C))),
          ]),
          const Spacer(),
          _roundBtn('🎙️', () => _size(_M.rani)),
          const SizedBox(width: 8),
          _roundBtn('✕', () => _size(_M.small)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _tab('🔳 QR', 0),
          const SizedBox(width: 8),
          _tab('🧩 मेरे ऐप', 1),
        ]),
        const SizedBox(height: 12),
        Expanded(child: tab == 0 ? _qrTab() : _appsTab()),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () => _openApp(),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: const Color(0xFF16130E), borderRadius: BorderRadius.circular(16)),
            child: const Text('बोलो ऐप खोलें ›', textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ),
      ]),
    );
  }

  Widget _roundBtn(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0xFFEFE6D2), shape: BoxShape.circle),
          child: Text(t, style: const TextStyle(fontSize: 16, color: Color(0xFF5A4D33))),
        ),
      );

  Widget _tab(String t, int i) => Expanded(
        child: GestureDetector(
          onTap: () => setState(() => tab = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: tab == i ? const Color(0xFF16130E) : const Color(0xFFEFE6D2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(t,
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: tab == i ? B.gold2 : const Color(0xFF5A4D33))),
          ),
        ),
      );

  Widget _qrTab() {
    if (!upi.contains('@')) {
      return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('🔳', style: TextStyle(fontSize: 44)),
        const SizedBox(height: 8),
        const Text('पहले बोलो ऐप में अपनी UPI ID डालें', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: Color(0xFF1D1609))),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: () => _openApp('qr'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(14)),
            child: const Text('UPI ID डालें', style: TextStyle(fontWeight: FontWeight.w700, color: B.onGold)),
          ),
        ),
      ]);
    }
    return Column(children: [
      Text(shop.isEmpty ? upi : shop, style: const TextStyle(fontSize: 13, color: Color(0xFF8A7B5C))),
      Text(amt > 0 ? '₹ $amt' : 'रकम ग्राहक भरेगा',
          style: TextStyle(fontSize: amt > 0 ? 32 : 18, fontWeight: FontWeight.w800, color: const Color(0xFF1D1609))),
      if (amt > 0)
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(color: const Color(0xFFDFF3E6), borderRadius: BorderRadius.circular(10)),
          child: const Text('✓ रकम फ़िक्स', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF2F7D4F))),
        ),
      const SizedBox(height: 6),
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFEADFC6))),
          child: QrImageView(data: _upiLink, version: QrVersions.auto, backgroundColor: Colors.white),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
        for (final v in [0, 100, 200, 500, 1000])
          GestureDetector(
            onTap: () async {
              setState(() => amt = v);
              final p = await SharedPreferences.getInstance();
              await p.setInt('qrAmt', v);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: amt == v ? const Color(0xFF16130E) : const Color(0xFFEFE6D2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(v == 0 ? 'खुली' : '₹$v',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: amt == v ? B.gold2 : const Color(0xFF5A4D33))),
            ),
          ),
      ]),
    ]);
  }

  Widget _appsTab() {
    final list = owned.map(appById).whereType<AppItem>().toList();
    return GridView.count(
      crossAxisCount: 4,
      mainAxisSpacing: 10,
      crossAxisSpacing: 8,
      childAspectRatio: 0.78,
      children: [
        for (final a in list)
          GestureDetector(
            onTap: () => _openApp(a.id),
            child: Column(children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFF16130E), borderRadius: BorderRadius.circular(16)),
                child: Text(a.icon, style: const TextStyle(fontSize: 24)),
              ),
              const SizedBox(height: 4),
              Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: Color(0xFF1D1609))),
            ]),
          ),
      ],
    );
  }

  // ───── दबाकर रखें = रानी ─────
  Widget _rani() {
    return Container(
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: B.panel,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: B.line),
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 24, offset: Offset(0, 10))],
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(children: [
        Row(children: [
          Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [B.gold2, B.gold, Color(0xFF8A6A22)])),
          ),
          const SizedBox(width: 10),
          const Text('रानी', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: B.gold2)),
          const Spacer(),
          GestureDetector(onTap: () => _size(_M.small), child: const Text('✕', style: TextStyle(fontSize: 20, color: B.dim))),
        ]),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: pulse,
          builder: (_, __) {
            final t = pulse.value;
            return Container(
              width: 110,
              height: 110,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(center: Alignment(-0.2, -0.3), colors: [B.gold2, B.gold, Color(0xFF7D5E1C)]),
                boxShadow: [
                  BoxShadow(color: B.gold.withValues(alpha: 0.18), spreadRadius: 10 + 8 * t),
                  BoxShadow(color: B.gold.withValues(alpha: 0.45), blurRadius: 40),
                ],
              ),
              child: const Text('🎙️', style: TextStyle(fontSize: 44)),
            );
          },
        ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: pulse,
          builder: (_, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (int i = 0; i < 13; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: 4,
                height: 8 + 22 * (0.5 + 0.5 * math.sin(pulse.value * math.pi * 2 + i * 0.7)).abs(),
                decoration: BoxDecoration(color: B.gold, borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Text(raniMsg.isEmpty ? 'नीचे से चुनें · बोलकर आदेश अगले वर्ज़न में' : raniMsg,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, color: B.dim)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          _chip('💬 WhatsApp खोलो', () => _launchPkg('com.whatsapp', 'WhatsApp')),
          _chip('▶️ YouTube खोलो', () => _launchPkg('com.google.android.youtube', 'YouTube')),
          _chip('🔳 ₹500 का QR', () async {
            final p = await SharedPreferences.getInstance();
            await p.setInt('qrAmt', 500);
            tab = 0;
            await _size(_M.open);
          }),
          _chip('📱 बोलो खोलो', () => _openApp()),
        ]),
      ]),
    );
  }

  Widget _chip(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
          child: Text(t, style: const TextStyle(fontSize: 13, color: B.txt)),
        ),
      );
}
