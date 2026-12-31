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

const _ink = Color(0xFF1D1609);
const _soft = Color(0xFFEFE6D2);
const _brown = Color(0xFF5A4D33);
const _muted = Color(0xFF8A7B5C);
const _dark = Color(0xFF16130E);
const _edge = Color(0xFFEADFC6);

class _Patti extends StatefulWidget {
  const _Patti();
  @override
  State<_Patti> createState() => _PattiState();
}

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  _M mode = _M.small;
  int tab = 0; // 0 = QR, 1 = ऐप
  String? appOpen; // पॉपअप के अंदर खुला ऐप
  bool keypad = false; // रकम बदलने का पैड
  String buf = '';
  String upi = '', shop = '';
  int amt = 0;
  List<String> owned = [];
  double y = 0;
  String raniMsg = '';
  late final AnimationController pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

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
      keypad = false;
      if (m == _M.small) appOpen = null;
    });
    try {
      if (m == _M.small) {
        await FlutterOverlayWindow.resizeOverlay(kSmallW, kSmallH, true);
        await FlutterOverlayWindow.moveOverlay(OverlayPosition(0, y));
      } else {
        await FlutterOverlayWindow.resizeOverlay(m == _M.open ? kOpenW : kRaniW, m == _M.open ? kOpenH : kRaniH, false);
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

  /// फ़ोन पर पूरा बोलो ऐप — सिर्फ़ "पूरा ऐप खोलें" / › से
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

  Future<void> _setAmt(int v) async {
    setState(() {
      amt = v;
      keypad = false;
    });
    final p = await SharedPreferences.getInstance();
    await p.setInt('qrAmt', v);
  }

  String get _upiLink {
    final q = <String, String>{'pa': upi, 'pn': shop.isEmpty ? 'दुकान' : shop, 'cu': 'INR'};
    if (amt > 0) q['am'] = amt.toStringAsFixed(2);
    return Uri(scheme: 'upi', host: 'pay', queryParameters: q).toString();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (mode) {
      _M.small => _strip(),
      _M.open => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: _popup()),
          SizedBox(width: kSmallW.toDouble(), height: kSmallH.toDouble(), child: _strip()),
        ]),
      _M.rani => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: _rani()),
          SizedBox(width: kSmallW.toDouble(), height: kSmallH.toDouble(), child: _strip()),
        ]),
    };
    return Material(
      color: Colors.transparent,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), alignment: Alignment.centerRight, child: c),
        ),
        child: KeyedSubtree(key: ValueKey(mode), child: body),
      ),
    );
  }

  // ───── छोटी पट्टी (नारंगी पट्टी जितनी) ─────
  Widget _strip() {
    final now = DateTime.now();
    return Listener(
      onPointerUp: (_) => Future.delayed(const Duration(milliseconds: 120), _snap),
      child: GestureDetector(
        onTap: () => _size(mode == _M.small ? _M.open : _M.small),
        onLongPress: () => _size(_M.rani),
        child: Container(
          margin: const EdgeInsets.only(left: 4, top: 3, bottom: 3),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1D3B2C), Color(0xFF11241A)]),
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
            border: Border.all(color: const Color(0xFF2C5A42), width: 1.3),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(-2, 4))],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            const Text('आज', style: TextStyle(fontSize: 8.5, color: Color(0xFFB9D8C6), height: 1.1)),
            Text('${now.day}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white, height: 1.05)),
            const Text('🔳 QR', style: TextStyle(fontSize: 9, color: B.gold2, height: 1.2)),
            const SizedBox(height: 3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 2),
              decoration: const BoxDecoration(gradient: B.goldGrad),
              child: const Text('बोलो', textAlign: TextAlign.center, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: B.onGold)),
            ),
          ]),
        ),
      ),
    );
  }

  // ───── टैप = पॉपअप (पट्टी के बगल में) ─────
  Widget _popup() {
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      decoration: BoxDecoration(
        color: B.cream,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 22, offset: Offset(0, 8))],
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(children: [
        Row(children: [
          const BoloLogo(size: 30),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(11)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _seg('🔳 QR', 0),
              _seg('🧩 ऐप', 1),
            ]),
          ),
          const Spacer(),
          if (!keypad) _roundBtn('🎙️', () => _size(_M.rani)),
          const SizedBox(width: 6),
          _roundBtn('✕', () => keypad ? setState(() => keypad = false) : _size(_M.small)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: KeyedSubtree(
              key: ValueKey('$tab$keypad$appOpen'),
              child: keypad ? _pad() : (tab == 0 ? _qrTab() : (appOpen == null ? _appsTab() : _miniApp(appOpen!))),
            ),
          ),
        ),
        if (!keypad) ...[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => _openApp(tab == 1 ? appOpen : null),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(14)),
              child: Text(tab == 1 && appOpen != null ? 'पूरा ऐप खोलें ›' : 'बोलो ऐप खोलें ›',
                  textAlign: TextAlign.center, style: const TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 14)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _seg(String t, int i) => GestureDetector(
        onTap: () => setState(() {
          tab = i;
          keypad = false;
          appOpen = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(color: tab == i ? _dark : Colors.transparent, borderRadius: BorderRadius.circular(9)),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tab == i ? B.gold2 : _brown)),
        ),
      );

  Widget _roundBtn(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: _soft, shape: BoxShape.circle),
          child: Text(t, style: const TextStyle(fontSize: 13, color: _brown)),
        ),
      );

  void _startPad() => setState(() {
        keypad = true;
        buf = amt > 0 ? '$amt' : '';
      });

  Widget _qrTab() {
    if (!upi.contains('@')) {
      return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('🔳', style: TextStyle(fontSize: 42)),
        const SizedBox(height: 8),
        const Text('पहले अपनी UPI ID डालें', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _ink)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => _openApp('qr'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
            child: const Text('UPI ID डालें ›', style: TextStyle(fontWeight: FontWeight.w700, color: B.onGold)),
          ),
        ),
      ]);
    }
    return Column(children: [
      Text(shop.isEmpty ? upi : '$shop · $upi',
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _muted)),
      const SizedBox(height: 2),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        GestureDetector(
          onTap: _startPad,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.gold, width: 2))),
            child: Text(amt > 0 ? '₹ $amt' : '₹ —', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _ink, height: 1.15)),
          ),
        ),
        const SizedBox(width: 8),
        _miniBtn('✏️', _soft, _brown, _startPad),
        const SizedBox(width: 6),
        _miniBtn('›', _dark, B.gold2, () => _openApp('qr')),
      ]),
      if (amt > 0)
        Container(
          margin: const EdgeInsets.only(top: 3),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
          decoration: BoxDecoration(color: const Color(0xFFDFF3E6), borderRadius: BorderRadius.circular(9)),
          child: const Text('✓ रकम फ़िक्स', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF2F7D4F))),
        ),
      const SizedBox(height: 6),
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
          child: QrImageView(data: _upiLink, version: QrVersions.auto, backgroundColor: Colors.white),
        ),
      ),
      const SizedBox(height: 7),
      FittedBox(
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final v in [0, 100, 200, 500, 1000])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onTap: () => _setAmt(v),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: amt == v ? _dark : _soft, borderRadius: BorderRadius.circular(10)),
                  child: Text(v == 0 ? 'खुली' : '₹$v',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: amt == v ? B.gold2 : _brown)),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _miniBtn(String t, Color bg, Color fg, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
          child: Text(t, style: TextStyle(fontSize: 13, color: fg, fontWeight: FontWeight.w700)),
        ),
      );

  // ───── रकम का पैड (कीबोर्ड नहीं खुलता) ─────
  Widget _pad() {
    Widget key(String k) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: GestureDetector(
              onTap: () => setState(() {
                if (k == '⌫') {
                  if (buf.isNotEmpty) buf = buf.substring(0, buf.length - 1);
                } else if (buf.length < 6) {
                  buf = (buf == '0' ? '' : buf) + k;
                }
              }),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
                child: Text(k, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: _ink)),
              ),
            ),
          ),
        );
    return Column(children: [
      const Text('रकम डालें', style: TextStyle(fontSize: 12, color: _muted)),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.gold, width: 2))),
        child: Text('₹ ${buf.isEmpty ? '0' : buf}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: _ink)),
      ),
      const Spacer(),
      Row(children: [key('1'), key('2'), key('3')]),
      Row(children: [key('4'), key('5'), key('6')]),
      Row(children: [key('7'), key('8'), key('9')]),
      Row(children: [
        key('⌫'),
        key('0'),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: GestureDetector(
              onTap: () => _setAmt(int.tryParse(buf) ?? 0),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
                child: const FittedBox(child: Text('✓ QR बनाओ', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: B.onGold))),
              ),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 4),
      const Text('खाली छोड़ें तो ग्राहक रकम ख़ुद भरेगा', style: TextStyle(fontSize: 10.5, color: _muted)),
    ]);
  }

  // ───── ऐप (पॉपअप के अंदर ही खुलते हैं) ─────
  Widget _appsTab() {
    final list = owned.map(appById).whereType<AppItem>().toList();
    return GridView.count(
      crossAxisCount: 4,
      mainAxisSpacing: 8,
      crossAxisSpacing: 4,
      childAspectRatio: 0.74,
      children: [
        for (final a in list)
          GestureDetector(
            onTap: () => setState(() {
              if (a.id == 'qr') {
                tab = 0;
              } else {
                appOpen = a.id;
              }
            }),
            child: Column(children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(14)),
                child: Text(a.icon, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(height: 3),
              Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9.5, color: _ink)),
            ]),
          ),
      ],
    );
  }

  Widget _miniApp(String id) {
    final a = appById(id);
    if (a == null) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _roundBtn('‹', () => setState(() => appOpen = null)),
        const SizedBox(width: 8),
        Expanded(
          child: Text('${a.icon} ${a.name}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
        ),
      ]),
      const Spacer(),
      Center(child: Text(a.icon, style: const TextStyle(fontSize: 56))),
      const SizedBox(height: 8),
      Center(child: Text(a.desc, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, color: _brown))),
      const SizedBox(height: 12),
      Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12)),
          child: const Text('ये ऐप बन रहा है — एक-एक करके चालू होंगे', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _brown)),
        ),
      ),
      const Spacer(),
    ]);
  }

  // ───── दबाकर रखें = रानी ─────
  Widget _rani() {
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      decoration: BoxDecoration(
        color: B.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: B.line),
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 22, offset: Offset(0, 8))],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(children: [
        Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [B.gold2, B.gold, Color(0xFF8A6A22)])),
          ),
          const SizedBox(width: 8),
          const Text('रानी', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: B.gold2)),
          const Spacer(),
          GestureDetector(onTap: () => _size(_M.small), child: const Text('✕', style: TextStyle(fontSize: 19, color: B.dim))),
        ]),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: pulse,
          builder: (_, __) => Container(
            width: 96,
            height: 96,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(center: Alignment(-0.2, -0.3), colors: [B.gold2, B.gold, Color(0xFF7D5E1C)]),
              boxShadow: [
                BoxShadow(color: B.gold.withValues(alpha: 0.18), spreadRadius: 8 + 8 * pulse.value),
                BoxShadow(color: B.gold.withValues(alpha: 0.45), blurRadius: 36),
              ],
            ),
            child: const Text('🎙️', style: TextStyle(fontSize: 40)),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedBuilder(
          animation: pulse,
          builder: (_, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (int i = 0; i < 12; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: 4,
                height: 8 + 20 * (0.5 + 0.5 * math.sin(pulse.value * math.pi * 2 + i * 0.7)).abs(),
                decoration: BoxDecoration(color: B.gold, borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(raniMsg.isEmpty ? 'नीचे से चुनें · बोलकर आदेश अगले वर्ज़न में' : raniMsg,
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: B.dim)),
        const Spacer(),
        Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
          child: Text(t, style: const TextStyle(fontSize: 12, color: B.txt)),
        ),
      );
}
