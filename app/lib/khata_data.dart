import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'wallet.dart';
import 'native.dart';
import 'lang.dart';

/// एक लेन-देन: u = उधार दिया (ग्राहक) / माल लिया (सप्लायर) · m = पैसा मिला / पैसा दिया
class KEntry {
  final String id;
  int t; // कब जोड़ा
  int bd; // बिल की तारीख़
  String k; // 'u' | 'm'
  double a;
  String note;
  bool auto; // UPI सूचना से अपने आप
  List<String> photos;
  bool del;
  int delAt;
  List<Map<String, dynamic>> hist; // पहले क्या था — हर बदलाव का रिकॉर्ड
  KEntry(this.t, this.k, this.a,
      {String? id, int? bd, this.note = '', this.auto = false, List<String>? photos, this.del = false, this.delAt = 0, List<Map<String, dynamic>>? hist})
      : id = id ?? '${t}_${DateTime.now().microsecondsSinceEpoch % 100000}',
        bd = bd ?? t,
        photos = photos ?? [],
        hist = hist ?? [];
  Map<String, dynamic> toJson() =>
      {'id': id, 't': t, 'bd': bd, 'k': k, 'a': a, 'n': note, 'au': auto, 'ph': photos, 'del': del, 'da': delAt, 'h': hist};
  static KEntry from(Map m) => KEntry(
        (m['t'] as num).toInt(),
        '${m['k']}',
        (m['a'] as num).toDouble(),
        id: m['id'] == null ? null : '${m['id']}',
        bd: (m['bd'] as num?)?.toInt(),
        note: '${m['n'] ?? ''}',
        auto: m['au'] == true,
        photos: [for (final p in (m['ph'] as List? ?? [])) '$p'],
        del: m['del'] == true,
        delAt: (m['da'] as num?)?.toInt() ?? 0,
        hist: [for (final h in (m['h'] as List? ?? [])) Map<String, dynamic>.from(h as Map)],
      );
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(t);
  DateTime get billTime => DateTime.fromMillisecondsSinceEpoch(bd);

  /// बदलने से पहले पुरानी हालत सहेजें
  void snapshot(String what) {
    hist.add({'at': DateTime.now().millisecondsSinceEpoch, 'w': what, 'a': a, 'k': k, 'n': note, 'bd': bd, 'ph': photos.length});
  }
}

class KCustomer {
  final String id;
  String name, phone, cat; // cat: 'c' ग्राहक · 's' सप्लायर · या अपनी श्रेणी
  List<String> alias; // UPI में आने वाला नाम (जैसे RAMESH KUMAR) — अपने आप पहचान के लिए
  int promise; // वादे की तारीख़ (0 = नहीं)
  int remind; // आख़िरी बार याद दिलाया
  List<KEntry> entries;
  List<Map<String, dynamic>> rems; // याद: {t: कब (ms), m: संदेश}
  Map<String, String> x; // firm, phone2, email, addr, gst
  double limit; // उधार सीमा (0 = नहीं)
  bool pin = false, watch = false; // ऊपर टिका · नज़र में
  List<int> sent = []; // कब-कब याद भेजी
  String flag = '', badge = ''; // झंडा: r/y/g · बैज: vip/bad/stop
  KCustomer(this.id, this.name, this.phone,
      {this.cat = 'c', List<String>? alias, this.promise = 0, this.remind = 0, List<KEntry>? entries, List<Map<String, dynamic>>? rems, Map<String, String>? x, this.limit = 0})
      : alias = alias ?? [],
        entries = entries ?? [],
        rems = rems ?? [],
        x = x ?? {};

  /// आने वाली / आज की याद (बीती हुई नहीं)
  // ── बार-बार वाली याद: r['rp'] = h1/h3/h6/d/w/m, r['on'] == false = बंद ──
  static const repOpts = ['ms', 'd', 'h3', 'w', 'm'];
  static bool isRep(Map r) => r['rp'] != null && r['on'] != false && r['ps'] != true;
  static bool paused(Map r) => r['ps'] == true;
  static int repIv(String rp) => switch (rp) {
        'h1' => 3600000,
        'h3' => 3 * 3600000,
        'h6' => 6 * 3600000,
        'd' || 'ms' => 86400000,
        'w' => 7 * 86400000,
        _ => 0, // महीना
      };

  /// एक याद की कड़ियाँ: (शुरुआत, अंतर) — सुबह-शाम में दो
  static List<(int, int)> _series(Map r) {
    final t0 = (r['t'] as num).toInt();
    final rp = '${r['rp']}';
    if (rp != 'ms') return [(t0, repIv(rp))];
    final d = DateTime.fromMillisecondsSinceEpoch(t0);
    final ev = (r['t2'] as num?)?.toInt() ?? 18 * 60;
    var e = DateTime(d.year, d.month, d.day, ev ~/ 60, ev % 60).millisecondsSinceEpoch;
    if (e < t0) e += 86400000;
    return [(t0, 86400000), (e, 86400000)];
  }

  static bool _night(int t) {
    final h = DateTime.fromMillisecondsSinceEpoch(t).hour;
    return h < 9 || h >= 21;
  }

  static int? _prev1(int t0, int iv, int now) {
    if (now < t0) return null;
    if (iv > 0) {
      var p = t0 + ((now - t0) ~/ iv) * iv;
      if (iv < 86400000) {
        var n = 0;
        while (_night(p) && p - iv >= t0 && n++ < 48) {
          p -= iv;
        }
      }
      return p;
    }
    final d = DateTime.fromMillisecondsSinceEpoch(t0);
    var p = t0;
    for (var i = 1; i < 600; i++) {
      final n = DateTime(d.year, d.month + i, d.day, d.hour, d.minute).millisecondsSinceEpoch;
      if (n > now) break;
      p = n;
    }
    return p;
  }

  static int _next1(int t0, int iv, int now) {
    if (now < t0) return t0;
    if (iv > 0) {
      var t = t0 + ((now - t0) ~/ iv + 1) * iv;
      if (iv < 86400000) {
        var n = 0;
        while (_night(t) && n++ < 48) {
          t += iv; // घंटे वाली: रात 9 से सुबह 9 नहीं
        }
      }
      return t;
    }
    final d = DateTime.fromMillisecondsSinceEpoch(t0);
    for (var i = 1; i < 600; i++) {
      final n = DateTime(d.year, d.month + i, d.day, d.hour, d.minute).millisecondsSinceEpoch;
      if (n > now) return n;
    }
    return t0;
  }

  /// अब तक की आख़िरी बारी (अभी शुरू नहीं हुई तो null)
  static int? repPrev(Map r, int now) {
    int? best;
    for (final (t0, iv) in _series(r)) {
      final p = _prev1(t0, iv, now);
      if (p != null && (best == null || p > best)) best = p;
    }
    return best;
  }

  /// अगली बारी
  static int repNext(Map r, int now) => _series(r).map((x) => _next1(x.$1, x.$2, now)).reduce((a, b) => a < b ? a : b);

  /// फ़ोन के अलार्म: (शुरुआत/अगली, अंतर)
  static List<(int, int)> repAlarms(Map r, int now) => [for (final (t0, iv) in _series(r)) (_next1(t0, iv, now), iv == 0 ? -1 : iv)];

  static String repLabel(String? rp) => switch (rp) {
        'ms' => L('सुबह-शाम', 'Morning & evening'),
        'h1' => L('हर घंटे', 'Hourly'),
        'h3' => L('हर 3 घंटे', 'Every 3h'),
        'h6' => L('हर 6 घंटे', 'Every 6h'),
        'd' => L('रोज़', 'Daily'),
        'w' => L('हर हफ़्ते', 'Weekly'),
        'm' => L('हर महीने', 'Monthly'),
        _ => '',
      };

  /// याद का समय — बार-बार वाली में अगली बारी
  static int remAt(Map r) => isRep(r) ? repNext(r, DateTime.now().millisecondsSinceEpoch) : (r['t'] as num).toInt();

  List<Map<String, dynamic>> get upcoming {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day).millisecondsSinceEpoch;
    return rems.where((r) => r['rp'] != null || (r['t'] as num).toInt() >= today).toList()..sort((a, b) => remAt(a).compareTo(remAt(b)));
  }

  static bool _same(int a, DateTime n) {
    final d = DateTime.fromMillisecondsSinceEpoch(a);
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  /// इस बारी की भेज दी?
  static bool remDone(Map r) {
    if (!isRep(r)) return r['sent'] != null;
    final p = repPrev(r, DateTime.now().millisecondsSinceEpoch);
    return p != null && ((r['sent'] as num?)?.toInt() ?? 0) >= p;
  }

  /// आज की याद (भेजी हो या नहीं)
  Map<String, dynamic>? get todayRemMap {
    final n = DateTime.now();
    final now = n.millisecondsSinceEpoch;
    for (final r in rems) {
      if (!isRep(r)) continue;
      final p = repPrev(r, now);
      if (p != null && _same(p, n)) return r;
    }
    for (final r in rems) {
      if (isRep(r) || paused(r)) continue;
      if (_same((r['t'] as num).toInt(), n)) return r;
    }
    return null;
  }

  /// आज भेजनी बाकी है
  bool get remToday {
    final r = todayRemMap;
    return r != null && !remDone(r);
  }

  /// आज भेज दी
  bool get remSentToday {
    final r = todayRemMap;
    return r != null && remDone(r);
  }

  bool get supplier => cat == 's';
  List<KEntry> get live => entries.where((e) => !e.del).toList();

  /// u − m (हटाई एंट्री छोड़कर)
  double get raw => live.fold(0.0, (s, e) => s + (e.k == 'u' ? e.a : -e.a));

  /// + = आपको लेने हैं · − = आपको देने हैं
  double get bal => supplier ? -raw : raw;
  int get last => entries.isEmpty ? 0 : entries.map((e) => e.del ? e.delAt : e.t).reduce((a, b) => a > b ? a : b);
  KEntry? get lastEntry {
    final l = [...entries]..sort((a, b) => b.t.compareTo(a.t));
    return l.isEmpty ? null : l.first;
  }

  String get uLabel => supplier ? L('माल लिया', 'Goods taken') : L('उधार दिया', 'Credit given');
  String get mLabel => supplier ? L('पैसा दिया', 'Paid') : L('पैसा मिला', 'Received');
  String get uShort => supplier ? L('माल', 'goods') : L('उधार', 'credit');
  String get mShort => supplier ? 'दिए' : 'मिले';

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'p': phone,
        'c': cat,
        'al': alias,
        'pr': promise,
        'rm': remind,
        'e': entries.map((e) => e.toJson()).toList(),
        'rem': rems,
        'x': x,
        'lim': limit,
        if (pin) 'pin': true,
        if (watch) 'wt': true,
        if (flag.isNotEmpty) 'fl': flag,
        if (badge.isNotEmpty) 'bg': badge,
        if (sent.isNotEmpty) 'sn': sent,
      };
  static KCustomer from(Map m) => KCustomer(
        '${m['id']}',
        '${m['n'] ?? ''}',
        '${m['p'] ?? ''}',
        cat: '${m['c'] ?? 'c'}',
        alias: [for (final a in (m['al'] as List? ?? [])) '$a'],
        promise: (m['pr'] as num?)?.toInt() ?? 0,
        remind: (m['rm'] as num?)?.toInt() ?? 0,
        entries: [for (final e in (m['e'] as List? ?? [])) KEntry.from(e as Map)],
        rems: [
          for (final r in (m['rem'] as List? ?? [])) Map<String, dynamic>.from(r as Map),
          if (m['rem'] == null && ((m['pr'] as num?)?.toInt() ?? 0) > 0) {'t': (m['pr'] as num).toInt() + 10 * 3600000, 'm': ''},
        ],
        x: {for (final e in ((m['x'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'},
        limit: (m['lim'] as num?)?.toDouble() ?? 0,
      )
        ..pin = m['pin'] == true
        ..watch = m['wt'] == true
        ..flag = '${m['fl'] ?? ''}'
        ..badge = '${m['bg'] ?? ''}'
        ..sent = [for (final x in (m['sn'] as List? ?? [])) (x as num).toInt()];
}

/// UPI से आया पैसा जो अभी किसी खाते से नहीं जुड़ा
class KPending {
  final PayTx tx;
  KPending(this.tx);
  String get key => '${tx.t.millisecondsSinceEpoch}_${tx.amt}';
}

class Khata {
  List<KCustomer> list = [];
  List<(String, String)> cats = [('c', 'ग्राहक'), ('s', 'सप्लायर')];
  Map<String, String> catImg = {}; // श्रेणी → फ़ोटो

  /// दिखाने वाला नाम (हिंदी / English)
  String catName(String id, String n) => id == 'c' && n == 'ग्राहक' ? L('ग्राहक', 'Customers') : (id == 's' && n == 'सप्लायर' ? L('सप्लायर', 'Suppliers') : n);
  int seen = 0; // इस समय तक के भुगतान देख लिए
  Set<String> done = {}; // जोड़े/छोड़े गए भुगतान
  List<KPending> pending = [];
  List<String> autoMsgs = []; // "रमेश ने ₹500 चुका दिए"

  double get lene => list.fold(0.0, (s, c) => s + (c.bal > 0 ? c.bal : 0));
  double get dene => list.fold(0.0, (s, c) => s + (c.bal < 0 ? -c.bal : 0));

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  KCustomer? matchPayer(String from) {
    final f = _norm(from);
    if (f.length < 3) return null;
    KCustomer? hit;
    for (final c in list.where((c) => !c.supplier)) {
      final names = [c.name, ...c.alias].map(_norm).where((e) => e.length >= 3);
      for (final n in names) {
        if (f == n || f.startsWith('$n ') || n.startsWith('$f ') || (n.split(' ').first.length >= 4 && f.split(' ').first == n.split(' ').first)) {
          if (hit != null && hit.id != c.id) return null; // दो ग्राहक मिलें तो अंदाज़ा नहीं लगाएँगे
          hit = c;
        }
      }
    }
    return hit;
  }

  static Future<Khata> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final k = Khata();
    try {
      k.list = [for (final m in (jsonDecode(p.getString('khata') ?? '[]') as List)) KCustomer.from(m as Map)];
    } catch (_) {}
    try {
      final c2 = p.getString('khataCats2');
      if (c2 != null) {
        // पूरा क्रम (आगे-पीछे किया हुआ) + फ़ोटो
        final l = jsonDecode(c2) as List;
        k.cats = [for (final m in l) ('${m['id']}', '${m['n']}')];
        for (final m in l) {
          if ('${m['img'] ?? ''}'.isNotEmpty) k.catImg['${m['id']}'] = '${m['img']}';
        }
        if (!k.cats.any((e) => e.$1 == 'c')) k.cats.insert(0, ('c', 'ग्राहक'));
        if (!k.cats.any((e) => e.$1 == 's')) k.cats.insert(1, ('s', 'सप्लायर'));
      } else {
        final c = jsonDecode(p.getString('khataCats') ?? '[]') as List;
        for (final m in c) {
          final id = '${m['id']}';
          if (!k.cats.any((e) => e.$1 == id)) k.cats.add((id, '${m['n']}'));
        }
      }
    } catch (_) {}
    k.seen = p.getInt('khataSeen') ?? DateTime.now().millisecondsSinceEpoch;
    if (p.getInt('khataSeen') == null) await p.setInt('khataSeen', k.seen);
    k.done = (p.getStringList('khataDone') ?? []).toSet();
    await k._settle();
    return k;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('khata', jsonEncode(list.map((c) => c.toJson()).toList()));
    await p.setString('khataCats', jsonEncode([for (final c in cats.where((c) => c.$1 != 'c' && c.$1 != 's')) {'id': c.$1, 'n': c.$2}]));
    await p.setString('khataCats2', jsonEncode([for (final c in cats) {'id': c.$1, 'n': c.$2, if (catImg[c.$1] != null) 'img': catImg[c.$1]}]));
    await p.setInt('khataSeen', seen);
    final d = done.toList();
    await p.setStringList('khataDone', d.length > 300 ? d.sublist(d.length - 300) : d);
    syncReminders();
  }

  /// याद का संदेश (अपने आप)
  static String defaultMsg(KCustomer c, String shop, String upi) => c.supplier
      ? 'नमस्ते ${c.name} जी 🙏\n$shop का आपके यहाँ ${rs(c.bal.abs())} का हिसाब है।\nधन्यवाद — $shop'
      : c.bal > 0
          ? 'नमस्ते ${c.name} जी 🙏\n$shop में आपका *${rs(c.bal)}* बाकी है।${upi.isNotEmpty ? '\nUPI ID: $upi' : ''}\nधन्यवाद — $shop'
          : c.bal < 0
              ? 'नमस्ते ${c.name} जी 🙏\n$shop के हिसाब में आपके *${rs(-c.bal)}* हमारी तरफ़ जमा हैं।\nधन्यवाद — $shop'
              : 'नमस्ते ${c.name} जी 🙏\n$shop में आपका हिसाब बराबर है। धन्यवाद 🙏';

  /// WhatsApp वाला नंबर: 91 + 10 अंक ('' = नंबर नहीं/ग़लत)
  static String waNum(String phone) {
    var p = phone.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
    if (p.length == 10) p = '91$p';
    return p.length >= 11 ? p : '';
  }

  static String waLink(KCustomer c, String msg) {
    final ph = waNum(c.phone);
    return ph.isEmpty ? 'https://wa.me/?text=${Uri.encodeComponent(msg)}' : 'https://wa.me/$ph?text=${Uri.encodeComponent(msg)}';
  }

  /// सारी याद फ़ोन में तय करें (सूचना उसी समय आएगी)
  Future<void> syncReminders() async {
    try {
      final w = await Wallet.load();
      final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
      final upi = w.cur?.upi ?? '';
      final l = <Map<String, Object>>[];
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final c in list) {
        for (final r in c.upcoming) {
          if (KCustomer.paused(r)) continue;
          final rep = KCustomer.isRep(r);
          final t0 = (r['t'] as num).toInt();
          final msg = '${r['m'] ?? ''}'.isEmpty ? defaultMsg(c, shop, upi) : '${r['m']}';
          final files = ((r['a'] as List?)?.isNotEmpty ?? false) || r['v'] == true;
          final al = rep ? KCustomer.repAlarms(r, now) : [(t0, 0)];
          for (var j = 0; j < al.length; j++) {
            l.add({
              'id': ((c.id.hashCode ^ t0).abs() + j * 7919) % 2000000000,
              't': al[j].$1,
              'rep': al[j].$2,
              'title': '${rep ? '🔁' : '🔔'} ${c.name} को याद दिलाना है',
              'text': '${rs(c.bal.abs())} ${c.bal >= 0 ? 'बाकी' : 'देने हैं'} · संदेश${files ? ' + QR/आवाज़/फ़ाइल' : ''} तैयार — दबाएँ',
              'wa': (files || rep) ? 'bolo:${c.id}|$t0' : waLink(c, msg),
            });
          }
        }
      }
      await Native.remSync(l);
    } catch (_) {}
  }

  /// आज जिन्हें याद दिलाना है
  List<KCustomer> get todayRem => list.where((c) => c.remToday).toList();
  List<KCustomer> get todaySent => list.where((c) => c.remSentToday).toList();

  /// UPI से आए नए पैसे: नाम मिले तो अपने आप "पैसा मिला", नहीं तो "किसका है?" में
  Future<void> _settle() async {
    final w = await Wallet.load();
    var changed = false;
    for (final tx in w.log.reversed) {
      final pk = KPending(tx);
      if (tx.t.millisecondsSinceEpoch < seen - 7 * 86400000) continue; // पिछले 7 दिन तक
      if (done.contains(pk.key)) continue;
      final c = tx.from.isEmpty ? null : matchPayer(tx.from);
      if (c != null && !c.supplier && c.bal > 0 && tx.t.millisecondsSinceEpoch >= seen) {
        c.entries.add(KEntry(tx.t.millisecondsSinceEpoch, 'm', tx.amt, note: '${tx.app} से', auto: true));
        done.add(pk.key);
        autoMsgs.add('${c.name} ने ${rs(tx.amt)} चुका दिए');
        changed = true;
      } else if (list.any((c) => !c.supplier && c.bal > 0)) {
        pending.add(pk);
      }
    }
    pending.sort((a, b) => b.tx.t.compareTo(a.tx.t));
    if (pending.length > 5) pending = pending.sublist(0, 5);
    if (changed) await save();
  }

  /// "किसका है?" — भुगतान किसी ग्राहक से जोड़ें (और उसका UPI नाम याद रखें)
  Future<void> assign(KPending pk, KCustomer c) async {
    c.entries.add(KEntry(pk.tx.t.millisecondsSinceEpoch, 'm', pk.tx.amt, note: '${pk.tx.app} से', auto: true));
    final n = pk.tx.from.trim();
    if (n.isNotEmpty && !c.alias.contains(n)) c.alias.add(n);
    done.add(pk.key);
    pending.remove(pk);
    await save();
  }

  Future<void> skip(KPending pk) async {
    done.add(pk.key);
    pending.remove(pk);
    await save();
  }
}

/// बोलकर: "रमेश 500 उधार" / "सुनीता ने 200 दिए"
class VoiceEntry {
  final String name;
  final double amt;
  final String k; // u | m
  final String note;
  VoiceEntry(this.name, this.amt, this.k, this.note);

  static const _hiDigits = {'०': '0', '१': '1', '२': '2', '३': '3', '४': '4', '५': '5', '६': '6', '७': '7', '८': '8', '९': '9'};

  static VoiceEntry? parse(String raw) {
    var s = raw;
    _hiDigits.forEach((k, v) => s = s.replaceAll(k, v));
    s = s.replaceAll(',', '');
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(s);
    if (m == null) return null;
    final amt = double.tryParse(m.group(1)!) ?? 0;
    if (amt <= 0) return null;
    final low = s.toLowerCase();
    final paid = RegExp(r'(दिए|दिये|चुका|जमा|मिले|मिला|लौटा|वापस|paid|received|diye)').hasMatch(low);
    final k = paid ? 'm' : 'u';
    var name = s.substring(0, m.start).replaceAll(RegExp(r'\s(ने|को|का|की|के|से)\s*$'), '').trim();
    name = name.replaceAll(RegExp(r'(रुपये|रुपए|₹)'), '').trim();
    var rest = s.substring(m.end).replaceAll(RegExp(r'(रुपये|रुपए|रुपया|₹|उधार|udhar|दिए|दिये|चुका दिए|चुकाए|जमा|मिले|मिला|ने|को)'), ' ');
    rest = rest.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return null;
    return VoiceEntry(name, amt, k, rest);
  }
}


/// भेजे गए संदेशों की गिनती (आगे हर संदेश पर शुल्क के लिए)
class MsgCount {
  static String _m(DateTime d) => '${d.year}${d.month.toString().padLeft(2, '0')}';
  static Future<Map<String, int>> _all() async {
    final p = await SharedPreferences.getInstance();
    try {
      return Map<String, int>.from(jsonDecode(p.getString('msgCount') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> add([int n = 1]) async {
    final p = await SharedPreferences.getInstance();
    final m = await _all();
    final k = _m(DateTime.now());
    m[k] = (m[k] ?? 0) + n;
    m['all'] = (m['all'] ?? 0) + n;
    await p.setString('msgCount', jsonEncode(m));
  }

  static Future<(int month, int all)> get() async {
    final m = await _all();
    return (m[_m(DateTime.now())] ?? 0, m['all'] ?? 0);
  }
}
