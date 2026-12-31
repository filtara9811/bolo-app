import 'dart:async';
import 'dart:math' as math;
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'patti_ctl.dart';
import 'theme.dart';
import 'wallet.dart';
import 'native.dart';
import 'data.dart';
import 'khata_data.dart';
import 'dart:convert';
import 'dart:typed_data';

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

enum _V { qr, pad, upis, menu, history, pay, pick, apps }

const _ink = Color(0xFF1D1609);
const _soft = Color(0xFFEFE6D2);
const _brown = Color(0xFF5A4D33);
const _muted = Color(0xFF8A7B5C);
const _dark = Color(0xFF16130E);
const _edge = Color(0xFFEADFC6);
const _green = Color(0xFF2F7D4F);
const _red = Color(0xFFC0392B);

class _Patti extends StatefulWidget {
  const _Patti();
  @override
  State<_Patti> createState() => _PattiState();
}

class _PattiState extends State<_Patti> with TickerProviderStateMixin {
  _M mode = _M.small;
  _V view = _V.qr;
  Wallet w = Wallet();
  Khata kh = Khata();
  String ovApp = 'qr'; // पॉपअप में कौन सा ऐप: qr | udhar
  String buf = '';
  int page = 0;
  int? rowMenu; // किस UPI ID का ⋮ खुला है
  DateTime? day; // History: चुनी तारीख़ (null = सभी)
  double y = 0;
  String raniMsg = '';
  Timer? _tick;
  final pager = PageController();
  late final AnimationController pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    pulse.dispose();
    pager.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final nw = await Wallet.load();
    final p = await SharedPreferences.getInstance();
    final app = p.getString('ovApp') ?? 'qr';
    final nk = app == 'udhar' ? await Khata.load() : kh;
    if (!mounted) return;
    setState(() {
      w = nw;
      kh = nk;
      ovApp = app;
      y = p.getDouble('ovY') ?? 0;
    });
  }

  Future<void> _size(_M m) async {
    await _load();
    if (!mounted) return;
    setState(() {
      mode = m;
      raniMsg = '';
      view = _V.qr;
      rowMenu = null;
      page = 0;
    });
    _tick?.cancel();
    // पॉपअप खुला हो तो नए भुगतान दिखते रहें
    if (m == _M.open) _tick = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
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

  /// सिर्फ़ भुगतान की लिस्ट ताज़ा (चुनी UPI / रकम वैसी ही रहे)
  Future<void> _refresh() async {
    final nw = await Wallet.load();
    final nk = ovApp == 'udhar' ? await Khata.load() : kh;
    if (!mounted) return;
    setState(() {
      w.log = nw.log;
      w.listenOn = nw.listenOn;
      kh = nk;
    });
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

  /// फ़ोन पर पूरा बोलो ऐप (target = कौन सी स्क्रीन खुले)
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
    final ok = await Native.openApp(pkg);
    if (ok) {
      await _size(_M.small);
    } else if (mounted) {
      setState(() => raniMsg = '$name इस फ़ोन में नहीं मिला');
    }
  }

  Future<void> _setAmt(int v) async {
    setState(() {
      w.amt = v;
      view = _V.qr;
    });
    await w.save();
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

  // ───── छोटी पट्टी ─────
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
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(ovApp == 'udhar' ? Icons.menu_book_outlined : Icons.qr_code_2_rounded, size: 11, color: B.gold2),
              const SizedBox(width: 2),
              Text(ovApp == 'udhar' ? 'खाता' : 'QR', style: const TextStyle(fontSize: 9, color: B.gold2, height: 1.2)),
            ]),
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

  // ───── पॉपअप ─────
  Widget _popup() {
    final Widget content = switch (view) {
      _V.pad => _pad(),
      _V.history => _history(),
      _ => ovApp == 'udhar' ? _khataMini() : _pages(),
    };
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: B.cream,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 22, offset: Offset(0, 8))],
      ),
      child: Stack(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(children: [
            if (view != _V.history) _header(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: KeyedSubtree(key: ValueKey(view == _V.upis || view == _V.menu || view == _V.pay || view == _V.pick || view == _V.apps ? _V.qr : view), child: content),
              ),
            ),
          ]),
        ),
        if (view == _V.menu) _menu(),
        if (view == _V.upis) _upiSheet(),
        if (view == _V.pay) _paySheet(),
        if (view == _V.pick) _pickSheet(),
        if (view == _V.apps) _appsSheet(),
      ]),
    );
  }

  Widget _header() => Row(children: [
        GestureDetector(
          onTap: () => setState(() => view = view == _V.apps ? _V.qr : _V.apps),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: view == _V.apps ? const [BoxShadow(color: B.gold, spreadRadius: 2)] : null,
            ),
            child: const BoloLogo(size: 30),
          ),
        ),
        if (ovApp == 'udhar') ...[
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => setState(() => view = _V.apps),
            child: const Row(children: [
              Icon(Icons.menu_book_outlined, size: 15, color: _ink),
              SizedBox(width: 3),
              Text('उधार खाता', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _ink)),
              Icon(Icons.expand_more_rounded, size: 15, color: _ink),
            ]),
          ),
        ],
        const Spacer(),
        _roundIcon(Icons.more_vert_rounded, () => setState(() => view = view == _V.menu ? _V.qr : _V.menu),
            on: view == _V.menu),
        const SizedBox(width: 6),
        _roundIcon(Icons.close_rounded, () => view == _V.qr ? _size(_M.small) : setState(() => view = _V.qr)),
      ]);

  Widget _roundIcon(IconData i, VoidCallback onTap, {bool on = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? _dark : _soft, shape: BoxShape.circle),
          child: Icon(i, size: 17, color: on ? B.gold2 : _brown),
        ),
      );

  // खिसकाकर अलग-अलग QR: पहला UPI, फिर Wi-Fi / लिंक / फ़ोन
  Widget _pages() {
    final c = w.cur;
    if (c == null) return _setup();
    final n = 1 + w.extras.length;
    if (page >= n) page = 0;
    return Column(children: [
      Expanded(
        child: PageView.builder(
          controller: pager,
          itemCount: n,
          onPageChanged: (i) => setState(() => page = i),
          itemBuilder: (_, i) => i == 0 ? _upiPage(c) : _extraPage(w.extras[i - 1]),
        ),
      ),
      _earn(),
      if (n > 1) ...[
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (int i = 0; i < n; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 2.5),
              width: i == page ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(color: i == page ? B.gold : const Color(0xFFD8CCB2), borderRadius: BorderRadius.circular(3)),
            ),
        ]),
      ],
    ]);
  }

  Widget _setup() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.qr_code_2_rounded, size: 54, color: _brown),
        const SizedBox(height: 8),
        const Text('पहले अपनी UPI ID डालें', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: _ink)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => _openApp('qr:addUpi'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
            child: const Text('UPI ID डालें ›', style: TextStyle(fontWeight: FontWeight.w700, color: B.onGold)),
          ),
        ),
      ]);

  Widget _upiPage(UpiAcc c) {
    final m = c.mark;
    return Column(children: [
      Text(c.name.isEmpty ? 'मेरी दुकान' : c.name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
      GestureDetector(
        onTap: () => setState(() {
          view = _V.pad;
          buf = w.amt > 0 ? '${w.amt}' : '';
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.gold, width: 2))),
          child: Text(w.amt > 0 ? '₹ ${w.amt}' : '₹ —',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: _ink, height: 1.15)),
        ),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
          child: Column(children: [
            Expanded(child: Center(child: BadgeQr(data: w.upiLink(), badge: m.short, color: m.color, img: c.hasImg ? c.img : ''))),
            const SizedBox(height: 2),
            Text(c.upi, style: const TextStyle(fontSize: 10, color: _muted, letterSpacing: 0.2)),
            const SizedBox(height: 5),
            GestureDetector(
              onTap: () => setState(() {
                view = _V.upis;
                rowMenu = null;
              }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(color: B.cream, borderRadius: BorderRadius.circular(11), border: Border.all(color: _edge)),
                child: Row(children: [
                  UpiBadge(c, size: 22),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _ink, height: 1.1)),
                      Text('${w.upis.length} UPI ID सेव हैं', style: const TextStyle(fontSize: 9.5, color: _muted, height: 1.2)),
                    ]),
                  ),
                  const Text('बदलें', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF8A6A22))),
                  const Icon(Icons.expand_more_rounded, size: 16, color: Color(0xFF8A6A22)),
                ]),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 7),
      FittedBox(
        child: Row(children: [
          for (final v in [0, 100, 200, 500, 1000])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onTap: () => _setAmt(v),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(color: w.amt == v ? _dark : _soft, borderRadius: BorderRadius.circular(10)),
                  child: Text(v == 0 ? 'खुली' : '₹$v',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: w.amt == v ? B.gold2 : _brown)),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _extraPage(ExtraQr e) => Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(e.iconData, size: 17, color: _ink),
          const SizedBox(width: 5),
          Flexible(
            child: Text(e.title.isEmpty ? e.kindName : e.title,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
          ),
        ]),
        Text(e.hint, style: const TextStyle(fontSize: 10.5, color: _muted)),
        const SizedBox(height: 6),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
            child: Column(children: [
              Expanded(child: Center(child: BadgeQr(data: e.data, icon: e.iconData, badge: '', color: _dark))),
              const SizedBox(height: 3),
              Text(e.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: _muted)),
            ]),
          ),
        ),
        const SizedBox(height: 4),
      ]);

  // ───── लोगो दबाया: पॉपअप में कौन सा ऐप दिखे ─────
  static const _switchApps = ['qr', 'udhar', 'bill', 'remind', 'read', 'naap'];

  Future<void> _pickOvApp(String id) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('ovApp', id);
    final nk = id == 'udhar' ? await Khata.load() : kh;
    if (!mounted) return;
    setState(() {
      ovApp = id;
      kh = nk;
      view = _V.qr;
    });
  }

  Widget _appsSheet() => Positioned(
        left: 0,
        right: 0,
        top: 46,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            color: B.cream,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, 8))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('पॉपअप में कौन सा ऐप दिखे?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 7,
              crossAxisSpacing: 7,
              childAspectRatio: 0.95,
              children: [
                for (final id in _switchApps)
                  Builder(builder: (_) {
                    final a = appById(id);
                    final ready = kReady.contains(id);
                    final on = ovApp == id;
                    return GestureDetector(
                      onTap: ready ? () => _pickOvApp(id) : null,
                      child: Opacity(
                        opacity: ready ? 1 : 0.45,
                        child: Container(
                          decoration: BoxDecoration(
                            color: on ? const Color(0xFFFFF8E6) : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: on ? B.goldDeep : _edge, width: on ? 1.6 : 1),
                          ),
                          child: Stack(children: [
                            Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(10)),
                                  child: Icon(iconOf(id), size: 18, color: B.gold2),
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: Text(a?.name ?? id, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _ink)),
                                  ),
                                ),
                                if (!ready) const Text('जल्द', style: TextStyle(fontSize: 9, color: _muted)),
                              ]),
                            ),
                            if (on) const Positioned(top: 4, right: 6, child: Icon(Icons.check_rounded, size: 14, color: _green)),
                          ]),
                        ),
                      ),
                    );
                  }),
              ],
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => _openApp(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(12)),
                child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.open_in_new_rounded, size: 15, color: B.gold2),
                  SizedBox(width: 6),
                  Text('पूरी स्क्रीन पर बोलो खोलें', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: B.gold2)),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            const Center(child: Text('जो चुनेंगे, अगली बार पट्टी दबाने पर वही खुलेगा', style: TextStyle(fontSize: 9.5, color: _muted))),
          ]),
        ),
      );

  // ───── पॉपअप में खाता ─────
  Widget _khataMini() {
    final top = [...kh.list.where((c) => c.bal != 0)]..sort((a, b) => b.bal.abs().compareTo(a.bal.abs()));
    return Column(children: [
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xFFF6EFDF), borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('लेने हैं', style: TextStyle(fontSize: 9.5, color: _muted)),
              Text(rs(kh.lene), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _red)),
            ]),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('देने हैं', style: TextStyle(fontSize: 9.5, color: _muted)),
              Text(rs(kh.dene), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _green)),
            ]),
          ),
        ]),
      ),
      if (kh.pending.isNotEmpty)
        GestureDetector(
          onTap: () => _openApp('udhar'),
          child: Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xFFE8F5EC), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.call_received_rounded, size: 14, color: _green),
              const SizedBox(width: 5),
              Expanded(
                child: Text('${kh.pending.length} भुगतान आए — किसके खाते में?',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: _green, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      const SizedBox(height: 6),
      Align(alignment: Alignment.centerLeft, child: Text(top.isEmpty ? '' : 'ज़्यादा बाकी', style: const TextStyle(fontSize: 10, color: _muted))),
      Expanded(
        child: top.isEmpty
            ? const Center(
                child: Text('अभी कोई बाकी नहीं।\n"बोलकर लिखें" दबाकर कहें "रमेश 500 उधार"', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _muted, height: 1.5)),
              )
            : ListView(padding: EdgeInsets.zero, children: [
                for (final c in top.take(6))
                  GestureDetector(
                    onTap: () => _openApp('udhar'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEE3CB)))),
                      child: Row(children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: _soft, shape: BoxShape.circle),
                          child: Text(c.name.characters.first, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _brown)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: _ink))),
                        Text(rs(c.bal.abs()), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c.bal > 0 ? _red : _green)),
                      ]),
                    ),
                  ),
              ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: GestureDetector(
            onTap: () => _openApp('udhar:voice'),
            child: Container(
              height: 36,
              decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(11)),
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.mic_none_rounded, size: 16, color: B.gold2),
                SizedBox(width: 5),
                Text('बोलकर लिखें', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: B.gold2)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: GestureDetector(
            onTap: () => _openApp('udhar'),
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: _dark, width: 1.3)),
              child: const Text('पूरा खाता ›', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _dark)),
            ),
          ),
        ),
      ]),
    ]);
  }

  // ───── नीचे सादी कमाई पट्टी + Receive / Pay ─────
  Widget _earn() {
    final today = w.range(0);
    final sum = today.fold<double>(0, (a, b) => a + b.amt);
    return Column(children: [
      GestureDetector(
        onTap: () => setState(() {
          view = _V.history;
          day = null;
        }),
        child: Container(
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.fromLTRB(9, 6, 6, 6),
          decoration: BoxDecoration(color: const Color(0xFFF6EFDF), borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
          child: Row(children: [
            const Icon(Icons.account_balance_wallet_outlined, size: 17, color: Color(0xFF8A6A22)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(rs(sum), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink, height: 1.1)),
                Text(w.listenOn ? 'आज · ${today.length} भुगतान' : 'पैसा मिलने की आवाज़ चालू करें',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: _muted)),
              ]),
            ),
            const Text('History', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF8A6A22))),
            const Icon(Icons.chevron_right_rounded, size: 15, color: Color(0xFF8A6A22)),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: GestureDetector(
            onTap: () {
              setState(() {
                view = _V.qr;
                page = 0;
              });
              if (pager.hasClients) pager.animateToPage(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
            },
            child: Container(
              height: 36,
              decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(11)),
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.south_rounded, size: 16, color: B.gold2),
                SizedBox(width: 5),
                Text('Receive', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: B.gold2)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: GestureDetector(
            onTap: _openPay,
            child: Container(
              height: 36,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11), border: Border.all(color: _dark, width: 1.3)),
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.north_rounded, size: 16, color: _dark),
                SizedBox(width: 5),
                Text('Pay', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _dark)),
              ]),
            ),
          ),
        ),
      ]),
    ]);
  }

  // ───── Pay: फ़ोन में जो UPI ऐप हैं + "+" से अपना ऐप ─────
  static const _payApps = [
    ('com.phonepe.app', 'PhonePe'),
    ('com.google.android.apps.nbu.paisa.user', 'Google Pay'),
    ('net.one97.paytm', 'Paytm'),
    ('in.org.npci.upiapp', 'BHIM'),
    ('in.amazon.mShop.android.shopping', 'Amazon Pay'),
    ('com.dreamplug.androidapp', 'CRED'),
    ('money.super.payments', 'super.money'),
    ('com.mobikwik_new', 'MobiKwik'),
    ('com.naviapp', 'Navi'),
  ];
  List<(String, String)>? _payList; // (पैकेज, नाम)
  List<(String, String)>? _allApps;

  Future<List<(String, String)>> _custom() async {
    final p = await SharedPreferences.getInstance();
    try {
      return [for (final m in (jsonDecode(p.getString('payCustom') ?? '[]') as List)) ('${m['p']}', '${m['n']}')];
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveCustom(List<(String, String)> l) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('payCustom', jsonEncode([for (final e in l) {'p': e.$1, 'n': e.$2}]));
  }

  Future<void> _openPay() async {
    setState(() => view = _V.pay);
    final have = await Native.installed([for (final a in _payApps) a.$1]);
    final custom = await _custom();
    final l = <(String, String)>[
      for (final a in _payApps)
        if (have.contains(a.$1)) a,
      for (final c in custom)
        if (!have.contains(c.$1)) c,
    ];
    if (mounted) setState(() => _payList = l);
  }

  Future<void> _openPick() async {
    setState(() => view = _V.pick);
    _allApps ??= await Native.apps();
    if (mounted) setState(() {});
  }

  Widget _appIcon(String pkg, double s) => FutureBuilder<Uint8List?>(
        future: Native.icon(pkg),
        builder: (_, snap) => ClipRRect(
          borderRadius: BorderRadius.circular(s * 0.26),
          child: snap.data != null
              ? Image.memory(snap.data!, width: s, height: s, gaplessPlayback: true)
              : Container(width: s, height: s, color: _soft),
        ),
      );

  Widget _sheetBox({required List<Widget> children}) => Positioned.fill(
        child: GestureDetector(
          onTap: () => setState(() => view = _V.qr),
          child: Container(
            color: const Color(0x73140E04),
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () {},
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                decoration: const BoxDecoration(color: B.cream, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD8CCB2), borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 10),
                  ...children,
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _paySheet() {
    final list = _payList;
    Widget tile(Widget icon, String name, VoidCallback onTap, {VoidCallback? onLong}) => GestureDetector(
          onTap: onTap,
          onLongPress: onLong,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              icon,
              const SizedBox(height: 5),
              FittedBox(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(name, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _ink)),
                ),
              ),
            ]),
          ),
        );
    return _sheetBox(children: [
      const Text('किससे पैसे भेजें?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
      const Text('ऐप चुनें — वही खुलेगा, फिर किसी को भी भेजें', style: TextStyle(fontSize: 10, color: _muted)),
      const SizedBox(height: 10),
      if (list == null)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
      else
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 250),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            mainAxisSpacing: 7,
            crossAxisSpacing: 7,
            childAspectRatio: 1.05,
            children: [
              for (final a in list)
                tile(_appIcon(a.$1, 32), a.$2, () => _launchPkg(a.$1, a.$2), onLong: () async {
                  // अपना जोड़ा ऐप — दबाकर रखें तो हटे
                  final c = await _custom();
                  if (c.any((e) => e.$1 == a.$1)) {
                    c.removeWhere((e) => e.$1 == a.$1);
                    await _saveCustom(c);
                    _openPay();
                  }
                }),
              tile(
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(border: Border.all(color: B.gold, width: 1.4), borderRadius: BorderRadius.circular(9)),
                  child: const Icon(Icons.add_rounded, color: Color(0xFF8A6A22), size: 20),
                ),
                'ऐप जोड़ें',
                _openPick,
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      const Center(child: Text('बोलो पैसे नहीं छूता — भुगतान आपके UPI ऐप में ही होगा', style: TextStyle(fontSize: 9.5, color: _muted))),
    ]);
  }

  // "+" — फ़ोन के ऐप में से चुनकर Pay में जोड़ें
  Widget _pickSheet() {
    final all = _allApps;
    return _sheetBox(children: [
      Row(children: [
        GestureDetector(onTap: () => setState(() => view = _V.pay), child: const Icon(Icons.arrow_back_rounded, size: 19, color: _brown)),
        const SizedBox(width: 8),
        const Text('कौन सा ऐप जोड़ें?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
      ]),
      const SizedBox(height: 8),
      if (all == null)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
      else
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 290),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: all.length,
            itemBuilder: (_, i) {
              final a = all[i];
              return InkWell(
                onTap: () async {
                  final c = await _custom();
                  if (!c.any((e) => e.$1 == a.$1)) c.add(a);
                  await _saveCustom(c);
                  await _openPay();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    _appIcon(a.$1, 28),
                    const SizedBox(width: 10),
                    Expanded(child: Text(a.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: _ink))),
                    const Icon(Icons.add_circle_outline_rounded, size: 18, color: Color(0xFF8A6A22)),
                  ]),
                ),
              );
            },
          ),
        ),
    ]);
  }

  // ───── History: सारे भुगतान, तारीख़ के हिसाब से ─────
  Widget _history() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [for (int i = 0; i < 30; i++) today.subtract(Duration(days: i))];
    bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    final list = day == null ? w.log : w.log.where((x) => same(x.t, day!)).toList();
    final sum = list.fold<double>(0, (a, b) => a + b.amt);

    final rows = <Widget>[];
    DateTime? last;
    for (final x in list) {
      if (last == null || !same(last, x.t)) {
        final dayTotal = list.where((y) => same(y.t, x.t)).fold<double>(0, (a, b) => a + b.amt);
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Row(children: [
            Text(dayName(x.t), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _brown)),
            const Spacer(),
            Text(rs(dayTotal), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _brown)),
          ]),
        ));
        last = x.t;
      }
      rows.add(_txRow(x));
    }

    return Column(children: [
      Row(children: [
        _roundIcon(Icons.arrow_back_rounded, () => setState(() => view = _V.qr)),
        const SizedBox(width: 8),
        const Text('History', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _ink)),
        const Spacer(),
        _roundIcon(Icons.close_rounded, () => _size(_M.small)),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        height: 30,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _dayChip('All', day == null, () => setState(() => day = null), icon: Icons.calendar_month_outlined),
          for (final d in days) _dayChip(dayName(d), day != null && same(day!, d), () => setState(() => day = d)),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(rs(sum), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: B.gold2, height: 1.1)),
            Text('${list.length} भुगतान · ${day == null ? 'सभी' : dayName(day!)}',
                style: const TextStyle(fontSize: 10, color: Color(0xFFC9B88F))),
          ]),
          const Spacer(),
          GestureDetector(
            onTap: () async {
              await w.setSpeak(!w.speak);
              setState(() {});
            },
            child: Row(children: [
              Icon(w.speak ? Icons.volume_up_rounded : Icons.volume_off_rounded, size: 16, color: B.gold2),
              const SizedBox(width: 4),
              Text(w.speak ? 'आवाज़ चालू' : 'आवाज़ बंद', style: const TextStyle(fontSize: 10.5, color: B.gold2)),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: !w.listenOn && w.log.isEmpty
            ? _listenSetup()
            : rows.isEmpty
                ? const Center(child: Text('इस दिन कोई भुगतान नहीं', style: TextStyle(fontSize: 12.5, color: _muted)))
                : ListView(padding: EdgeInsets.zero, children: rows),
      ),
    ]);
  }

  Widget _dayChip(String t, bool on, VoidCallback onTap, {IconData? icon}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(right: 5),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? _dark : _soft, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 13, color: on ? B.gold2 : _brown), const SizedBox(width: 4)],
            Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: on ? B.gold2 : _brown)),
          ]),
        ),
      );

  Widget _txRow(PayTx x) => Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEE3CB)))),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: _soft, shape: BoxShape.circle),
            child: x.from.isEmpty
                ? const Icon(Icons.person_outline_rounded, size: 16, color: _brown)
                : Text(x.from.characters.first.toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: _brown, fontSize: 13)),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x.from.isEmpty ? 'नाम नहीं आया' : x.from,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _ink)),
              Text('${x.app} · ${hhmm(x.t)}', style: const TextStyle(fontSize: 10, color: _muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('+${rs(x.amt)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _green)),
            const Row(children: [
              Icon(Icons.check_rounded, size: 11, color: _muted),
              Text(' मिला', style: TextStyle(fontSize: 9.5, color: _muted)),
            ]),
          ]),
        ]),
      );

  Widget _listenSetup() => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.notifications_active_outlined, size: 40, color: _brown),
        const SizedBox(height: 8),
        const Text('पैसा आते ही बोलकर बताएगा और यहाँ लिस्ट बनेगी',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: _ink)),
        const SizedBox(height: 4),
        const Text('इसके लिए एक बार अनुमति देनी है', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: _muted)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => _openApp('pay:setup'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(12)),
            child: const Text('चालू करें ›', style: TextStyle(fontWeight: FontWeight.w700, color: B.onGold)),
          ),
        ),
      ]);

  // ───── ⋮ मेनू ─────
  Widget _menu() {
    Widget item(IconData i, String t, VoidCallback onTap, {Color c = _ink}) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(children: [
              Icon(i, size: 18, color: c == _ink ? _brown : c),
              const SizedBox(width: 10),
              Expanded(child: Text(t, style: TextStyle(fontSize: 12.5, color: c))),
            ]),
          ),
        );
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => view = _V.qr),
        child: Container(
          color: Colors.black.withValues(alpha: 0.08),
          alignment: Alignment.topRight,
          padding: const EdgeInsets.fromLTRB(40, 46, 12, 0),
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: 210,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, 8))],
              ),
              child: Material(
                color: Colors.transparent,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  item(Icons.share_outlined, 'WhatsApp पर भेजें / सेव करें', () => _openApp('qr:share')),
                  item(Icons.add_card_outlined, 'नई UPI ID जोड़ें', () => _openApp('qr:addUpi')),
                  item(Icons.wifi_rounded, 'Wi-Fi / लिंक / फ़ोन QR', () => _openApp('qr:extra')),
                  item(Icons.receipt_long_outlined, 'History', () => setState(() {
                        view = _V.history;
                        day = null;
                      })),
                  item(w.speak ? Icons.volume_up_outlined : Icons.volume_off_outlined, w.speak ? 'आवाज़ बंद करें' : 'आवाज़ चालू करें',
                      () async {
                    await w.setSpeak(!w.speak);
                    setState(() => view = _V.qr);
                  }),
                  item(Icons.open_in_new_rounded, 'पूरा बोलो ऐप', () => _openApp()),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ───── कई UPI ID में से चुनें ─────
  Widget _upiSheet() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => view = _V.qr),
        child: Container(
          color: const Color(0x73140E04),
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onTap: () => setState(() => rowMenu = null),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: const BoxDecoration(
                color: B.cream,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 24, offset: Offset(0, -6))],
              ),
              child: Material(
                color: Colors.transparent,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Center(
                    child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD8CCB2), borderRadius: BorderRadius.circular(2))),
                  ),
                  const SizedBox(height: 10),
                  const Text('किस UPI ID पर पैसा लें?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: _scanBtn(Icons.photo_camera_outlined, 'कैमरे से QR', () => _openApp('qr:scan'))),
                    const SizedBox(width: 8),
                    Expanded(child: _scanBtn(Icons.image_outlined, 'गैलरी से QR', () => _openApp('qr:gallery'))),
                  ]),
                  const SizedBox(height: 2),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: SingleChildScrollView(
                      child: Column(children: [for (int i = 0; i < w.upis.length; i++) _upiRow(i)]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => _openApp('qr:addUpi'),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: B.gold, width: 1.3)),
                      child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.add_rounded, size: 17, color: Color(0xFF8A6A22)),
                        SizedBox(width: 4),
                        Text('नई UPI ID जोड़ें', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF8A6A22))),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _scanBtn(IconData i, String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
          child: Column(children: [
            Icon(i, size: 20, color: const Color(0xFF8A6A22)),
            const SizedBox(height: 3),
            Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _ink)),
          ]),
        ),
      );

  Widget _upiRow(int i) {
    final u = w.upis[i];
    final m = u.mark;
    final open = rowMenu == i;
    return Column(children: [
      InkWell(
        onTap: () async {
          setState(() {
            w.sel = i;
            view = _V.qr;
            page = 0;
          });
          await w.save();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEE3CB)))),
          child: Row(children: [
            UpiBadge(u, size: 30),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i == 0 ? '${m.name} · मुख्य' : m.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
                Text(u.upi, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: _muted)),
              ]),
            ),
            Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: (u.ok ? _green : B.goldDeep).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(7)),
              child: Text(u.ok ? '✓ नाम सही' : 'जाँचें', style: TextStyle(fontSize: 9.5, color: u.ok ? _green : const Color(0xFF8A6A22))),
            ),
            if (i == w.sel) const Icon(Icons.check_circle_rounded, size: 18, color: _green),
            GestureDetector(
              onTap: () => setState(() => rowMenu = open ? null : i),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 2, 4),
                child: Icon(Icons.more_vert_rounded, size: 19, color: open ? _ink : _muted),
              ),
            ),
          ]),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        child: !open
            ? const SizedBox(width: double.infinity)
            : Container(
                margin: const EdgeInsets.only(top: 4, bottom: 4),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4))],
                ),
                child: Row(children: [
                  _rowAct(Icons.edit_outlined, 'Edit', _ink, () => _openApp('qr:edit:$i')),
                  _rowAct(Icons.star_outline_rounded, 'Main', _ink, () async {
                    final x = w.upis.removeAt(i);
                    w.upis.insert(0, x);
                    w.sel = 0;
                    rowMenu = null;
                    await w.save();
                    setState(() {});
                  }),
                  _rowAct(Icons.delete_outline_rounded, 'Delete', _red, () async {
                    w.upis.removeAt(i);
                    if (w.sel >= w.upis.length) w.sel = 0;
                    rowMenu = null;
                    await w.save();
                    setState(() {
                      if (w.upis.isEmpty) view = _V.qr;
                    });
                  }),
                ]),
              ),
      ),
    ]);
  }

  Widget _rowAct(IconData i, String t, Color c, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(children: [
              Icon(i, size: 18, color: c == _ink ? _brown : c),
              const SizedBox(height: 2),
              Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c)),
            ]),
          ),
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
                child: k == '⌫'
                    ? const Icon(Icons.backspace_outlined, size: 19, color: _ink)
                    : Text(k, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: _ink)),
              ),
            ),
          ),
        );
    return Column(children: [
      const SizedBox(height: 4),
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
