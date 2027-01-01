import 'dart:convert';
import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// कार्ड होल्डर का एक कार्ड (विज़िटिंग कार्ड / बिल बुक / बोर्ड से)
class VCard {
  final String id;
  String firm, name, role, work, addr, gst, email, web, note, cat, src;
  List<String> phones;
  List<String> photos;
  int t;
  bool fav;
  bool check; // एक साथ कई जोड़े — अभी जाँचना बाकी
  VCard(this.id,
      {this.firm = '',
      this.name = '',
      this.role = '',
      this.work = '',
      this.addr = '',
      this.gst = '',
      this.email = '',
      this.web = '',
      this.note = '',
      this.cat = '',
      this.src = 'card',
      List<String>? phones,
      List<String>? photos,
      int? t,
      this.fav = false,
      this.check = false})
      : phones = phones ?? [],
        photos = photos ?? [],
        t = t ?? DateTime.now().millisecondsSinceEpoch;

  String get title => firm.isNotEmpty ? firm : (name.isNotEmpty ? name : 'बिना नाम');
  String get person => [name, role].where((e) => e.isNotEmpty).join(' · ');
  String get phone => phones.isEmpty ? '' : phones.first;
  String get mobile => phones.firstWhere((p) => p.length == 10 && '6789'.contains(p[0]), orElse: () => '');
  bool get hasPhoto => photos.any((p) => File(p).existsSync());

  /// कितनी चीज़ें भरी हैं
  int get filled => [firm, name, addr, gst, email, web, work].where((e) => e.isNotEmpty).length + (phones.isNotEmpty ? 1 : 0);

  String get search => [firm, name, addr, work, gst, email, web, note, ...phones].join(' ').toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id, 'f': firm, 'n': name, 'r': role, 'w': work, 'a': addr, 'g': gst, 'e': email, 'wb': web, 'no': note, //
        'c': cat, 's': src, 'p': phones, 'ph': photos, 't': t, 'fv': fav, 'ck': check,
      };

  static VCard from(Map m) => VCard(
        '${m['id']}',
        firm: '${m['f'] ?? ''}',
        name: '${m['n'] ?? ''}',
        role: '${m['r'] ?? ''}',
        work: '${m['w'] ?? ''}',
        addr: '${m['a'] ?? ''}',
        gst: '${m['g'] ?? ''}',
        email: '${m['e'] ?? ''}',
        web: '${m['wb'] ?? ''}',
        note: '${m['no'] ?? ''}',
        cat: '${m['c'] ?? ''}',
        src: '${m['s'] ?? 'card'}',
        phones: [for (final p in (m['p'] as List? ?? [])) '$p'],
        photos: [for (final p in (m['ph'] as List? ?? [])) '$p'],
        t: (m['t'] as num?)?.toInt(),
        fav: m['fv'] == true,
        check: m['ck'] == true,
      );

  /// खाली जगहें दूसरे पढ़े हुए से भरें (पीछे की फ़ोटो / फिर से पढ़ें)
  void fillFrom(VCard o) {
    if (firm.isEmpty) firm = o.firm;
    if (name.isEmpty) name = o.name;
    if (role.isEmpty) role = o.role;
    if (work.isEmpty) work = o.work;
    if (addr.isEmpty) addr = o.addr;
    if (gst.isEmpty) gst = o.gst;
    if (email.isEmpty) email = o.email;
    if (web.isEmpty) web = o.web;
    if (cat.isEmpty) cat = o.cat;
    for (final p in o.phones) {
      if (!phones.contains(p)) phones.add(p);
    }
  }
}

/// कैटेगरी: (id, नाम, निशान)
const kHolderCats = [
  ('cloth', 'कपड़ा', '👗'),
  ('trans', 'ट्रांसपोर्ट', '🚚'),
  ('print', 'प्रिंटिंग', '🖨️'),
  ('kirana', 'किराना', '🛒'),
  ('karigar', 'कारीगर / मिस्त्री', '🔧'),
  ('elec', 'इलेक्ट्रॉनिक्स', '📱'),
  ('food', 'खाना / मिठाई', '🍲'),
  ('med', 'दवा / डॉक्टर', '💊'),
  ('hard', 'हार्डवेयर', '🔩'),
  ('other', 'अन्य', '📁'),
];

class Holder {
  List<VCard> cards = [];
  List<(String, String, String)> cats = [...kHolderCats];

  static Future<Holder> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final h = Holder();
    try {
      h.cards = [for (final m in (jsonDecode(p.getString('holderCards') ?? '[]') as List)) VCard.from(m as Map)];
    } catch (_) {}
    try {
      for (final m in (jsonDecode(p.getString('holderCats') ?? '[]') as List)) {
        final id = '${m['id']}';
        if (!h.cats.any((c) => c.$1 == id)) h.cats.insert(h.cats.length - 1, (id, '${m['n']}', '${m['e'] ?? '📂'}'));
      }
    } catch (_) {}
    return h;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('holderCards', jsonEncode(cards.map((c) => c.toJson()).toList()));
    final mine = cats.where((c) => !kHolderCats.any((k) => k.$1 == c.$1)).map((c) => {'id': c.$1, 'n': c.$2, 'e': c.$3}).toList();
    await p.setString('holderCats', jsonEncode(mine));
  }

  (String, String, String) cat(String id) => cats.firstWhere((c) => c.$1 == id, orElse: () => ('', 'बिना कैटेगरी', '🗂️'));
  int count(String id) => cards.where((c) => c.cat == id).length;

  /// वही नंबर / GST पहले से?
  VCard? same(VCard n) {
    for (final c in cards) {
      if (c.id == n.id) continue;
      if (n.phones.any((p) => c.phones.contains(p))) return c;
      if (n.gst.isNotEmpty && n.gst == c.gst) return c;
    }
    return null;
  }
}

// ═════════════ फ़ोटो से पढ़ना (फ़ोन में ही, बिना इंटरनेट) ═════════════
class _Ln {
  final String t;
  final double h, top, left;
  _Ln(this.t, this.h, this.top, this.left);
}

class CardOcr {
  static TextRecognizer? _lat, _dev;

  static Future<VCard> read(String path, {String src = 'card'}) async {
    _lat ??= TextRecognizer(script: TextRecognitionScript.latin);
    final img = InputImage.fromFilePath(path);
    final lines = <_Ln>[];
    final a = await _lat!.processImage(img);
    for (final b in a.blocks) {
      for (final l in b.lines) {
        final t = l.text.trim();
        if (t.isEmpty) continue;
        final ascii = t.runes.where((r) => r < 128).length;
        if (ascii / t.runes.length < 0.75) continue;
        lines.add(_Ln(t, l.boundingBox.height, l.boundingBox.top, l.boundingBox.left));
      }
    }
    try {
      _dev ??= TextRecognizer(script: TextRecognitionScript.devanagiri);
      final d = await _dev!.processImage(img);
      for (final b in d.blocks) {
        for (final l in b.lines) {
          final t = l.text.trim();
          if (!RegExp(r'[\u0900-\u097F]').hasMatch(t)) continue;
          lines.add(_Ln(t, l.boundingBox.height, l.boundingBox.top, l.boundingBox.left));
        }
      }
    } catch (_) {}
    lines.sort((x, y) => x.top.compareTo(y.top));
    return parse(lines, src: src);
  }

  static final _phoneRe = RegExp(r'(?:\+?\s?91[\s\-.]?)?(?:\(?0\d{2,4}\)?[\s\-.]?)?\d[\d\s\-.]{6,12}\d');
  static final _emailRe = RegExp(r'[\w.+\-]+@[\w\-]+\.[\w.]+');
  static final _webRe = RegExp(r'((https?://)?(www\.)?[\w\-]+\.(com|in|net|org|co\.in|shop|store|biz|info)(/[\w\-./]*)?)', caseSensitive: false);
  static final _gstRe = RegExp(r'\d{2}[A-Z]{5}\d{4}[A-Z][0-9A-Z]Z[0-9A-Z]');
  static final _pinRe = RegExp(r'\b[1-9]\d{2}\s?\d{3}\b');
  static final _addrKw = RegExp(
      r'(road|rd\b|street|st\.|gali|galli|lane|market|mkt|bazar|bazaar|nagar|marg|chowk|colony|sector|plot|shop\s?no|flat|floor|near|opp|behind|block|phase|industrial|area|complex|tower|plaza|house|delhi|mumbai|kolkata|chennai|jaipur|noida|gurgaon|gurugram|ghaziabad|faridabad|india|u\.?p\.?|pin|बाज़ार|बाजार|नगर|गली|रोड|मार्ग|मार्केट|चौक|दिल्ली|कॉलोनी|मोहल्ला|दुकान नं)',
      caseSensitive: false);
  static final _roleRe = RegExp(
      r'\b(prop\.?|proprietor|propriter|director|managing director|m\.?d\.?|manager|owner|partner|ceo|founder|sales|marketing|executive|मालिक|प्रो\.|प्रोपराइटर|प्रबंधक|निदेशक)\b',
      caseSensitive: false);
  static final _workRe = RegExp(
      r'(dealer|dealers|deals in|wholesale|wholesaler|retail|manufacturer|mfg|mfrs|supplier|suppliers|stockist|distributor|all kinds|specialist|importer|exporter|service|services|repair|थोक|फुटकर|विक्रेता|निर्माता|डीलर|सप्लायर|सभी प्रकार)',
      caseSensitive: false);
  static final _junkRe = RegExp(
      r'(tax invoice|invoice|estimate|cash memo|challan|receipt|bill no|subject to|jurisdiction|e\.?\s?&\s?o\.?e|thank|original|duplicate|serial|date|s\.?\s?no|qty|rate|amount|total|बिल|रसीद|दिनांक)',
      caseSensitive: false);

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  static List<String> phonesIn(String s) {
    final out = <String>[];
    for (final m in _phoneRe.allMatches(s)) {
      var d = _digits(m.group(0)!);
      if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
      if (d.length == 11 && d.startsWith('0') && '6789'.contains(d[1])) d = d.substring(1);
      final mobile = d.length == 10 && '6789'.contains(d[0]);
      final land = d.startsWith('0') && d.length >= 10 && d.length <= 12;
      if ((mobile || land) && !out.contains(d)) out.add(d);
    }
    return out;
  }

  static String _title(String s) {
    final letters = s.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.length < 3 || letters != letters.toUpperCase()) return s;
    return s.split(' ').map((w) => w.length <= 2 && !RegExp(r'^[A-Z]{2}$').hasMatch(w) ? w : (w.isEmpty ? w : w[0] + w.substring(1).toLowerCase())).join(' ');
  }

  static String suggestCat(String all) {
    final s = all.toLowerCase();
    bool has(String re) => RegExp(re, caseSensitive: false).hasMatch(s);
    if (has(r'textile|fabric|saree|sari|suit|lehenga|garment|cloth|hosiery|shirting|suiting|dress|boutique|kurti|कपड़|साड़ी|सूट|वस्त्र')) return 'cloth';
    if (has(r'transport|logistic|cargo|courier|roadlines|movers|packers|carrier|tempo|truck|ट्रांसपोर्ट')) return 'trans';
    if (has(r'print|offset|flex|graphics|screen|visiting card|stationer|प्रिंट|छपाई')) return 'print';
    if (has(r'kirana|grocery|general store|provision|departmental|मसाले|किराना|जनरल स्टोर')) return 'kirana';
    if (has(r'electrician|plumber|carpenter|mistri|painter|tailor|welding|repair|mechanic|ac service|मिस्त्री|कारीगर|दर्जी|टेलर')) return 'karigar';
    if (has(r'electronic|mobile|computer|laptop|cctv|led|electrical|इलेक्ट्रॉनिक|मोबाइल')) return 'elec';
    if (has(r'restaurant|sweets|caterer|catering|dhaba|bakery|cafe|food|mithai|मिठाई|भोजन|रेस्टोरेंट')) return 'food';
    if (has(r'medical|pharma|chemist|clinic|hospital|doctor|dr\.|diagnostic|lab|दवा|मेडिकल|डॉक्टर')) return 'med';
    if (has(r'hardware|paint|sanitary|tiles|marble|plywood|steel|pipe|हार्डवेयर')) return 'hard';
    return '';
  }

  static VCard parse(List<_Ln> lines, {String src = 'card'}) {
    final c = VCard(DateTime.now().microsecondsSinceEpoch.toString(), src: src);
    final all = lines.map((l) => l.t).join('\n');
    final used = <_Ln>{};

    // नंबर, ईमेल, वेबसाइट, GST
    for (final l in lines) {
      final ps = phonesIn(l.t);
      final em = _emailRe.firstMatch(l.t);
      final g2 = _gstRe.firstMatch(l.t.toUpperCase().replaceAll(' ', ''));
      if (ps.isNotEmpty) {
        for (final p in ps) {
          if (!c.phones.contains(p)) c.phones.add(p);
        }
        // "Mob: 98..." जैसी लाइन पूरी नंबर वाली हो तो इस्तेमाल हुई
        if (_digits(l.t).length >= l.t.replaceAll(RegExp(r'[^A-Za-z0-9\u0900-\u097F]'), '').length * 0.5) used.add(l);
      }
      if (em != null && c.email.isEmpty) {
        c.email = em.group(0)!.toLowerCase();
        used.add(l);
      }
      if (g2 != null && c.gst.isEmpty) {
        c.gst = g2.group(0)!;
        used.add(l);
      } else if (RegExp(r'gst', caseSensitive: false).hasMatch(l.t)) {
        used.add(l);
      }
      if (c.web.isEmpty && em == null) {
        final w = _webRe.firstMatch(l.t);
        if (w != null) {
          c.web = w.group(0)!.toLowerCase();
          used.add(l);
        }
      }
      final ig = RegExp(r'(instagram\.com/|insta(gram)?\s*[:\-]?\s*@?)([\w.]+)', caseSensitive: false).firstMatch(l.t);
      if (ig != null && c.web.isEmpty) {
        c.web = 'instagram.com/${ig.group(3)}';
        used.add(l);
      }
    }
    if (c.phones.length > 3) c.phones = c.phones.sublist(0, 3);

    // नाम + पद
    for (final l in lines) {
      if (used.contains(l)) continue;
      final m = _roleRe.firstMatch(l.t);
      if (m == null) continue;
      final rest = l.t.replaceAll(_roleRe, '').replaceAll(RegExp(r'[()\[\]:,\-–.]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final r = m.group(0)!.toLowerCase();
      c.role = r.startsWith('prop') || r.contains('owner') || r.contains('प्रो') || r.contains('मालिक')
          ? 'मालिक'
          : r.contains('director') || r.contains('निदेशक') || RegExp(r'm\.?d').hasMatch(r)
              ? 'डायरेक्टर'
              : r.contains('partner')
                  ? 'पार्टनर'
                  : r.contains('manager') || r.contains('प्रबंधक')
                      ? 'मैनेजर'
                      : _title(m.group(0)!);
      if (rest.split(' ').length <= 4 && rest.length >= 3) c.name = _title(rest);
      used.add(l);
      if (c.name.isEmpty) {
        // पद अलग लाइन में — उससे ठीक ऊपर वाली लाइन नाम
        final i = lines.indexOf(l);
        if (i > 0 && !used.contains(lines[i - 1]) && lines[i - 1].t.split(' ').length <= 4) {
          c.name = _title(lines[i - 1].t);
          used.add(lines[i - 1]);
        }
      }
      break;
    }

    // पता
    final addr = <String>[];
    for (final l in lines) {
      if (used.contains(l)) continue;
      if (_addrKw.hasMatch(l.t) || (_pinRe.hasMatch(l.t) && phonesIn(l.t).isEmpty)) {
        addr.add(l.t.replaceAll(RegExp(r'^(add(ress)?|पता)\s*[:\-.]?\s*', caseSensitive: false), ''));
        used.add(l);
        if (addr.length >= 3) break;
      }
    }
    c.addr = addr.join(', ').replaceAll(RegExp(r'\s*,\s*,\s*'), ', ');

    // दुकान: सबसे बड़े अक्षर वाली लाइन (बोर्ड / होर्डिंग पर भी यही)
    final cand = lines.where((l) => !used.contains(l) && !_junkRe.hasMatch(l.t) && l.t.replaceAll(RegExp(r'[^A-Za-z\u0900-\u097F]'), '').length >= 3).toList();
    if (cand.isNotEmpty) {
      cand.sort((x, y) => y.h.compareTo(x.h));
      final top = cand.first;
      var firm = top.t;
      // अगली लाइन भी उतनी ही बड़ी हो तो वो भी नाम का हिस्सा (जैसे "SHARMA" / "TEXTILES")
      final i = lines.indexOf(top);
      if (i + 1 < lines.length) {
        final nx = lines[i + 1];
        if (!used.contains(nx) && nx.h > top.h * 0.82 && !_workRe.hasMatch(nx.t) && phonesIn(nx.t).isEmpty && (firm.length + nx.t.length) < 40) {
          firm = '$firm ${nx.t}';
          used.add(nx);
        }
      }
      c.firm = _title(firm.replaceAll(RegExp(r'^[^A-Za-z\u0900-\u097F]+|[^A-Za-z\u0900-\u097F.)&]+$'), ''));
      used.add(top);
    }

    // काम (एक लाइन)
    for (final l in lines) {
      if (used.contains(l)) continue;
      if (_workRe.hasMatch(l.t)) {
        c.work = l.t.replaceAll(RegExp(r'^(deals in|dealers? in)\s*[:\-]?\s*', caseSensitive: false), '');
        used.add(l);
        break;
      }
    }
    if (c.work.isEmpty && c.firm.isNotEmpty) {
      // दुकान के नाम के ठीक नीचे छोटी लाइन अक्सर काम बताती है
      final fi = lines.indexWhere((l) => c.firm.toLowerCase().contains(l.t.toLowerCase()));
      if (fi >= 0 && fi + 1 < lines.length) {
        final nx = lines[fi + 1];
        if (!used.contains(nx) && !_junkRe.hasMatch(nx.t) && nx.t.length > 6) {
          c.work = nx.t;
          used.add(nx);
        }
      }
    }

    // नाम अभी भी नहीं — 2-3 शब्दों वाली साफ़ लाइन
    if (c.name.isEmpty) {
      for (final l in lines) {
        if (used.contains(l) || _junkRe.hasMatch(l.t)) continue;
        final w = l.t.trim().split(RegExp(r'\s+'));
        if (w.length >= 2 && w.length <= 3 && RegExp(r'^(mr\.?|mrs\.?|ms\.?|dr\.?\s)?[A-Za-z.\s]+$', caseSensitive: false).hasMatch(l.t) || (w.length >= 2 && w.length <= 3 && RegExp(r'^[\u0900-\u097F\s]+$').hasMatch(l.t))) {
          c.name = _title(l.t.replaceAll(RegExp(r'^(mr\.?|mrs\.?|ms\.?)\s*', caseSensitive: false), ''));
          used.add(l);
          break;
        }
      }
    }
    if (c.firm.isEmpty && c.name.isNotEmpty) {
      c.firm = c.name;
      c.name = '';
    }
    c.cat = suggestCat(all);
    return c;
  }
}
