import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme.dart';
import 'wallet.dart';

/// लॉक स्क्रीन के ऊपर सिर्फ़ QR — History, कमाई, UPI बदलना यहाँ से नहीं होता
class LockQrApp extends StatelessWidget {
  const LockQrApp({super.key});
  @override
  Widget build(BuildContext context) {
    final pad = WidgetsBinding.instance.platformDispatcher.defaultRouteName == '/pad';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: boloTheme(),
      home: LockQr(startPad: pad),
    );
  }
}

const _ink = Color(0xFF1D1609);
const _soft = Color(0xFFEFE6D2);
const _brown = Color(0xFF5A4D33);
const _muted = Color(0xFF8A7B5C);
const _dark = Color(0xFF16130E);
const _edge = Color(0xFFEADFC6);

class LockQr extends StatefulWidget {
  final bool startPad;
  const LockQr({super.key, this.startPad = false});
  @override
  State<LockQr> createState() => _LockQrState();
}

class _LockQrState extends State<LockQr> {
  Wallet w = Wallet();
  bool ready = false;
  late bool pad = widget.startPad;
  String buf = '';

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: B.cream,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));
    Wallet.load().then((v) => setState(() {
          w = v;
          ready = true;
        }));
  }

  void _close() => SystemNavigator.pop();

  Future<void> _setAmt(int v) async {
    setState(() {
      w.amt = v;
      pad = false;
    });
    await w.save();
  }

  @override
  Widget build(BuildContext context) {
    final c = w.cur;
    return Scaffold(
      backgroundColor: B.cream,
      body: SafeArea(
        child: !ready
            ? const SizedBox()
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(11)),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.lock_outline_rounded, size: 15, color: _brown),
                        SizedBox(width: 6),
                        Text('फ़ोन लॉक है · सिर्फ़ QR', style: TextStyle(fontSize: 12, color: _brown)),
                      ]),
                    ),
                    const Spacer(),
                    IconButton(onPressed: _close, icon: const Icon(Icons.close_rounded, color: _brown)),
                  ]),
                  if (c == null)
                    const Expanded(
                      child: Center(
                        child: Text('पहले फ़ोन खोलकर बोलो में अपनी UPI ID जोड़ें', textAlign: TextAlign.center, style: TextStyle(color: _ink, fontSize: 16)),
                      ),
                    )
                  else if (pad)
                    Expanded(child: _pad())
                  else
                    Expanded(child: _qr(c)),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _close,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(18)),
                      child: const Text('हो गया — वापस लॉक करें',
                          textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('History, कमाई और UPI बदलना फ़ोन खोलने के बाद ही', style: TextStyle(fontSize: 11.5, color: _muted)),
                ]),
              ),
      ),
    );
  }

  Widget _qr(UpiAcc c) {
    final m = c.mark;
    return Column(children: [
      const SizedBox(height: 10),
      Text(c.name.isEmpty ? 'मेरी दुकान' : c.name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
      GestureDetector(
        onTap: () => setState(() {
          pad = true;
          buf = w.amt > 0 ? '${w.amt}' : '';
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.gold, width: 2.5))),
          child: Text(w.amt > 0 ? '₹ ${w.amt}' : '₹ —', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: _ink, height: 1.2)),
        ),
      ),
      const SizedBox(height: 14),
      Expanded(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _edge)),
          child: Center(child: BadgeQr(data: w.upiLink(), badge: m.short, color: m.color, img: c.hasImg ? c.img : '')),
        ),
      ),
      const SizedBox(height: 8),
      Text(c.upi, style: const TextStyle(fontSize: 12, color: _muted)),
      const SizedBox(height: 14),
      Row(children: [
        for (final v in [0, 100, 200, 500, 1000])
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => _setAmt(v),
                child: Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: w.amt == v ? _dark : _soft, borderRadius: BorderRadius.circular(12)),
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(v == 0 ? 'खुली' : '₹$v',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: w.amt == v ? B.gold2 : _brown)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
    ]);
  }

  Widget _pad() {
    Widget key(String k) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: GestureDetector(
              onTap: () => setState(() {
                if (k == '⌫') {
                  if (buf.isNotEmpty) buf = buf.substring(0, buf.length - 1);
                } else if (buf.length < 6) {
                  buf = (buf == '0' ? '' : buf) + k;
                }
              }),
              child: Container(
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: _edge)),
                child: k == '⌫'
                    ? const Icon(Icons.backspace_outlined, color: _ink)
                    : Text(k, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: _ink)),
              ),
            ),
          ),
        );
    return Column(children: [
      const SizedBox(height: 20),
      const Text('रकम डालें', style: TextStyle(fontSize: 14, color: _muted)),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: B.gold, width: 2.5))),
        child: Text('₹ ${buf.isEmpty ? '0' : buf}', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: _ink)),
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
            padding: const EdgeInsets.all(4),
            child: GestureDetector(
              onTap: () => _setAmt(int.tryParse(buf) ?? 0),
              child: Container(
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(16)),
                child: const Text('✓ QR', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: B.onGold)),
              ),
            ),
          ),
        ),
      ]),
    ]);
  }
}
