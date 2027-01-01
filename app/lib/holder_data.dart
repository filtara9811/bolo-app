import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as im;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// कार्ड होल्डर का एक कार्ड (विज़िटिंग कार्ड / बिल बुक / बोर्ड से)
class VCard {
  final String id;
  String firm, name, role, work, addr, area, city, pin, gst, email, web, note, cat, src;
  String avatar = ''; // प्रोफ़ाइल फ़ोटो
  List<String> phones;
  Map<String, String> plabels; // नंबर → किसका (जैसे राजेश)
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
      this.area = '',
      this.city = '',
      this.pin = '',
      this.gst = '',
      this.email = '',
      this.web = '',
      this.note = '',
      this.cat = '',
      this.src = 'card',
      List<String>? phones,
      Map<String, String>? plabels,
      List<String>? photos,
      int? t,
      this.fav = false,
      this.check = false})
      : phones = phones ?? [],
        plabels = plabels ?? {},
        photos = photos ?? [],
        t = t ?? DateTime.now().millisecondsSinceEpoch;

  String get title => firm.isNotEmpty ? firm : (name.isNotEmpty ? name : 'बिना नाम');
  String get person => [name, role].where((e) => e.isNotEmpty).join(' · ');
  String get phone => phones.isEmpty ? '' : phones.first;
  String get mobile => phones.firstWhere((p) => p.length == 10 && '6789'.contains(p[0]), orElse: () => '');
  bool get hasPhoto => photos.any((p) => File(p).existsSync());
  List<String> get pics => photos.where((p) => File(p).existsSync()).toList();
  bool get hasAvatar => avatar.isNotEmpty && File(avatar).existsSync();
  String get place => [area, city].where((e) => e.isNotEmpty).join(', ');

  int get filled => [firm, name, addr, gst, email, web, work, city].where((e) => e.isNotEmpty).length + phones.length;

  String get search => [firm, name, addr, area, city, pin, work, gst, email, web, note, ...phones, ...plabels.values].join(' ').toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id, 'f': firm, 'n': name, 'r': role, 'w': work, 'a': addr, 'ar': area, 'ci': city, 'pn': pin, 'g': gst, 'e': email, //
        'wb': web, 'no': note, 'c': cat, 's': src, 'p': phones, 'pl': plabels, 'ph': photos, 't': t, 'fv': fav, 'ck': check, if (avatar.isNotEmpty) 'av': avatar,
      };

  static VCard from(Map m) => VCard(
        '${m['id']}',
        firm: '${m['f'] ?? ''}',
        name: '${m['n'] ?? ''}',
        role: '${m['r'] ?? ''}',
        work: '${m['w'] ?? ''}',
        addr: '${m['a'] ?? ''}',
        area: '${m['ar'] ?? ''}',
        city: '${m['ci'] ?? ''}',
        pin: '${m['pn'] ?? ''}',
        gst: '${m['g'] ?? ''}',
        email: '${m['e'] ?? ''}',
        web: '${m['wb'] ?? ''}',
        note: '${m['no'] ?? ''}',
        cat: '${m['c'] ?? ''}',
        src: '${m['s'] ?? 'card'}',
        phones: [for (final p in (m['p'] as List? ?? [])) '$p'],
        plabels: {for (final e in ((m['pl'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'},
        photos: [for (final p in (m['ph'] as List? ?? [])) '$p'],
        t: (m['t'] as num?)?.toInt(),
        fav: m['fv'] == true,
        check: m['ck'] == true,
      )..avatar = '${m['av'] ?? ''}';

  /// खाली जगहें दूसरे पढ़े हुए से भरें (पीछे की फ़ोटो / फिर से पढ़ें)
  void fillFrom(VCard o) {
    if (firm.isEmpty) firm = o.firm;
    if (name.isEmpty) name = o.name;
    if (role.isEmpty) role = o.role;
    if (work.isEmpty) work = o.work;
    if (addr.isEmpty) addr = o.addr;
    if (area.isEmpty) area = o.area;
    if (city.isEmpty) city = o.city;
    if (pin.isEmpty) pin = o.pin;
    if (gst.isEmpty) gst = o.gst;
    if (email.isEmpty) email = o.email;
    if (web.isEmpty) web = o.web;
    if (cat.isEmpty) cat = o.cat;
    for (final p in o.phones) {
      if (!phones.contains(p)) phones.add(p);
    }
    o.plabels.forEach((k, v) => plabels.putIfAbsent(k, () => v));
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
  ('jewel', 'ज्वेलरी', '💍'),
  ('pack', 'पैकिंग', '📦'),
  ('other', 'अन्य', '📁'),
];

/// सारे कार्ड एक फ़ाइल में — जितने चाहें (हज़ारों भी)
class Holder {
  List<VCard> cards = [];
  List<(String, String, String)> cats = [...kHolderCats];

  static Future<File> _file() async => File('${(await getApplicationDocumentsDirectory()).path}/holder.json');

  static Future<Holder> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final h = Holder();
    try {
      final f = await _file();
      if (await f.exists()) {
        h.cards = [for (final m in (jsonDecode(await f.readAsString()) as List)) VCard.from(m as Map)];
      } else {
        // पुराना तरीका → फ़ाइल में
        h.cards = [for (final m in (jsonDecode(p.getString('holderCards') ?? '[]') as List)) VCard.from(m as Map)];
        if (h.cards.isNotEmpty) await h.save();
      }
    } catch (_) {}
    try {
      final c2 = p.getString('holderCats2');
      if (c2 != null) {
        h.cats = [for (final m in (jsonDecode(c2) as List)) ('${m['id']}', '${m['n']}', '${m['e'] ?? '📂'}')];
      } else
      for (final m in (jsonDecode(p.getString('holderCats') ?? '[]') as List)) {
        final id = '${m['id']}';
        if (!h.cats.any((c) => c.$1 == id)) h.cats.insert(h.cats.length - 1, (id, '${m['n']}', '${m['e'] ?? '📂'}'));
      }
    } catch (_) {}
    return h;
  }

  Future<void> save() async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(cards.map((c) => c.toJson()).toList()));
    await tmp.rename(f.path);
    final p = await SharedPreferences.getInstance();
    await p.remove('holderCards');
    final mine = cats.where((c) => !kHolderCats.any((k) => k.$1 == c.$1)).map((c) => {'id': c.$1, 'n': c.$2, 'e': c.$3}).toList();
    await p.setString('holderCats', jsonEncode(mine));
    await p.setString('holderCats2', jsonEncode([for (final c in cats) {'id': c.$1, 'n': c.$2, 'e': c.$3}]));
  }

  (String, String, String) cat(String id) => cats.firstWhere((c) => c.$1 == id, orElse: () => ('', 'बिना कैटेगरी', '🗂️'));
  int count(String id) => cards.where((c) => c.cat == id).length;

  /// शहर → गिनती (ज़्यादा वाले पहले)
  List<(String, int)> get cities {
    final m = <String, int>{};
    for (final c in cards) {
      if (c.city.isNotEmpty) m[c.city] = (m[c.city] ?? 0) + 1;
    }
    return m.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// वही नंबर / GST पहले से?
  VCard? same(VCard n) {
    for (final c in cards) {
      if (c.id == n.id) continue;
      if (n.phones.any((p) => p.length >= 10 && c.phones.contains(p))) return c;
      if (n.gst.isNotEmpty && n.gst == c.gst) return c;
    }
    return null;
  }
}

// ═════════════ शहर पहचानना ═════════════
const _cityAlias = <String, String>{
  'new delhi': 'दिल्ली', 'delhi': 'दिल्ली', 'दिल्ली': 'दिल्ली', 'नई दिल्ली': 'दिल्ली',
  'mumbai': 'मुंबई', 'bombay': 'मुंबई', 'मुंबई': 'मुंबई', 'thane': 'ठाणे', 'navi mumbai': 'नवी मुंबई', 'bhiwandi': 'भिवंडी',
  'kolkata': 'कोलकाता', 'calcutta': 'कोलकाता', 'कोलकाता': 'कोलकाता', 'howrah': 'हावड़ा',
  'chennai': 'चेन्नई', 'madras': 'चेन्नई', 'bengaluru': 'बेंगलुरु', 'bangalore': 'बेंगलुरु', 'hyderabad': 'हैदराबाद', 'secunderabad': 'हैदराबाद',
  'ahmedabad': 'अहमदाबाद', 'अहमदाबाद': 'अहमदाबाद', 'surat': 'सूरत', 'सूरत': 'सूरत', 'vadodara': 'वडोदरा', 'baroda': 'वडोदरा', 'rajkot': 'राजकोट',
  'pune': 'पुणे', 'पुणे': 'पुणे', 'nagpur': 'नागपुर', 'nashik': 'नासिक', 'aurangabad': 'औरंगाबाद', 'kolhapur': 'कोल्हापुर', 'solapur': 'सोलापुर',
  'jaipur': 'जयपुर', 'जयपुर': 'जयपुर', 'jodhpur': 'जोधपुर', 'udaipur': 'उदयपुर', 'kota': 'कोटा', 'ajmer': 'अजमेर', 'bikaner': 'बीकानेर', 'alwar': 'अलवर', 'bhilwara': 'भीलवाड़ा',
  'lucknow': 'लखनऊ', 'लखनऊ': 'लखनऊ', 'kanpur': 'कानपुर', 'कानपुर': 'कानपुर', 'agra': 'आगरा', 'आगरा': 'आगरा', 'meerut': 'मेरठ', 'मेरठ': 'मेरठ',
  'varanasi': 'वाराणसी', 'banaras': 'वाराणसी', 'वाराणसी': 'वाराणसी', 'allahabad': 'प्रयागराज', 'prayagraj': 'प्रयागराज', 'gorakhpur': 'गोरखपुर',
  'noida': 'नोएडा', 'नोएडा': 'नोएडा', 'greater noida': 'नोएडा', 'ghaziabad': 'गाज़ियाबाद', 'गाजियाबाद': 'गाज़ियाबाद', 'गाज़ियाबाद': 'गाज़ियाबाद',
  'gurugram': 'गुरुग्राम', 'gurgaon': 'गुरुग्राम', 'गुड़गांव': 'गुरुग्राम', 'faridabad': 'फरीदाबाद', 'फरीदाबाद': 'फरीदाबाद',
  'sonipat': 'सोनीपत', 'panipat': 'पानीपत', 'पानीपत': 'पानीपत', 'rohtak': 'रोहतक', 'karnal': 'करनाल', 'ambala': 'अंबाला', 'hisar': 'हिसार',
  'chandigarh': 'चंडीगढ़', 'चंडीगढ़': 'चंडीगढ़', 'mohali': 'मोहाली', 'ludhiana': 'लुधियाना', 'लुधियाना': 'लुधियाना', 'amritsar': 'अमृतसर', 'jalandhar': 'जालंधर', 'patiala': 'पटियाला',
  'dehradun': 'देहरादून', 'देहरादून': 'देहरादून', 'haridwar': 'हरिद्वार', 'moradabad': 'मुरादाबाद', 'bareilly': 'बरेली', 'aligarh': 'अलीगढ़', 'mathura': 'मथुरा',
  'saharanpur': 'सहारनपुर', 'muzaffarnagar': 'मुज़फ़्फ़रनगर', 'hapur': 'हापुड़', 'bulandshahr': 'बुलंदशहर', 'rampur': 'रामपुर', 'jhansi': 'झांसी',
  'patna': 'पटना', 'पटना': 'पटना', 'ranchi': 'रांची', 'jamshedpur': 'जमशेदपुर', 'dhanbad': 'धनबाद', 'bhubaneswar': 'भुवनेश्वर', 'cuttack': 'कटक',
  'guwahati': 'गुवाहाटी', 'siliguri': 'सिलीगुड़ी', 'raipur': 'रायपुर', 'bhopal': 'भोपाल', 'भोपाल': 'भोपाल', 'indore': 'इंदौर', 'इंदौर': 'इंदौर',
  'jabalpur': 'जबलपुर', 'gwalior': 'ग्वालियर', 'ujjain': 'उज्जैन', 'goa': 'गोवा', 'panaji': 'गोवा', 'mysuru': 'मैसूर', 'mysore': 'मैसूर',
  'mangaluru': 'मंगलुरु', 'mangalore': 'मंगलुरु', 'hubli': 'हुबली', 'coimbatore': 'कोयंबटूर', 'madurai': 'मदुरै', 'tiruppur': 'तिरुपुर', 'erode': 'इरोड', 'salem': 'सेलम',
  'kochi': 'कोच्चि', 'cochin': 'कोच्चि', 'trivandrum': 'तिरुवनंतपुरम', 'thiruvananthapuram': 'तिरुवनंतपुरम', 'calicut': 'कोझिकोड', 'kozhikode': 'कोझिकोड',
  'visakhapatnam': 'विशाखापत्तनम', 'vizag': 'विशाखापत्तनम', 'vijayawada': 'विजयवाड़ा', 'guntur': 'गुंटूर', 'srinagar': 'श्रीनगर', 'jammu': 'जम्मू', 'shimla': 'शिमला',
};

/// दिल्ली के बाज़ार → इलाका
const _delhiArea = <String, String>{
  'sadar bazar': 'सदर बाज़ार', 'sadar bazaar': 'सदर बाज़ार', 'सदर बाज़ार': 'सदर बाज़ार', 'सदर बाजार': 'सदर बाज़ार',
  'chandni chowk': 'चांदनी चौक', 'चांदनी चौक': 'चांदनी चौक', 'karol bagh': 'करोल बाग', 'gandhi nagar': 'गांधी नगर', 'lajpat nagar': 'लाजपत नगर',
  'shahdara': 'शाहदरा', 'rohini': 'रोहिणी', 'okhla': 'ओखला', 'nehru place': 'नेहरू प्लेस', 'chawri bazar': 'चावड़ी बाज़ार', 'khari baoli': 'खारी बावली',
  'kashmere gate': 'कश्मीरी गेट', 'kashmiri gate': 'कश्मीरी गेट', 'paharganj': 'पहाड़गंज', 'janakpuri': 'जनकपुरी', 'dwarka': 'द्वारका', 'laxmi nagar': 'लक्ष्मी नगर',
  'seelampur': 'सीलमपुर', 'mundka': 'मुंडका', 'narela': 'नरेला', 'bawana': 'बवाना', 'wazirpur': 'वज़ीरपुर', 'naraina': 'नारायणा', 'mayapuri': 'मायापुरी',
  'kirti nagar': 'कीर्ति नगर', 'tank road': 'टैंक रोड', 'daryaganj': 'दरियागंज', 'bhagirath palace': 'भागीरथ पैलेस', 'nai sarak': 'नई सड़क',
  'azad market': 'आज़ाद मार्केट', 'tilak nagar': 'तिलक नगर', 'patel nagar': 'पटेल नगर', 'mangolpuri': 'मंगोलपुरी', 'badarpur': 'बदरपुर', 'jama masjid': 'जामा मस्जिद',
};

const _pinCity = <String, String>{
  '110': 'दिल्ली', '400': 'मुंबई', '401': 'ठाणे', '700': 'कोलकाता', '600': 'चेन्नई', '560': 'बेंगलुरु', '500': 'हैदराबाद', '380': 'अहमदाबाद',
  '395': 'सूरत', '390': 'वडोदरा', '411': 'पुणे', '440': 'नागपुर', '302': 'जयपुर', '226': 'लखनऊ', '208': 'कानपुर', '282': 'आगरा', '250': 'मेरठ',
  '221': 'वाराणसी', '122': 'गुरुग्राम', '121': 'फरीदाबाद', '452': 'इंदौर', '462': 'भोपाल', '800': 'पटना', '141': 'लुधियाना', '143': 'अमृतसर',
  '160': 'चंडीगढ़', '248': 'देहरादून', '132': 'पानीपत', '131': 'सोनीपत', '124': 'रोहतक', '244': 'मुरादाबाद', '243': 'बरेली', '202': 'अलीगढ़',
};

(String, String) findPlace(String text, String pin) {
  final s = ' ${text.toLowerCase()} ';
  var area = '', city = '';
  for (final e in _delhiArea.entries) {
    if (s.contains(e.key)) {
      area = e.value;
      city = 'दिल्ली';
      break;
    }
  }
  if (city.isEmpty) {
    final keys = _cityAlias.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      if (RegExp('(^|[^a-z])${RegExp.escape(k)}([^a-z]|\$)').hasMatch(s)) {
        city = _cityAlias[k]!;
        break;
      }
    }
  }
  if (pin.length == 6 && city.isEmpty) {
    city = pin.startsWith('2013') ? 'नोएडा' : (_pinCity[pin.substring(0, 3)] ?? (pin.startsWith('201') ? 'गाज़ियाबाद' : ''));
  }
  return (area, city);
}

// ═════════════ फ़ोटो से पढ़ना (फ़ोन में ही, बिना इंटरनेट) ═════════════
class OLn {
  String t;
  final double h, top, left;
  OLn(this.t, this.h, this.top, this.left);
}

/// तेज़ रोशनी / चमकदार कार्ड के लिए: सलेटी + तेज़ कॉन्ट्रास्ट वाली कॉपी
String _enhance(List a) {
  var i = im.decodeImage(File(a[0] as String).readAsBytesSync())!;
  i = im.bakeOrientation(i);
  if (i.width > 2200) i = im.copyResize(i, width: 2200);
  i = im.grayscale(i);
  i = im.adjustColor(i, contrast: 1.6, brightness: 1.05);
  File(a[1] as String).writeAsBytesSync(im.encodeJpg(i, quality: 92));
  return a[1] as String;
}

class CardOcr {
  static TextRecognizer? _lat, _dev, _live;
  static TextRecognizer get live => _live ??= TextRecognizer(script: TextRecognitionScript.latin);

  static Future<List<OLn>> _lines(String path) async {
    _lat ??= TextRecognizer(script: TextRecognitionScript.latin);
    final img = InputImage.fromFilePath(path);
    final lines = <OLn>[];
    final a = await _lat!.processImage(img);
    for (final b in a.blocks) {
      for (final l in b.lines) {
        final t = l.text.trim();
        if (t.isEmpty) continue;
        final ascii = t.runes.where((r) => r < 128).length;
        if (ascii / t.runes.length < 0.75) continue;
        lines.add(OLn(t, l.boundingBox.height, l.boundingBox.top, l.boundingBox.left));
      }
    }
    try {
      _dev ??= TextRecognizer(script: TextRecognitionScript.devanagiri);
      final d = await _dev!.processImage(img);
      for (final b in d.blocks) {
        for (final l in b.lines) {
          final t = l.text.trim();
          if (!RegExp(r'[\u0900-\u097F]{2}').hasMatch(t)) continue;
          lines.add(OLn(t, l.boundingBox.height, l.boundingBox.top, l.boundingBox.left));
        }
      }
    } catch (_) {}
    return lines;
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F]'), '');

  /// पढ़ें — कम मिला तो तेज़ कॉन्ट्रास्ट वाली कॉपी भी पढ़ें और मिलाएँ
  static Future<VCard> read(String path, {String src = 'card'}) async {
    final lines = await _lines(path);
    var c = parse([...lines], src: src);
    if (c.phones.isEmpty || c.firm.isEmpty || c.filled < 4) {
      try {
        final tmp = '${(await getTemporaryDirectory()).path}/ocr_enh_${DateTime.now().microsecondsSinceEpoch}.jpg';
        await compute(_enhance, [path, tmp]);
        final more = await _lines(tmp);
        final have = lines.map((l) => _norm(l.t)).toList();
        final merged = [...lines];
        for (final l in more) {
          final n = _norm(l.t);
          if (n.length < 2) continue;
          if (have.any((h) => h.contains(n))) continue;
          merged.add(l);
        }
        final c2 = parse(merged, src: src);
        if (c2.filled >= c.filled) c = c2;
        try {
          File(tmp).deleteSync();
        } catch (_) {}
      } catch (_) {}
    }
    return c;
  }

  /// तेज़ जाँच (अपने आप फ़ोटो के लिए): फ़्रेम में कार्ड जैसा कुछ है?
  static bool looksReady(RecognizedText r, String src) {
    final lines = r.blocks.expand((b) => b.lines).toList();
    if (src == 'board') return lines.length >= 2 && lines.any((l) => l.text.replaceAll(RegExp(r'[^A-Za-z]'), '').length >= 5);
    if (lines.length < 3) return false;
    return phonesIn(r.text).isNotEmpty;
  }

  static final _emailRe = RegExp(r'[\w.+\-]+@[\w\-]+(\.[\w\-]+)+');
  static final _webRe = RegExp(r'((https?://)?(www\.)?[\w\-]+\.(com|in|net|org|co\.in|shop|store|biz|info)(/[\w\-./]*)?)', caseSensitive: false);
  static final _gstRe = RegExp(r'\d{2}[A-Z]{5}\d{4}[A-Z][0-9A-Z]Z[0-9A-Z]');
  static final _pinRe = RegExp(r'(?<!\d)([1-9]\d{2})\s?(\d{3})(?!\d)');
  static final _addrKw = RegExp(
      r'(road|rd\b|street|st\.|gali|galli|lane|market|mkt|bazar|bazaar|nagar|marg|chowk|colony|sector|plot|shop\s?no|flat|floor|near|opp|behind|block|phase|industrial|complex|tower|plaza|house no|h\.?\s?no|katra|kucha|mandi|ganj|vihar|enclave|extn|delhi|mumbai|kolkata|india|pin|बाज़ार|बाजार|नगर|गली|रोड|मार्ग|मार्केट|चौक|दिल्ली|कॉलोनी|मोहल्ला|दुकान नं|कटरा|मंडी)',
      caseSensitive: false);
  static final _roleRe = RegExp(
      r'\b(prop\.?|proprietor|propriter|proprieter|director|managing director|manager|owner|partner|ceo|founder|sales|marketing|executive|मालिक|प्रो\.|प्रोपराइटर|प्रबंधक|निदेशक)(?![a-z])',
      caseSensitive: false);
  static final _workRe = RegExp(
      r'(dealer|dealers|deals in|wholesale|wholesaler|retail|manufacturer|mfg|mfrs|supplier|suppliers|stockist|distributor|all kinds|specialist|importer|exporter|services|repair|speciali|थोक|फुटकर|विक्रेता|निर्माता|डीलर|सप्लायर|सभी प्रकार)',
      caseSensitive: false);
  static final _firmKw = RegExp(
      r'(textile|traders|trading|enterprise|& ?sons|\bco\b\.?|company|pvt|ltd|llp|store|stores|emporium|agency|agencies|industries|house|centre|center|mart|collection|fashion|garments|creation|impex|overseas|brothers|bros|corporation|associates|international|exports|hosiery|jewellers|sweets|printers|transport|roadlines|electricals|hardware|medical|kirana|भंडार|स्टोर|एंड संस|ट्रेडर्स|टेक्सटाइल|फैशन|ज्वेलर्स|मिष्ठान)',
      caseSensitive: false);
  static final _junkRe = RegExp(
      r'(tax invoice|invoice|estimate|cash memo|challan|receipt|bill no|subject to|jurisdiction|e\.?\s?&\s?o\.?e|thank|original|duplicate|serial|\bdate\b|s\.?\s?no|qty|rate|amount|total|particulars|बिल|रसीद|दिनांक|श्री गणेश|ॐ)',
      caseSensitive: false);
  static final _labelRe = RegExp(r'\b(mob(ile)?|ph(one)?|tel|cell|off(ice)?|res|whats\s?app|wa|contact|call|mo)\b\.?', caseSensitive: false);

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// एक लाइन से सारे नंबर — "98110 45522 / 93124-88001, 011-23612345" → 3 नंबर
  static List<String> phonesIn(String s) {
    // नंबर जैसे हिस्सों में OCR की गलतियाँ ठीक: O→0, l/I→1, S→5, B→8
    s = s.replaceAllMapped(RegExp(r'[0-9OoIlSBZ|\s\-.()+]{8,}'), (m) {
      final t = m[0]!;
      if (t.replaceAll(RegExp(r'\D'), '').length < 6) return t;
      return t.replaceAll(RegExp('[Oo]'), '0').replaceAll(RegExp('[Il|]'), '1').replaceAll('S', '5').replaceAll('B', '8').replaceAll('Z', '2');
    });
    final out = <String>[];
    void add(String p) {
      if (!out.contains(p)) out.add(p);
    }

    final hasLand = RegExp(r'\b(ph|tel|off|landline)|फ़ोन|फोन', caseSensitive: false).hasMatch(s);
    for (final chunk in s.split(RegExp(r'[,/;:|&]|[A-Za-z\u0900-\u097F]+'))) {
      final d = _digits(chunk);
      if (d.length == 8 && hasLand && '234567'.contains(d[0])) {
        add(d);
        continue;
      }
      var i = 0;
      while (d.length - i >= 10) {
        final r = d.substring(i);
        if (r.startsWith('91') && r.length >= 12 && '6789'.contains(r[2])) {
          add(r.substring(2, 12));
          i += 12;
        } else if (r.startsWith('0') && r.length >= 11 && '6789'.contains(r[1])) {
          add(r.substring(1, 11));
          i += 11;
        } else if (r.startsWith('0') && r.length >= 11) {
          add(r.substring(0, 11));
          i += 11;
        } else if ('6789'.contains(r[0])) {
          add(r.substring(0, 10));
          i += 10;
        } else {
          i++;
        }
      }
    }
    return out;
  }

  static String _title(String s) {
    final letters = s.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.length < 3 || letters != letters.toUpperCase()) return s;
    return s
        .split(' ')
        .map((w) => w.length <= 2 && RegExp(r'^[A-Z&]{1,2}$').hasMatch(w) && !['MR', 'DR'].contains(w) ? w : (w.isEmpty ? w : w[0] + w.substring(1).toLowerCase()))
        .join(' ');
  }

  static String suggestCat(String all) {
    final s = all.toLowerCase();
    bool has(String re) => RegExp(re, caseSensitive: false).hasMatch(s);
    if (has(r'textile|fabric|saree|sari|suit|lehenga|garment|cloth|hosiery|shirting|suiting|dress|boutique|kurti|denim|readymade|कपड़|साड़ी|सूट|वस्त्र|लहंगा')) return 'cloth';
    if (has(r'transport|logistic|cargo|courier|roadlines|movers|packers|carrier|tempo|truck|ट्रांसपोर्ट')) return 'trans';
    if (has(r'jewel|gold|silver|diamond|ornament|ज्वेल|सोना|चांदी|आभूषण')) return 'jewel';
    if (has(r'packing|packaging|carton|corrugated|poly bag|polythene|पैकिंग')) return 'pack';
    if (has(r'print|offset|flex|graphics|visiting card|stationer|प्रिंट|छपाई')) return 'print';
    if (has(r'kirana|grocery|general store|provision|departmental|dry fruit|मसाले|किराना|जनरल स्टोर')) return 'kirana';
    if (has(r'electrician|plumber|carpenter|mistri|painter|tailor|welding|repair|mechanic|ac service|मिस्त्री|कारीगर|दर्जी|टेलर')) return 'karigar';
    if (has(r'electronic|mobile|computer|laptop|cctv|led|electrical|इलेक्ट्रॉनिक|मोबाइल')) return 'elec';
    if (has(r'restaurant|sweets|caterer|catering|dhaba|bakery|cafe|food|mithai|मिठाई|भोजन|रेस्टोरेंट|मिष्ठान')) return 'food';
    if (has(r'medical|pharma|chemist|clinic|hospital|doctor|dr\.|diagnostic|दवा|मेडिकल|डॉक्टर')) return 'med';
    if (has(r'hardware|paint|sanitary|tiles|marble|plywood|steel|pipe|हार्डवेयर')) return 'hard';
    return '';
  }

  static String _cleanLine(String t) => t
      .replaceAll(RegExp(r'\s*@\s*'), '@')
      .replaceAllMapped(RegExp(r'\.\s+(com|in|net|org|co)\b', caseSensitive: false), (m) => '.${m[1]}')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _personName(String raw) {
    var t = raw.replaceAll(_labelRe, ' ').replaceAll(RegExp(r'[^A-Za-z\u0900-\u097F.\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAll(RegExp(r'^(mr\.?|mrs\.?|ms\.?|shri|sh\.?|श्री)\s*', caseSensitive: false), '').trim();
    final w = t.split(' ').where((e) => e.replaceAll('.', '').length > 1).toList();
    if (w.isEmpty || w.length > 4) return '';
    final j = w.join(' ');
    if (_firmKw.hasMatch(j) || _addrKw.hasMatch(j) || _roleRe.hasMatch(j) || _junkRe.hasMatch(j)) return '';
    return _title(j);
  }

  static VCard parse(List<OLn> lines, {String src = 'card'}) {
    for (final l in lines) {
      l.t = _cleanLine(l.t);
    }
    lines = lines.where((l) => l.t.isNotEmpty).toList()..sort((x, y) => x.top.compareTo(y.top));
    final c = VCard(DateTime.now().microsecondsSinceEpoch.toString(), src: src);
    final all = lines.map((l) => l.t).join('\n');
    final used = <OLn>{};
    final maxTop = lines.isEmpty ? 1.0 : lines.map((l) => l.top).reduce((a, b) => a > b ? a : b) + 1;

    // ── 1. नंबर (हर लाइन से 2-3 भी), और नंबर के साथ लिखा नाम
    for (final l in lines) {
      final ps = phonesIn(l.t);
      if (ps.isEmpty) continue;
      for (final p in ps) {
        if (!c.phones.contains(p) && c.phones.length < 5) c.phones.add(p);
      }
      final before = l.t.split(RegExp(r'[+\d(]')).first;
      final who = _personName(before);
      if (who.isNotEmpty) {
        for (final p in ps) {
          c.plabels[p] = who;
        }
        if (c.name.isEmpty) c.name = who;
      }
      final letters = l.t.replaceAll(_labelRe, '').replaceAll(RegExp(r'[^A-Za-z\u0900-\u097F]'), '').length;
      if (letters <= 14 || who.isNotEmpty) used.add(l);
    }

    // ── 2. ईमेल, वेबसाइट, GST, पिन
    for (final l in lines) {
      final em = _emailRe.firstMatch(l.t);
      if (em != null && c.email.isEmpty) {
        c.email = em.group(0)!.toLowerCase();
        used.add(l);
      }
      final g = _gstRe.firstMatch(l.t.toUpperCase().replaceAll(' ', ''));
      if (g != null && c.gst.isEmpty) {
        c.gst = g.group(0)!;
        used.add(l);
      } else if (RegExp(r'gst|tin\b', caseSensitive: false).hasMatch(l.t) && l.t.length < 40) {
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
      if (c.pin.isEmpty && phonesIn(l.t).isEmpty) {
        final pm = _pinRe.firstMatch(l.t);
        if (pm != null && (RegExp(r'pin|-|,', caseSensitive: false).hasMatch(l.t) || _addrKw.hasMatch(l.t))) c.pin = '${pm[1]}${pm[2]}';
      }
    }

    // ── 3. नाम + पद
    for (final l in lines) {
      final m = _roleRe.firstMatch(l.t);
      if (m == null) continue;
      final r = m.group(0)!.toLowerCase();
      c.role = r.startsWith('prop') || r.contains('owner') || r.contains('प्रो') || r.contains('मालिक')
          ? 'मालिक'
          : r.contains('director') || r.contains('निदेशक')
              ? 'डायरेक्टर'
              : r.contains('partner')
                  ? 'पार्टनर'
                  : r.contains('manager') || r.contains('प्रबंधक')
                      ? 'मैनेजर'
                      : _title(m.group(0)!);
      final rest = _personName(l.t.replaceAll(_roleRe, ' ').split(RegExp(r'[+\d]')).first);
      if (rest.isNotEmpty) {
        c.name = rest;
      } else {
        final i = lines.indexOf(l);
        if (i > 0 && !used.contains(lines[i - 1])) {
          final n = _personName(lines[i - 1].t);
          if (n.isNotEmpty) {
            c.name = n;
            used.add(lines[i - 1]);
          }
        }
      }
      used.add(l);
      break;
    }

    // ── 4. पता (3 लाइन तक) + शहर / इलाका
    final addr = <String>[];
    for (final l in lines) {
      if (used.contains(l) && phonesIn(l.t).isEmpty) continue;
      if (_firmKw.hasMatch(l.t) && !_addrKw.hasMatch(l.t)) continue;
      if (_addrKw.hasMatch(l.t) || (c.pin.isNotEmpty && l.t.contains(c.pin.substring(0, 3)))) {
        var t = l.t.replaceAll(RegExp(r'^(add(ress)?|regd?\.?\s*off(ice)?|पता)\s*[:\-.]?\s*', caseSensitive: false), '');
        t = t.replaceAll(RegExp(r'(\+?91[\s\-]?)?\d[\d\s\-]{8,}\d'), '');
        t = t.replaceAll(_labelRe, '').replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[,\-:\s]+|[,\-:\s]+$'), '');
        if (t.length >= 4) addr.add(t);
        used.add(l);
        if (addr.length >= 3) break;
      }
    }
    c.addr = addr.join(', ').replaceAll(RegExp(r'\s*,\s*(,\s*)+'), ', ');
    final pl = findPlace('$all ${c.addr}', c.pin);
    c.area = pl.$1;
    c.city = pl.$2;

    // ── 5. दुकान: बड़े अक्षर + "Traders / Textiles / & Sons" जैसे शब्द
    final cand = lines.where((l) => !used.contains(l) && !_junkRe.hasMatch(l.t) && l.t.replaceAll(RegExp(r'[^A-Za-z\u0900-\u097F]'), '').length >= 3).toList();
    if (cand.isNotEmpty) {
      double score(OLn l) {
        var s = l.h;
        if (_firmKw.hasMatch(l.t)) s *= 1.7;
        if (_workRe.hasMatch(l.t) && !_firmKw.hasMatch(l.t)) s *= 0.55;
        if (l.t.split(' ').length > 6) s *= 0.5;
        final letters = l.t.replaceAll(RegExp(r'[^A-Za-z]'), '');
        if (letters.length > 3 && letters == letters.toUpperCase()) s *= 1.15;
        if (l.top < maxTop * 0.45) s *= 1.12;
        return s;
      }

      cand.sort((x, y) => score(y).compareTo(score(x)));
      final top = cand.first;
      var firm = top.t;
      final i = lines.indexOf(top);
      if (i + 1 < lines.length) {
        final nx = lines[i + 1];
        if (!used.contains(nx) && nx.h > top.h * 0.8 && !_workRe.hasMatch(nx.t) && phonesIn(nx.t).isEmpty && !_addrKw.hasMatch(nx.t) && (firm.length + nx.t.length) < 40) {
          firm = '$firm ${nx.t}';
          used.add(nx);
        }
      }
      c.firm = _title(firm.replaceAll(RegExp(r'^m/s\.?\s*', caseSensitive: false), '').replaceAll(RegExp(r'^[^A-Za-z\u0900-\u097F]+|[^A-Za-z\u0900-\u097F.)&]+$'), ''));
      used.add(top);
    }

    // ── 6. काम (एक लाइन)
    for (final l in lines) {
      if (used.contains(l)) continue;
      if (_workRe.hasMatch(l.t)) {
        c.work = l.t.replaceAll(RegExp(r'^(deals in|dealers? in|specialist in)\s*[:\-]?\s*', caseSensitive: false), '');
        used.add(l);
        break;
      }
    }
    if (c.work.isEmpty && c.firm.isNotEmpty) {
      final fi = lines.indexWhere((l) => c.firm.toLowerCase().contains(l.t.toLowerCase()));
      if (fi >= 0 && fi + 1 < lines.length) {
        final nx = lines[fi + 1];
        if (!used.contains(nx) && !_junkRe.hasMatch(nx.t) && nx.t.length > 6 && phonesIn(nx.t).isEmpty) {
          c.work = nx.t;
          used.add(nx);
        }
      }
    }

    // ── 7. नाम अभी भी नहीं — 2-3 शब्दों वाली साफ़ लाइन
    if (c.name.isEmpty) {
      for (final l in lines) {
        if (used.contains(l) || _junkRe.hasMatch(l.t)) continue;
        final w = l.t.trim().split(RegExp(r'\s+'));
        if (w.length < 2 || w.length > 3) continue;
        final n = _personName(l.t);
        if (n.isNotEmpty) {
          c.name = n;
          used.add(l);
          break;
        }
      }
    }
    if (c.firm.isEmpty && c.name.isNotEmpty) {
      c.firm = c.name;
      c.name = '';
    }
    if (c.firm.toLowerCase() == c.name.toLowerCase()) c.name = '';
    c.cat = suggestCat(all);
    return c;
  }
}
