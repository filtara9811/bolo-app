import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// UPI ID किस ऐप/बैंक की है — QR के बीच का निशान
class Mark {
  final String name, short;
  final Color color;
  final bool bank;
  const Mark(this.name, this.short, this.color, [this.bank = false]);
}

const _pe = Mark('PhonePe', 'पे', Color(0xFF6B3FA0));
const _pt = Mark('Paytm', 'पी', Color(0xFF1F6FBF));
const _gp = Mark('Google Pay', 'जी', Color(0xFF2F8A4F));
const _bh = Mark('BHIM', 'भी', Color(0xFFE0752D));
const _am = Mark('Amazon Pay', 'अ', Color(0xFF232F3E));

Mark markOf(String upi) {
  final h = upi.contains('@') ? upi.split('@').last.toLowerCase() : '';
  if (['ybl', 'ibl', 'axl'].contains(h)) return _pe;
  if (h == 'paytm' || h.startsWith('pt')) return _pt;
  if (h.startsWith('ok')) return _gp;
  if (h == 'upi') return _bh;
  if (h == 'apl' || h == 'yapl' || h == 'rapl') return _am;
  const banks = {
    'sbi': 'SBI', 'hdfcbank': 'HDFC', 'icici': 'ICICI', 'axisbank': 'Axis', 'kotak': 'Kotak',
    'pnb': 'PNB', 'barodampay': 'BOB', 'yesbank': 'Yes Bank', 'idfcbank': 'IDFC', 'aubank': 'AU',
  };
  final b = banks[h];
  if (b != null) return Mark('$b बैंक', '', const Color(0xFF8A4B1C), true);
  return const Mark('UPI', '₹', Color(0xFF16130E));
}

/// किस ऐप के भुगतान की सूचना — हिस्ट्री का फ़िल्टर
String appKeyOf(String upi) => markOf(upi).name;

/// हाथ से चुना निशान (mk): '' अपने आप · pe pt gp bh am bank · img = अपनी फ़ोटो
const kMarks = {'pe': _pe, 'pt': _pt, 'gp': _gp, 'bh': _bh, 'am': _am};

class UpiAcc {
  String upi, name, mk, img;
  bool ok; // नाम जाँचा गया
  UpiAcc(this.upi, this.name, {this.mk = '', this.img = '', this.ok = false});
  Map<String, dynamic> toJson() => {'u': upi, 'n': name, 'mk': mk, 'img': img, 'ok': ok};
  static UpiAcc from(Map m) => UpiAcc('${m['u'] ?? ''}', '${m['n'] ?? ''}',
      mk: '${m['mk'] ?? ''}', img: '${m['img'] ?? ''}', ok: m['ok'] == true);
  Mark get mark {
    if (kMarks.containsKey(mk)) return kMarks[mk]!;
    if (mk == 'bank') return const Mark('बैंक', '', Color(0xFF8A4B1C), true);
    return markOf(upi);
  }

  bool get hasImg => mk == 'img' && img.isNotEmpty;
}

/// UPI के अलावा QR: Wi-Fi, लिंक, फ़ोन
class ExtraQr {
  String kind, title, a, b; // wifi: a=नाम b=पासवर्ड · link: a=लिंक · phone: a=नंबर
  ExtraQr(this.kind, this.title, this.a, [this.b = '']);
  Map<String, dynamic> toJson() => {'k': kind, 't': title, 'a': a, 'b': b};
  static ExtraQr from(Map m) => ExtraQr('${m['k']}', '${m['t'] ?? ''}', '${m['a'] ?? ''}', '${m['b'] ?? ''}');

  static String _esc(String s) => s.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');
  String get data => switch (kind) {
        'wifi' => 'WIFI:T:${b.isEmpty ? 'nopass' : 'WPA'};S:${_esc(a)};P:${_esc(b)};;',
        'phone' => 'tel:$a',
        _ => a.startsWith('http') ? a : 'https://$a',
      };
  IconData get iconData => switch (kind) { 'wifi' => Icons.wifi_rounded, 'phone' => Icons.call_outlined, _ => Icons.link_rounded };
  String get kindName => switch (kind) { 'wifi' => 'Wi-Fi', 'phone' => 'फ़ोन', _ => 'लिंक' };
  String get line => switch (kind) {
        'wifi' => '$a · ${b.isEmpty ? 'बिना पासवर्ड' : 'पासवर्ड छिपा है'}',
        'phone' => a,
        _ => a,
      };
  String get hint => switch (kind) {
        'wifi' => 'ग्राहक स्कैन करे → Wi-Fi अपने आप जुड़े',
        'phone' => 'स्कैन करते ही आपका नंबर डायल होगा',
        _ => 'स्कैन करते ही लिंक खुलेगा',
      };
}

/// एक भुगतान (फ़ोन की सूचना से — native सर्विस लिखती है)
class PayTx {
  final DateTime t;
  final double amt;
  final String from, app;
  PayTx(this.t, this.amt, this.from, this.app);
}

class Wallet {
  List<UpiAcc> upis = [];
  int sel = 0;
  List<ExtraQr> extras = [];
  int amt = 0;
  List<PayTx> log = [];
  bool listenOn = false, speak = true;

  UpiAcc? get cur => upis.isEmpty ? null : upis[sel.clamp(0, upis.length - 1)];

  static Future<Wallet> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final w = Wallet();
    try {
      final raw = p.getString('upiList');
      if (raw != null) {
        w.upis = (jsonDecode(raw) as List).map((e) => UpiAcc.from(e as Map)).toList();
      } else {
        // पुराने वर्ज़न की एक UPI ID
        final u = p.getString('qrUpi') ?? '';
        if (u.contains('@')) w.upis = [UpiAcc(u, p.getString('qrName') ?? '')];
      }
    } catch (_) {}
    try {
      final raw = p.getString('qrExtra');
      if (raw != null) w.extras = (jsonDecode(raw) as List).map((e) => ExtraQr.from(e as Map)).toList();
    } catch (_) {}
    w.sel = p.getInt('upiSel') ?? 0;
    if (w.sel >= w.upis.length) w.sel = 0;
    w.amt = p.getInt('qrAmt') ?? 0;
    w.listenOn = p.getBool('nlOn') ?? false;
    w.speak = p.getBool('paySpeak') ?? true;
    try {
      final raw = p.getString('payLog');
      if (raw != null) {
        w.log = (jsonDecode(raw) as List).map((e) {
          final m = e as Map;
          return PayTx(DateTime.fromMillisecondsSinceEpoch((m['t'] as num).toInt()), (m['a'] as num).toDouble(),
              '${m['f'] ?? ''}', '${m['app'] ?? ''}');
        }).toList()
          ..sort((a, b) => b.t.compareTo(a.t));
      }
    } catch (_) {}
    return w;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('upiList', jsonEncode(upis.map((e) => e.toJson()).toList()));
    await p.setString('qrExtra', jsonEncode(extras.map((e) => e.toJson()).toList()));
    await p.setInt('upiSel', sel);
    await p.setInt('qrAmt', amt);
    final c = cur;
    // पुराने कोड के लिए भी
    await p.setString('qrUpi', c?.upi ?? '');
    await p.setString('qrName', c?.name ?? '');
  }

  Future<void> setSpeak(bool v) async {
    speak = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('paySpeak', v);
  }

  String upiLink([UpiAcc? a, int? amount]) {
    final u = a ?? cur;
    if (u == null) return '';
    final am = amount ?? amt;
    // हर UPI ऐप समझे: खाली जगह %20 (+ नहीं), नाम सिर्फ़ अंग्रेज़ी अक्षर
    var pn = u.name.replaceAll(RegExp(r'[^A-Za-z0-9 .&-]'), '').trim();
    if (pn.isEmpty) pn = 'Shop';
    final q = <String, String>{'pa': u.upi.trim(), 'pn': pn};
    if (am > 0) q['am'] = am.toStringAsFixed(2);
    q['cu'] = 'INR';
    return 'upi://pay?${q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value).replaceAll('%40', '@')}').join('&')}';
  }

  /// चुनी अवधि के भुगतान (0 आज, 1 कल, 2 हफ़्ता, 3 महीना)
  List<PayTx> range(int r, {String? app}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final (from, to) = switch (r) {
      1 => (today.subtract(const Duration(days: 1)), today),
      2 => (today.subtract(const Duration(days: 6)), today.add(const Duration(days: 1))),
      3 => (DateTime(now.year, now.month, 1), today.add(const Duration(days: 1))),
      _ => (today, today.add(const Duration(days: 1))),
    };
    return log.where((x) => !x.t.isBefore(from) && x.t.isBefore(to) && (app == null || x.app == app)).toList();
  }
}

String rs(num v) {
  final s = v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  final parts = s.split('.');
  var n = parts[0];
  if (n.length > 3) {
    var rest = n.substring(0, n.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    n = '${groups.join(',')},${n.substring(n.length - 3)}';
  }
  return '₹$n${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String hhmm(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final part = t.hour < 12 ? 'सुबह' : (t.hour < 16 ? 'दोपहर' : (t.hour < 19 ? 'शाम' : 'रात'));
  return '$h:${t.minute.toString().padLeft(2, '0')} $part';
}

/// QR + बीच में छोटा निशान (H लेवल — बीच ढकने पर भी स्कैन होता है)
class BadgeQr extends StatelessWidget {
  final String data;
  final String badge;
  final IconData? icon;
  final Color color;
  final double? size;
  final String img; // अपनी फ़ोटो (बीच में)
  const BadgeQr({super.key, required this.data, required this.badge, required this.color, this.icon, this.size, this.img = ''});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, c) {
      final s = size ?? (c.maxWidth < c.maxHeight ? c.maxWidth : c.maxHeight);
      final bs = s * 0.15;
      final qz = s * 0.06; // चारों ओर सफ़ेद किनारा — स्कैन पक्का
      return SizedBox(
        width: s,
        height: s,
        child: Stack(alignment: Alignment.center, children: [
          QrImageView(
            data: data,
            version: QrVersions.auto,
            size: s,
            padding: EdgeInsets.all(qz),
            errorCorrectionLevel: QrErrorCorrectLevel.H,
            backgroundColor: Colors.white,
          ),
          Container(
            width: bs + 6,
            height: bs + 6,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(bs * 0.32)),
            child: img.isNotEmpty
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(bs * 0.28),
                    child: Image.file(File(img), width: bs, height: bs, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => SizedBox(width: bs, height: bs)),
                  )
                : Container(
              width: bs,
              height: bs,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(bs * 0.28)),
              child: icon != null || badge.isEmpty
                  ? Icon(icon ?? Icons.account_balance_outlined, size: bs * 0.58, color: Colors.white)
                  : FittedBox(
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Text(badge, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ),
          ),
        ]),
      );
    });
  }
}

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Today / Yesterday / 29 Dec
String dayName(DateTime d) {
  final n = DateTime.now();
  final diff = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${d.day} ${_mon[d.month - 1]}${d.year != n.year ? ' ${d.year}' : ''}';
}

/// QR से UPI ID और नाम निकालें (upi://pay?pa=..&pn=..)
(String, String)? parseUpiQr(String raw) {
  try {
    final t = raw.trim();
    if (!t.toLowerCase().startsWith('upi:')) {
      if (RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(t)) return (t, '');
      return null;
    }
    final u = Uri.parse(t.replaceFirst(RegExp('^upi:', caseSensitive: false), 'upi:'));
    final pa = u.queryParameters['pa'] ?? '';
    if (!pa.contains('@')) return null;
    return (pa, (u.queryParameters['pn'] ?? '').trim());
  } catch (_) {
    return null;
  }
}

/// मुखौटा: छोटा गोल निशान (ऐप का अक्षर / बैंक / अपनी फ़ोटो)
class UpiBadge extends StatelessWidget {
  final UpiAcc u;
  final double size;
  const UpiBadge(this.u, {super.key, this.size = 30});
  @override
  Widget build(BuildContext context) {
    final m = u.mark;
    final r = BorderRadius.circular(size * 0.28);
    if (u.hasImg) {
      return ClipRRect(
        borderRadius: r,
        child: Image.file(File(u.img), width: size, height: size, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => SizedBox(width: size, height: size)),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: m.color, borderRadius: r),
      child: m.bank
          ? Icon(Icons.account_balance_outlined, size: size * 0.56, color: Colors.white)
          : Text(m.short, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42)),
    );
  }
}
