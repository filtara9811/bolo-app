import 'dart:io';
import 'dart:math' as math;
import 'package:android_intent_plus/android_intent.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:excel/excel.dart' as xl;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'card.dart';
import 'khata_data.dart';
import 'holder_data.dart';
import 'holder_views.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'sheet.dart';
import 'theme.dart';

const _srcs = [('card', 'विज़िटिंग कार्ड'), ('bill', 'बिल बुक'), ('board', 'बोर्ड / होर्डिंग')];
const _srcName = {'card': 'विज़िटिंग कार्ड से', 'bill': 'बिल बुक से', 'board': 'बोर्ड / होर्डिंग से', 'hand': 'हाथ से लिखा'};
const _waG = Color(0xFF1D3B2C), _waF = Color(0xFFBFE8CF);
const _sortName = {'new': 'नए पहले', 'old': 'पुराने पहले', 'az': 'नाम A→Z', 'city': 'शहर के हिसाब से'};

CardLook _look(VCard c) => kLooks[const [0, 2, 4, 3, 1][c.id.codeUnits.fold(0, (a, b) => a + b) % 5]];

String _fmtPhone(String p) => p.length == 10 ? '+91 ${p.substring(0, 5)} ${p.substring(5)}' : p;
String _d(int ms) {
  const m = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.day} ${m[t.month - 1]} ${t.year}';
}

// ───── छोटे काम: कॉल, WhatsApp, नक्शा ─────
Future<void> callTo(String p) async {
  try {
    await AndroidIntent(action: 'android.intent.action.DIAL', data: 'tel:$p').launch();
  } catch (_) {}
}

Future<void> waTo(VCard c) async {
  final p = c.mobile.isNotEmpty ? c.mobile : c.phone;
  if (p.isEmpty) return;
  await launchUrl(Uri.parse('https://wa.me/${p.length == 10 ? '91$p' : p}'), mode: LaunchMode.externalApplication);
}

Future<void> mapTo(VCard c) async {
  final q = [c.firm, c.addr, if (!c.addr.contains(c.city)) c.city].where((e) => e.isNotEmpty).join(', ');
  if (q.isEmpty) return;
  await launchUrl(Uri.parse('geo:0,0?q=${Uri.encodeComponent(q)}'), mode: LaunchMode.externalApplication);
}

Future<void> saveContact(VCard c) async {
  try {
    await AndroidIntent(
      action: 'android.intent.action.INSERT',
      type: 'vnd.android.cursor.dir/contact',
      arguments: {
        'name': c.name.isNotEmpty ? '${c.name} (${c.firm})' : c.firm,
        if (c.phones.isNotEmpty) 'phone': c.phones[0],
        if (c.phones.length > 1) 'secondary_phone': c.phones[1],
        if (c.email.isNotEmpty) 'email': c.email,
        if (c.firm.isNotEmpty) 'company': c.firm,
        if (c.addr.isNotEmpty) 'postal': c.addr,
        if (c.role.isNotEmpty) 'job_title': c.role,
      },
    ).launch();
  } catch (_) {}
}

Future<void> shareCard(VCard c) async {
  final t = [
    c.firm,
    if (c.person.isNotEmpty) c.person,
    for (final p in c.phones) '📞 ${_fmtPhone(p)}',
    if (c.addr.isNotEmpty) '📍 ${c.addr}',
    if (c.gst.isNotEmpty) 'GST: ${c.gst}',
    if (c.email.isNotEmpty) '✉ ${c.email}',
    if (c.web.isNotEmpty) '🌐 ${c.web}',
  ].join('\n');
  final ph = c.photos.where((p) => File(p).existsSync()).take(1).map((p) => XFile(p)).toList();
  if (ph.isEmpty) {
    await Share.share(t);
  } else {
    await Share.shareXFiles(ph, text: t);
  }
}

/// कैमरा या गैलरी से एक फ़ोटो → रखी हुई फ़ाइल
Future<String?> pickPhoto(BuildContext context, {bool square = false}) async {
  final src = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: B.panel,
    builder: (s) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: Icon(Icons.photo_camera_outlined, color: B.gold2), title: Text('कैमरे से', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.camera)),
        ListTile(leading: Icon(Icons.photo_library_outlined, color: B.gold2), title: Text('गैलरी से', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, ImageSource.gallery)),
      ]),
    ),
  );
  if (src == null) return null;
  final x = await ImagePicker().pickImage(source: src, imageQuality: 90, maxWidth: square ? 600 : 1800, maxHeight: square ? 600 : 1800);
  if (x == null) return null;
  return _keepPhoto(x.path);
}

/// फ़ोटो छोटी करके रखें (और चाहें तो फ्रेम के हिस्से को काटें)
Future<String> _keepPhoto(String src, {List<double>? crop}) async {
  final dir = await getApplicationDocumentsDirectory();
  final out = '${dir.path}/hc_${DateTime.now().microsecondsSinceEpoch}.jpg';
  try {
    return await compute(_shrink, [src, out, ...?crop]);
  } catch (_) {
    await File(src).copy(out);
    return out;
  }
}

String _shrink(List a) {
  var i = im.decodeImage(File(a[0] as String).readAsBytesSync())!;
  i = im.bakeOrientation(i);
  if (a.length >= 6) {
    final x = ((a[2] as double) * i.width).round().clamp(0, i.width - 10);
    final y = ((a[3] as double) * i.height).round().clamp(0, i.height - 10);
    final w = ((a[4] as double) * i.width).round().clamp(10, i.width - x);
    final h = ((a[5] as double) * i.height).round().clamp(10, i.height - y);
    i = im.copyCrop(i, x: x, y: y, width: w, height: h);
  }
  if (i.width > 1600) i = im.copyResize(i, width: 1600);
  File(a[1] as String).writeAsBytesSync(im.encodeJpg(i, quality: 86));
  return a[1] as String;
}

// ═════════════ कार्ड होल्डर ═════════════
class HolderScreen extends StatefulWidget {
  const HolderScreen({super.key});
  @override
  State<HolderScreen> createState() => _HolderScreenState();
}

class _HolderScreenState extends State<HolderScreen> with SingleTickerProviderStateMixin {
  Holder h = Holder();
  bool ready = false;
  String cat = ''; // '' = सभी, 'fav' = ख़ास, 'check' = जाँचें
  String city = '', srcF = '', sort = 'new';
  String view = 'banner';
  String q = '';
  bool menu = false;
  late final fabA = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    fabA.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final n = await Holder.load();
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      h = n;
      view = p.getString('holderView') ?? 'banner';
      ready = true;
    });
  }

  Future<void> _setView(String v) async {
    setState(() => view = v);
    final p = await SharedPreferences.getInstance();
    await p.setString('holderView', v);
  }

  Widget _card(VCard c) {
    void open() => _open(c);
    void mv() => _moveCat(c);
    return switch (view) {
      'big' => BigCard(key: ValueKey('b${c.id}'), c: c, h: h, onOpen: open, onCat: mv),
      'list' => ListCard(key: ValueKey('l${c.id}'), c: c, h: h, onOpen: open, onCat: mv),
      'grid' => GridCard(key: ValueKey('g${c.id}'), c: c, h: h, onOpen: open, onCat: mv),
      'flip' => FlipCard(
          key: ValueKey(c.id),
          front: CardFace(c: c, h: h, onOpen: open, onCat: mv),
          back: PhotoSide(c: c, onOpen: open),
          canFlip: c.hasPhoto,
          onTapNoFlip: open,
          onLong: mv,
        ),
      _ => BannerCard(key: ValueKey('a${c.id}'), c: c, h: h, onOpen: open, onCat: mv),
    };
  }

  /// श्रेणियाँ सजाएँ: आगे-पीछे · नाम · फ़ोटो · हटाएँ · नई
  Future<void> _catMgr() async {
    await openSheet(context, _CatManager(h: h), h: 0.9);
    await h.save();
    if (mounted) setState(() {});
  }

  void _menu(bool v) {
    setState(() => menu = v);
    v ? fabA.forward() : fabA.reverse();
  }

  List<VCard> get _list {
    final s = q.toLowerCase();
    final l = h.cards
        .where((c) =>
            (cat.isEmpty || (cat == 'fav' ? c.fav : (cat == 'check' ? c.check : c.cat == cat))) &&
            (city.isEmpty || c.city == city) &&
            (srcF.isEmpty || c.src == srcF) &&
            (s.isEmpty || c.search.contains(s)))
        .toList();
    switch (sort) {
      case 'old':
        l.sort((a, b) => a.t.compareTo(b.t));
      case 'az':
        l.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case 'city':
        l.sort((a, b) => a.city.compareTo(b.city) != 0 ? a.city.compareTo(b.city) : a.title.compareTo(b.title));
      default:
        l.sort((a, b) => b.t.compareTo(a.t));
    }
    return l;
  }

  int get _nFilters => (city.isNotEmpty ? 1 : 0) + (srcF.isNotEmpty ? 1 : 0) + (sort != 'new' ? 1 : 0);

  Future<void> _filters() async {
    final r = await openSheet<Map<String, String>>(context, _FilterSheet(h: h, city: city, src: srcF, sort: sort, cat: cat), h: 0.86);
    if (r == null) return;
    setState(() {
      city = r['city'] ?? '';
      srcF = r['src'] ?? '';
      sort = r['sort'] ?? 'new';
      cat = r['cat'] ?? cat;
    });
  }

  Future<void> _excel() async {
    final l = _list;
    if (l.isEmpty) return;
    final f = await exportExcel(l, h);
    await Share.shareXFiles([XFile(f.path)], text: 'कार्ड होल्डर — ${l.length} कार्ड');
  }

  Future<void> _scan() async {
    _menu(false);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ScanPage(h: h)));
    _load();
  }

  Future<void> _manual() async {
    _menu(false);
    final c = VCard(DateTime.now().microsecondsSinceEpoch.toString(), src: 'hand', cat: cat.length > 3 ? cat : '');
    final r = await openSheet<String>(context, CardReview(h: h, c: c, isNew: true), h: 0.94);
    if (r == 'saved') _load();
  }

  Future<void> _gallery() async {
    _menu(false);
    final xs = await ImagePicker().pickMultiImage(imageQuality: 92);
    if (xs.isEmpty || !mounted) return;
    if (xs.length == 1) {
      final path = await _keepPhoto(xs.first.path);
      final c = await CardOcr.read(path);
      c.photos = [path];
      if (!mounted) return;
      final r = await openSheet<String>(context, CardReview(h: h, c: c, isNew: true, auto: true), h: 0.94);
      if (r == 'saved') _load();
      return;
    }
    // कई फ़ोटो — सब अपने आप जोड़ें, बाद में जाँच लें
    final prog = ValueNotifier(0);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: B.panel,
        content: ValueListenableBuilder<int>(
          valueListenable: prog,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(value: xs.isEmpty ? null : v / xs.length, color: B.gold),
            const SizedBox(height: 14),
            Text('$v / ${xs.length} कार्ड पढ़ रहे हैं…', style: TextStyle(color: B.txt)),
            const SizedBox(height: 4),
            Text('बिना इंटरनेट, फ़ोन में ही', style: TextStyle(color: B.dim, fontSize: 12)),
          ]),
        ),
      ),
    );
    var dup = 0;
    for (final x in xs) {
      try {
        final path = await _keepPhoto(x.path);
        final c = await CardOcr.read(path);
        c.photos = [path];
        c.check = true;
        final s = h.same(c);
        if (s != null) {
          dup++;
          s.fillFrom(c);
          s.photos.add(path);
        } else {
          h.cards.add(c);
        }
      } catch (_) {}
      prog.value++;
    }
    await h.save();
    if (!mounted) return;
    Navigator.pop(context);
    setState(() => cat = 'check');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ ${xs.length - dup} नए कार्ड जुड़े${dup > 0 ? ' · $dup पहले से थे (उनमें फ़ोटो जोड़ी)' : ''} — "जाँचें" में देख लें')));
  }

  Future<void> _cats() async {
    final r = await openSheet<String>(context, _CatSheet(h: h, cur: cat), h: 0.8);
    if (r != null) {
      await h.save();
      setState(() => cat = r == 'all' ? '' : r);
    } else {
      setState(() {});
    }
  }

  Future<void> _open(VCard c) async {
    await openSheet(context, CardDetail(h: h, c: c), h: 0.9);
    if (mounted) setState(() {});
  }

  Future<void> _moveCat(VCard c) async {
    final r = await openSheet<String>(context, _CatSheet(h: h, cur: c.cat, pick: true), h: 0.8);
    if (r == null) return;
    c.cat = r == 'all' ? '' : r;
    await h.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final curName = cat.isEmpty ? 'सभी' : (cat == 'fav' ? '⭐ ख़ास' : (cat == 'check' ? 'जाँचें' : h.cat(cat).$2));
    final checkN = h.cards.where((c) => c.check).length;
    final usedCats = h.cats.where((c) => h.count(c.$1) > 0 || !kHolderCats.any((k) => k.$1 == c.$1)).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text('कार्ड होल्डर', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Excel में निकालें',
            onPressed: _excel,
            icon: Icon(Icons.table_view_outlined, color: B.gold2),
          ),
          IconButton(
            tooltip: 'छाँटें',
            onPressed: _filters,
            icon: Badge(
              isLabelVisible: _nFilters > 0,
              label: Text('$_nFilters'),
              backgroundColor: B.gold,
              textColor: B.onGold,
              child: Icon(Icons.tune_rounded, color: B.gold2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              onTap: _cats,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(color: B.gold.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20), border: Border.all(color: B.goldDeep, width: 1.3)),
                child: Row(children: [
                  Text(curName, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 13)),
                  Icon(Icons.expand_more_rounded, color: B.gold2, size: 18),
                ]),
              ),
            ),
          ),
        ],
      ),
      body: !ready
          ? const SizedBox()
          : Stack(children: [
              CustomScrollView(slivers: [
                SliverToBoxAdapter(child: _head(list.length, checkN, usedCats)),
                if (list.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(30, 50, 30, 0),
                      child: Column(children: [
                        Icon(Icons.style_outlined, size: 56, color: B.goldDeep),
                        const SizedBox(height: 12),
                        Text(
                          q.isNotEmpty || _nFilters > 0 || cat.isNotEmpty
                              ? 'कुछ नहीं मिला'
                              : 'अभी कोई कार्ड नहीं।\nनीचे + दबाएँ और किसी भी विज़िटिंग कार्ड, बिल बुक या दुकान के बोर्ड की फ़ोटो खींचें — सब अपने आप भर जाएगा।',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: B.dim, height: 1.6),
                        ),
                      ]),
                    ),
                  )
                else if (view == 'grid')
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 110),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.74),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _card(list[i]),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 110),
                    sliver: SliverList.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) => Padding(padding: EdgeInsets.fromLTRB(14, 0, 14, view == 'list' ? 10 : 16), child: _card(list[i])),
                    ),
                  ),
              ]),
              if (menu)
                Positioned.fill(
                  child: GestureDetector(onTap: () => _menu(false), child: FadeTransition(opacity: fabA, child: Container(color: Colors.black.withValues(alpha: 0.62)))),
                ),
              if (menu)
                Positioned(
                  right: 16,
                  bottom: 96,
                  child: ScaleTransition(
                    scale: CurvedAnimation(parent: fabA, curve: Curves.easeOutBack),
                    alignment: Alignment.bottomRight,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      _fabItem(Icons.photo_camera_outlined, 'कैमरे से स्कैन', 'कार्ड · बिल बुक · बोर्ड', _scan, gold: true),
                      _fabItem(Icons.photo_library_outlined, 'गैलरी से', 'कई फ़ोटो एक साथ', _gallery),
                      _fabItem(Icons.edit_outlined, 'हाथ से लिखें', 'बिना फ़ोटो के', _manual),
                    ]),
                  ),
                ),
            ]),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _menu(!menu),
        backgroundColor: menu ? B.cream : B.gold,
        foregroundColor: B.onGold,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: AnimatedRotation(turns: menu ? 0.125 : 0, duration: const Duration(milliseconds: 220), child: const Icon(Icons.add_rounded, size: 30)),
      ),
    );
  }

  Widget _head(int n, int checkN, List<(String, String, String)> usedCats) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
          child: TextField(
            onChanged: (v) => setState(() => q = v.trim()),
            style: TextStyle(color: B.txt),
            decoration: InputDecoration(hintText: 'नाम, दुकान, नंबर, शहर, GST से खोजें', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: B.dim)),
          ),
        ),
        SizedBox(
          height: 38,
          child: Row(children: [
            Expanded(
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(left: 14, right: 4), children: [
                _chip('सभी', h.cards.length, cat.isEmpty, () => setState(() => cat = '')),
                if (checkN > 0) _chip('जाँचें', checkN, cat == 'check', () => setState(() => cat = 'check'), warn: true),
                if (h.cards.any((c) => c.fav)) _chip('⭐ ख़ास', h.cards.where((c) => c.fav).length, cat == 'fav', () => setState(() => cat = 'fav')),
                for (final c in usedCats) _chip(c.$2, h.count(c.$1), cat == c.$1, () => setState(() => cat = c.$1), icon: c.$3),
                GestureDetector(
                  onTap: _catMgr,
                  child: Container(width: 34, height: 34, margin: const EdgeInsets.only(top: 2), decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: B.goldDeep)), child: Icon(Icons.add_rounded, color: B.gold2, size: 18)),
                ),
              ]),
            ),
            // दिखाने का तरीका — कोने में हल्की ग्रिड
            PopupMenuButton<String>(
              tooltip: 'दिखाने का तरीका',
              onSelected: _setView,
              color: B.panel,
              itemBuilder: (_) => [
                for (final v in kViews)
                  PopupMenuItem(
                    value: v.$1,
                    child: Row(children: [
                      Icon(v.$3, color: view == v.$1 ? B.gold2 : B.dim, size: 20),
                      const SizedBox(width: 10),
                      Text(v.$2, style: TextStyle(color: view == v.$1 ? B.gold2 : B.txt, fontWeight: view == v.$1 ? FontWeight.w800 : FontWeight.w500)),
                      if (v.$1 == 'banner') Text('  (मुख्य)', style: TextStyle(color: B.dim, fontSize: 11)),
                    ]),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.only(right: 14, left: 4),
                child: Icon(kViews.firstWhere((v) => v.$1 == view, orElse: () => kViews.first).$3, color: B.gold2.withValues(alpha: 0.8), size: 22),
              ),
            ),
          ]),
        ),
        if (_nFilters > 0 || cat.isNotEmpty || q.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('$n कार्ड', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 12.5)),
              if (city.isNotEmpty) _pill('📍 $city', () => setState(() => city = '')),
              if (srcF.isNotEmpty) _pill(_srcName[srcF] ?? srcF, () => setState(() => srcF = '')),
              if (sort != 'new') _pill(_sortName[sort] ?? sort, () => setState(() => sort = 'new')),
            ]),
          ),
        InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CardScreen())),
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
            child: Row(children: [
              Icon(Icons.badge_outlined, color: B.gold2, size: 20),
              const SizedBox(width: 9),
              Expanded(child: Text('मेरा कार्ड — बनाएँ और भेजें', style: TextStyle(color: B.txt, fontWeight: FontWeight.w600, fontSize: 13))),
              Icon(Icons.chevron_right_rounded, color: B.dim),
            ]),
          ),
        ),
      ]);

  Widget _pill(String t, VoidCallback onX) => Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
        decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(t, style: TextStyle(color: B.txt, fontSize: 11.5, fontWeight: FontWeight.w600)),
          GestureDetector(onTap: onX, child: Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.close_rounded, size: 15, color: B.dim))),
        ]),
      );

  Widget _chip(String t, int n, bool on, VoidCallback onTap, {bool warn = false, String? icon}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          onTap: onTap,
          onLongPress: _catMgr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: on ? B.gold.withValues(alpha: 0.16) : null,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: on ? B.gold : (warn ? const Color(0xFFE5A23B) : B.line), width: on ? 1.4 : 1.1),
            ),
            child: Row(children: [
              if (icon != null) ...[catIcon(icon, size: 14), const SizedBox(width: 4)],
              Text(t, style: TextStyle(color: on ? B.gold2 : B.txt, fontWeight: FontWeight.w700, fontSize: 12.5)),
              const SizedBox(width: 4),
              Text('$n', style: TextStyle(color: warn ? const Color(0xFFE5A23B) : B.dim, fontSize: 11)),
            ]),
          ),
        ),
      );

  Widget _fabItem(IconData i, String t, String sub, VoidCallback onTap, {bool gold = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: GestureDetector(
          onTap: onTap,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: const Color(0xFFF3EAD6), borderRadius: BorderRadius.circular(11), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)]),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: const TextStyle(color: Color(0xFF1D1609), fontWeight: FontWeight.w800, fontSize: 13.5)),
                Text(sub, style: const TextStyle(color: Color(0xFF6B5E45), fontSize: 10.5)),
              ]),
            ),
            const SizedBox(width: 10),
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(gradient: gold ? B.goldGrad : null, color: gold ? null : const Color(0xFFF3EAD6), borderRadius: BorderRadius.circular(15)),
              child: Icon(i, color: const Color(0xFF1D1609)),
            ),
          ]),
        ),
      );
}

// ═════════════ कार्ड का सामने वाला हिस्सा ═════════════
class CardFace extends StatelessWidget {
  final VCard c;
  final Holder h;
  final VoidCallback? onOpen, onCat;
  final bool big;
  const CardFace({super.key, required this.c, required this.h, this.onOpen, this.onCat, this.big = false});

  @override
  Widget build(BuildContext context) {
    final L = _look(c);
    final ct = h.cat(c.cat);
    Widget line(IconData i, String t) => t.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(i, size: 15, color: L.accent),
              const SizedBox(width: 7),
              Expanded(child: Text(t, maxLines: big ? 3 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.text, fontSize: big ? 13 : 12, height: 1.3))),
            ]),
          );
    Widget act(IconData i, VoidCallback? f, {bool wa = false}) => GestureDetector(
          onTap: f,
          child: Opacity(
            opacity: f == null ? 0.35 : 1,
            child: Container(
              width: 34,
              height: 34,
              margin: const EdgeInsets.only(left: 7),
              decoration: BoxDecoration(color: wa ? _waG : Colors.black.withValues(alpha: L.light ? 0.07 : 0.25), borderRadius: BorderRadius.circular(10)),
              child: Icon(i, size: 17, color: wa ? _waF : L.accent),
            ),
          ),
        );
    return Container(
      constraints: BoxConstraints(minHeight: big ? 210 : 0),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: L.border, width: 1.2),
        // 3D: पास की गहरी छाया + दूर की हल्की छाया + ऊपर से रोशनी
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: B.dark ? 0.55 : 0.22), blurRadius: 6, offset: const Offset(0, 3)),
          BoxShadow(color: Colors.black.withValues(alpha: B.dark ? 0.45 : 0.18), blurRadius: 22, spreadRadius: -4, offset: const Offset(0, 14)),
          BoxShadow(color: L.accent.withValues(alpha: 0.10), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 18)),
        ],
      ),
      child: Stack(children: [
        // चमक: ऊपर-बाएँ से हल्की रोशनी
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0, 0.35, 0.36, 1],
                colors: [Colors.white.withValues(alpha: L.light ? 0.35 : 0.10), Colors.white.withValues(alpha: 0.02), Colors.transparent, Colors.black.withValues(alpha: L.light ? 0.03 : 0.12)],
              ),
            ),
          ),
        ),
        // ऊपर का उभरा किनारा
        Positioned(left: 14, right: 14, top: 0, child: Container(height: 1.2, color: Colors.white.withValues(alpha: L.light ? 0.7 : 0.18))),
        Positioned(right: -40, top: -50, child: Container(width: 140, height: 140, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: L.accent.withValues(alpha: 0.2))))),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: big ? 54 : 46,
                height: big ? 54 : 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: L.light ? L.accent.withValues(alpha: 0.14) : L.text, borderRadius: BorderRadius.circular(13)),
                child: Text(c.title.characters.first.toUpperCase(), style: TextStyle(color: L.light ? L.accent : L.bg.first, fontWeight: FontWeight.w800, fontSize: big ? 22 : 19)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.title, fontSize: big ? 18 : 16, fontWeight: FontWeight.w800, height: 1.2)),
                  if (c.person.isNotEmpty) Text(c.person, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.text.withValues(alpha: 0.82), fontSize: 11.5)),
                ]),
              ),
              if (c.fav) Icon(Icons.star_rounded, color: L.accent, size: 18),
              if (c.hasPhoto && !big) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.flip_rounded, size: 16, color: L.accent.withValues(alpha: 0.7))),
            ]),
            if (c.phones.isNotEmpty && !big) line(Icons.phone_outlined, c.phones.take(2).map(_fmtPhone).join(' · ') + (c.phones.length > 2 ? '  +${c.phones.length - 2}' : '')),
            if (big)
              for (final p in c.phones) line(Icons.phone_outlined, '${_fmtPhone(p)}${c.plabels[p] != null ? '  · ${c.plabels[p]}' : ''}'),
            line(Icons.location_on_outlined, c.addr.isEmpty ? c.place : c.addr),
            if (c.city.isNotEmpty && !big && c.addr.isNotEmpty && !c.addr.contains(c.city))
              Padding(padding: const EdgeInsets.only(top: 3, left: 22), child: Text(c.place, style: TextStyle(color: L.accent, fontSize: 11, fontWeight: FontWeight.w700))),
            if (big && c.place.isNotEmpty && c.addr.isNotEmpty) line(Icons.map_outlined, '${c.place}${c.pin.isNotEmpty ? ' · ${c.pin}' : ''}'),
            if (big && c.gst.isNotEmpty) line(Icons.receipt_long_outlined, 'GST ${c.gst}'),
            if (big && c.email.isNotEmpty) line(Icons.mail_outline_rounded, c.email),
            if (big && c.web.isNotEmpty) line(Icons.language_rounded, c.web),
            if (c.work.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(c.work, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: L.text.withValues(alpha: 0.65), fontSize: 11))),
            if (!big) ...[
              const SizedBox(height: 10),
              Row(children: [
                GestureDetector(
                  onTap: onCat,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: L.light ? 0.06 : 0.22), borderRadius: BorderRadius.circular(10)),
                    child: Text(c.cat.isEmpty ? '+ कैटेगरी' : catLabel(ct.$3, ct.$2), style: TextStyle(color: L.text, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ),
                ),
                if (c.check) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFE5A23B), borderRadius: BorderRadius.circular(10)),
                    child: const Text('जाँचें', style: TextStyle(color: Color(0xFF2A1E05), fontSize: 10, fontWeight: FontWeight.w800)),
                  ),
                ],
                const Spacer(),
                act(Icons.phone_outlined, c.phone.isEmpty ? null : () => callTo(c.phone)),
                act(Icons.chat_outlined, c.phone.isEmpty ? null : () => waTo(c), wa: true),
                act(Icons.location_on_outlined, c.addr.isEmpty ? null : () => mapTo(c)),
              ]),
            ] else if (c.hasPhoto)
              Align(alignment: Alignment.bottomRight, child: Padding(padding: const EdgeInsets.only(top: 6), child: Text('↻ पलटें', style: TextStyle(color: L.accent, fontSize: 11.5)))),
          ]),
        ),
      ]),
    );
  }
}

/// पीछे का हिस्सा — असली फ़ोटो
class PhotoSide extends StatefulWidget {
  final VCard c;
  final VoidCallback? onOpen;
  final bool big;
  const PhotoSide({super.key, required this.c, this.onOpen, this.big = false});
  @override
  State<PhotoSide> createState() => _PhotoSideState();
}

class _PhotoSideState extends State<PhotoSide> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final ph = widget.c.photos.where((p) => File(p).existsSync()).toList();
    if (ph.isEmpty) return const SizedBox();
    final cur = ph[i.clamp(0, ph.length - 1)];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: const Color(0xFF2B2217), borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line, width: 1.2)),
      child: Stack(children: [
        Positioned.fill(child: Padding(padding: const EdgeInsets.all(8), child: Image.file(File(cur), fit: BoxFit.contain))),
        Positioned(
          left: 10,
          bottom: 8,
          child: Row(children: [
            for (var k = 0; k < ph.length; k++)
              GestureDetector(
                onTap: () => setState(() => i = k),
                child: Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: k == i ? B.gold : Colors.white38),
                ),
              ),
            if (ph.length > 1)
              GestureDetector(
                onTap: () => setState(() => i = (i + 1) % ph.length),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                  child: const Text('अगली फ़ोटो ›', style: TextStyle(color: Colors.white, fontSize: 10.5)),
                ),
              ),
          ]),
        ),
        Positioned(
          right: 8,
          bottom: 6,
          child: Row(children: [
            if (!widget.big && widget.onOpen != null)
              GestureDetector(
                onTap: widget.onOpen,
                child: Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                  child: const Text('खोलें', style: TextStyle(color: Colors.white, fontSize: 11)),
                ),
              ),
            GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    backgroundColor: Colors.black,
                    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, automaticallyImplyLeading: false, actions: [closeX(context)]),
                    body: Center(child: InteractiveViewer(maxScale: 6, child: Image.file(File(cur)))),
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.zoom_in_rounded, color: Colors.white, size: 17),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// पलटने वाला कार्ड — टैप या खिसकाने पर
class FlipCard extends StatefulWidget {
  final Widget front, back;
  final bool canFlip;
  final VoidCallback? onTapNoFlip, onLong;
  const FlipCard({super.key, required this.front, required this.back, this.canFlip = true, this.onTapNoFlip, this.onLong});
  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  double? _h;
  bool pressed = false;
  final _k = GlobalKey();

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  void flip() {
    if (!widget.canFlip) {
      widget.onTapNoFlip?.call();
      return;
    }
    // सामने की ऊँचाई याद रखें, ताकि पीछे भी उतना ही बड़ा हो
    final rb = _k.currentContext?.findRenderObject() as RenderBox?;
    if (rb != null && a.value == 0) _h = rb.size.height;
    a.value < 0.5 ? a.forward() : a.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: flip,
      onTapDown: (_) => setState(() => pressed = true),
      onTapUp: (_) => setState(() => pressed = false),
      onTapCancel: () => setState(() => pressed = false),
      onLongPress: widget.onLong,
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0).abs() > 200) flip();
      },
      child: AnimatedScale(
        scale: pressed ? 0.965 : 1,
        duration: const Duration(milliseconds: 140),
        child: AnimatedBuilder(
        animation: a,
        builder: (_, __) {
          final v = Curves.easeInOut.transform(a.value);
          final showBack = v >= 0.5;
          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(math.pi * v);
          return Transform(
            alignment: Alignment.center,
            transform: m,
            child: showBack
                ? Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..rotateY(math.pi),
                    child: SizedBox(height: math.max(_h ?? 180, 170), child: widget.back),
                  )
                : KeyedSubtree(key: _k, child: widget.front),
          );
        },
      ),
      ),
    );
  }
}

// ═════════════ कैटेगरी ═════════════
class _CatSheet extends StatefulWidget {
  final Holder h;
  final String cur;
  final bool pick; // किसी कार्ड की कैटेगरी चुनना
  const _CatSheet({required this.h, required this.cur, this.pick = false});
  @override
  State<_CatSheet> createState() => _CatSheetState();
}

class _CatSheetState extends State<_CatSheet> {
  Holder get h => widget.h;
  Future<void> _new() async {
    final t = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('नई कैटेगरी', style: TextStyle(color: B.gold2)),
        content: TextField(controller: t, autofocus: true, style: TextStyle(color: B.txt), decoration: const InputDecoration(hintText: 'जैसे पैकिंग, ज्वेलरी')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('रद्द करें', style: TextStyle(color: B.dim))),
          FilledButton(onPressed: () => Navigator.pop(d, t.text.trim().isNotEmpty), style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold), child: const Text('बनाएँ')),
        ],
      ),
    );
    if (ok != true) return;
    final id = 'u${DateTime.now().millisecondsSinceEpoch}';
    setState(() => h.cats.insert(h.cats.length - 1, (id, t.text.trim(), '📂')));
    await h.save();
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String id, String e, String n, int cnt) => InkWell(
          onTap: () => Navigator.pop(context, id),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: B.line))),
            child: Row(children: [
              Container(width: 38, height: 38, alignment: Alignment.center, decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(11)), child: catIcon(e, size: 20)),
              const SizedBox(width: 12),
              Expanded(child: Text(n, style: TextStyle(color: widget.cur == id || (id == 'all' && widget.cur.isEmpty) ? B.gold2 : B.txt, fontSize: 15, fontWeight: FontWeight.w600))),
              if (!widget.pick) Text('$cnt', style: TextStyle(color: B.dim)),
              if (widget.cur == id) Padding(padding: const EdgeInsets.only(left: 8), child: Icon(Icons.check_rounded, color: B.gold2, size: 19)),
            ]),
          ),
        );
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Text(widget.pick ? 'कैटेगरी चुनें' : 'कैटेगरी', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
        if (!widget.pick) row('all', '🗂️', 'सभी कार्ड', h.cards.length),
        if (!widget.pick && h.cards.any((c) => c.fav)) row('fav', '⭐', 'ख़ास (पसंदीदा)', h.cards.where((c) => c.fav).length),
        if (widget.pick) row('all', '🗂️', 'कोई नहीं', 0),
        for (final c in h.cats) row(c.$1, c.$3, c.$2, h.count(c.$1)),
        InkWell(
          onTap: _new,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(borderRadius: BorderRadius.circular(11), border: Border.all(color: B.goldDeep)), child: Icon(Icons.add_rounded, color: B.gold2)),
              const SizedBox(width: 12),
              Text('नई कैटेगरी बनाएँ', style: TextStyle(color: B.gold2, fontSize: 15, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
        if (!widget.pick) Text('कार्ड को लंबा दबाकर भी कैटेगरी बदल सकते हैं', style: TextStyle(color: B.dim, fontSize: 12)),
      ]),
    );
  }
}

// ═════════════ कैमरे से स्कैन — लगातार ═════════════
class ScanPage extends StatefulWidget {
  final Holder h;
  const ScanPage({super.key, required this.h});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  CameraController? cam;
  String src = 'card';
  bool busy = false, flash = false;
  String err = '';
  int added = 0;
  VCard? backFor; // पीछे की फ़ोटो किस कार्ड के लिए
  Rect frame = const Rect.fromLTWH(0.06, 0.3, 0.88, 0.3);
  // अपने आप फ़ोटो
  bool auto = true, streaming = false, looking = false, needClear = false;
  int hits = 0, lastMs = 0;

  Future<void> _stream(bool on) async {
    final c = cam;
    if (c == null) return;
    try {
      if (on && !streaming && auto) {
        hits = 0;
        await c.startImageStream(_frame);
        streaming = true;
      } else if (!on && streaming) {
        streaming = false;
        await c.stopImageStream();
      }
    } catch (_) {
      streaming = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _frame(CameraImage img) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (looking || busy || !auto || now - lastMs < 650) return;
    lastMs = now;
    looking = true;
    try {
      final rot = InputImageRotationValue.fromRawValue(cam!.description.sensorOrientation);
      final fmt = InputImageFormatValue.fromRawValue(img.format.raw);
      if (rot != null && fmt != null && img.planes.isNotEmpty) {
        final input = InputImage.fromBytes(
          bytes: img.planes.first.bytes,
          metadata: InputImageMetadata(size: Size(img.width.toDouble(), img.height.toDouble()), rotation: rot, format: fmt, bytesPerRow: img.planes.first.bytesPerRow),
        );
        final r = await CardOcr.live.processImage(input);
        final ok = CardOcr.looksReady(r, src);
        if (needClear) {
          // पिछला कार्ड अभी भी सामने है — पहले हटे, फिर अगला
          if (!ok) needClear = false;
          looking = false;
          return;
        }
        hits = ok ? hits + 1 : 0;
        if (mounted) setState(() {});
        if (hits >= 2 && !busy && mounted) {
          hits = 0;
          looking = false;
          await _shoot();
          return;
        }
      }
    } catch (_) {}
    looking = false;
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cs = await availableCameras();
      final back = cs.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cs.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false, imageFormatGroup: ImageFormatGroup.nv21);
      await c.initialize();
      await c.setFlashMode(FlashMode.off);
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      if (!mounted) return;
      setState(() => cam = c);
      await _stream(true);
    } catch (e) {
      if (mounted) setState(() => err = 'कैमरा नहीं खुला। सेटिंग में बोलो को कैमरे की अनुमति दें।');
    }
  }

  @override
  void dispose() {
    auto = false;
    final c = cam;
    cam = null;
    () async {
      try {
        if (streaming) await c?.stopImageStream();
      } catch (_) {}
      await c?.dispose();
    }();
    super.dispose();
  }

  Future<void> _shoot() async {
    final c = cam;
    if (c == null || busy) return;
    setState(() => busy = true);
    await _stream(false);
    needClear = true;
    try {
      final x = await c.takePicture();
      final crop = src == 'board'
          ? null
          : [
              math.max(0.0, frame.left - 0.03),
              math.max(0.0, frame.top - 0.05),
              math.min(1.0, frame.width + 0.06),
              math.min(1.0 - math.max(0.0, frame.top - 0.05), frame.height + 0.10),
            ];
      final path = await _keepPhoto(x.path, crop: crop);
      final r = await CardOcr.read(path, src: src);
      r.photos = [path];
      await _review(r);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('फ़ोटो नहीं बनी, फिर से दबाएँ')));
    }
    if (mounted) setState(() => busy = false);
    // अगला कार्ड — फिर से देखना शुरू
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) await _stream(true);
  }

  Future<void> _review(VCard r) async {
    VCard card = r;
    if (backFor != null) {
      final b = backFor!;
      b.fillFrom(r);
      b.photos.addAll(r.photos);
      card = b;
      backFor = null;
    }
    if (!mounted) return;
    final res = await openSheet<String>(context, CardReview(h: widget.h, c: card, isNew: true, auto: true, fromCam: true), h: 0.94);
    if (res == 'saved') {
      added++;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✓ कार्ड जुड़ गया — अगला रखें'), duration: Duration(milliseconds: 1400)));
    } else if (res == 'back') {
      backFor = card;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('अब कार्ड पलटकर पीछे की फ़ोटो खींचें')));
    }
    if (mounted) setState(() {});
  }

  Future<void> _gallery() async {
    await _stream(false);
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 92);
    if (x == null) {
      await _stream(true);
      return;
    }
    setState(() => busy = true);
    final path = await _keepPhoto(x.path);
    final r = await CardOcr.read(path, src: src);
    r.photos = [path];
    if (mounted) setState(() => busy = false);
    await _review(r);
    if (mounted) await _stream(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = cam;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        if (c != null && c.value.isInitialized)
          Center(
            child: AspectRatio(
              aspectRatio: 1 / c.value.aspectRatio,
              child: LayoutBuilder(builder: (_, box) {
                final w = box.maxWidth, hh = box.maxHeight;
                final fw = src == 'board' ? w * 0.94 : (src == 'bill' ? w * 0.78 : w * 0.88);
                final fh = src == 'board' ? hh * 0.62 : (src == 'bill' ? fw / 0.72 : fw / 1.75);
                final l = (w - fw) / 2, t = (hh - fh) / 2;
                frame = Rect.fromLTWH(l / w, t / hh, fw / w, fh / hh);
                return Stack(children: [
                  Positioned.fill(child: CameraPreview(c)),
                  Positioned(left: l, top: t, width: fw, height: fh, child: CustomPaint(painter: _FramePainter())),
                ]);
              }),
            ),
          )
        else
          Center(child: err.isNotEmpty ? Padding(padding: const EdgeInsets.all(30), child: Text(err, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))) : const CircularProgressIndicator(color: Color(0xFFF0D999))),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(children: [
                _round(Icons.close_rounded, () => Navigator.pop(context)),
                const Spacer(),
                if (added > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(color: _waG, borderRadius: BorderRadius.circular(14)),
                    child: Text('✓ $added जुड़े', style: const TextStyle(color: _waF, fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                const SizedBox(width: 8),
                _round(flash ? Icons.flash_on_rounded : Icons.flash_off_rounded, () async {
                  flash = !flash;
                  try {
                    await cam?.setFlashMode(flash ? FlashMode.torch : FlashMode.off);
                  } catch (_) {}
                  setState(() {});
                }),
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final s in _srcs)
                  GestureDetector(
                    onTap: () => setState(() => src = s.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(color: src == s.$1 ? const Color(0xFFF0D999) : null, borderRadius: BorderRadius.circular(17)),
                      child: Text(s.$2, style: TextStyle(color: src == s.$1 ? const Color(0xFF1D1609) : Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(
              backFor != null
                  ? 'अब कार्ड का पीछे वाला हिस्सा'
                  : src == 'board'
                      ? 'दुकान का बोर्ड / होर्डिंग फ्रेम में लें'
                      : (src == 'bill' ? 'बिल बुक का ऊपर वाला हिस्सा फ्रेम में' : 'कार्ड को फ्रेम के अंदर रखें'),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15, shadows: [Shadow(blurRadius: 6)]),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () async {
                auto = !auto;
                await _stream(auto);
                setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: auto ? (hits > 0 ? const Color(0xFF1F8A4C) : Colors.black54) : Colors.black54,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: auto ? const Color(0xFFF0D999) : Colors.white24),
                ),
                child: Text(
                  !auto
                      ? '⚡ अपने आप फ़ोटो: बंद (टैप करें)'
                      : (needClear && added > 0 ? 'अगला कार्ड रखें…' : (hits > 0 ? '✓ कार्ड मिला — हिलाएँ नहीं…' : '⚡ अपने आप फ़ोटो: चालू — कार्ड ढूँढ रहे हैं')),
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const Spacer(),
            if (busy)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(14)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFF0D999))),
                  SizedBox(width: 10),
                  Text('पढ़ रहे हैं…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 26),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _round(Icons.photo_library_outlined, busy ? null : _gallery, size: 52),
                GestureDetector(
                  onTap: busy ? null : _shoot,
                  child: Container(
                    width: 78,
                    height: 78,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFF0D999), width: 4)),
                    child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: busy ? Colors.white24 : const Color(0xFFF0D999))),
                  ),
                ),
                _round(Icons.check_rounded, () => Navigator.pop(context), size: 52, label: added > 0 ? 'हो गया' : null),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _round(IconData i, VoidCallback? onTap, {double size = 40, String? label}) => GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(size * 0.3)),
            child: Icon(i, color: Colors.white, size: size * 0.48),
          ),
          if (label != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11))),
        ]),
      );
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = const Color(0xFFF0D999)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const k = 30.0;
    c.drawPath(Path()..moveTo(0, k)..lineTo(0, 0)..lineTo(k, 0), p);
    c.drawPath(Path()..moveTo(s.width - k, 0)..lineTo(s.width, 0)..lineTo(s.width, k), p);
    c.drawPath(Path()..moveTo(0, s.height - k)..lineTo(0, s.height)..lineTo(k, s.height), p);
    c.drawPath(Path()..moveTo(s.width - k, s.height)..lineTo(s.width, s.height)..lineTo(s.width, s.height - k), p);
  }

  @override
  bool shouldRepaint(_) => false;
}

// ═════════════ जाँचें और सेव करें ═════════════
class CardReview extends StatefulWidget {
  final Holder h;
  final VCard c;
  final bool isNew, auto, fromCam;
  const CardReview({super.key, required this.h, required this.c, this.isNew = false, this.auto = false, this.fromCam = false});
  @override
  State<CardReview> createState() => _CardReviewState();
}

class _CardReviewState extends State<CardReview> {
  VCard get c => widget.c;
  late final firm = TextEditingController(text: c.firm);
  late final name = TextEditingController(text: c.name);
  late final role = TextEditingController(text: c.role);
  late final List<TextEditingController> phs = c.phones.isEmpty ? [TextEditingController()] : [for (final p in c.phones) TextEditingController(text: p)];
  late final List<TextEditingController> pls = c.phones.isEmpty ? [TextEditingController()] : [for (final p in c.phones) TextEditingController(text: c.plabels[p] ?? '')];
  late final area = TextEditingController(text: c.area);
  late final city = TextEditingController(text: c.city);
  late final pin = TextEditingController(text: c.pin);
  late final addr = TextEditingController(text: c.addr);
  late final gst = TextEditingController(text: c.gst);
  late final email = TextEditingController(text: c.email);
  late final web = TextEditingController(text: c.web);
  late final work = TextEditingController(text: c.work);
  late final note = TextEditingController(text: c.note);
  late String cat = c.cat;
  late final Set<String> autoF = widget.auto
      ? {
          if (c.firm.isNotEmpty) 'firm',
          if (c.name.isNotEmpty) 'name',
          if (c.phones.isNotEmpty) 'phones',
          if (c.addr.isNotEmpty) 'addr',
          if (c.city.isNotEmpty) 'city',
          if (c.area.isNotEmpty) 'area',
          if (c.pin.isNotEmpty) 'pin',
          if (c.gst.isNotEmpty) 'gst',
          if (c.email.isNotEmpty) 'email',
          if (c.web.isNotEmpty) 'web',
          if (c.work.isNotEmpty) 'work',
        }
      : {};

  void _apply() {
    c
      ..firm = firm.text.trim()
      ..name = name.text.trim()
      ..role = role.text.trim()
      ..addr = addr.text.trim()
      ..gst = gst.text.trim().toUpperCase()
      ..email = email.text.trim()
      ..web = web.text.trim()
      ..work = work.text.trim()
      ..note = note.text.trim()
      ..cat = cat
      ..check = false;
    c.phones = [];
    c.plabels = {};
    for (var i = 0; i < phs.length; i++) {
      var d = phs[i].text.replaceAll(RegExp(r'\D'), '');
      if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
      if (d.length < 6 || c.phones.contains(d)) continue;
      c.phones.add(d);
      if (pls[i].text.trim().isNotEmpty) c.plabels[d] = pls[i].text.trim();
    }
    c
      ..area = area.text.trim()
      ..city = city.text.trim()
      ..pin = pin.text.replaceAll(RegExp(r'\D'), '');
    if (c.city.isEmpty) {
      final p = findPlace(c.addr, c.pin);
      c.city = p.$2;
      if (c.area.isEmpty) c.area = p.$1;
    }
  }

  Future<void> _save() async {
    _apply();
    if (c.firm.isEmpty && c.name.isEmpty && c.phones.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('कम से कम नाम या नंबर भरें')));
      return;
    }
    if (!widget.h.cards.contains(c)) widget.h.cards.add(c);
    await widget.h.save();
    if (mounted) Navigator.pop(context, 'saved');
  }

  Widget _f(TextEditingController t, String label, String key, {TextInputType? kb, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: TextField(
          controller: t,
          keyboardType: kb,
          maxLines: lines,
          minLines: 1,
          textCapitalization: kb == null ? TextCapitalization.words : TextCapitalization.none,
          style: TextStyle(color: B.txt, fontSize: 14.5),
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            suffixIcon: autoF.contains(key) ? Padding(padding: const EdgeInsets.only(right: 10, top: 12), child: Text(const {'area', 'city', 'pin'}.contains(key) ? '✓' : '✓ अपने आप', style: TextStyle(color: B.ok, fontSize: 11, fontWeight: FontWeight.w700))) : null,
            suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final dup = widget.h.same(c);
    final ph = c.photos.where((p) => File(p).existsSync()).toList();
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.isNew ? 'नया कार्ड' : 'कार्ड बदलें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 17)),
          if (widget.auto)
            Text(autoF.isEmpty ? 'कुछ पढ़ा नहीं जा सका — फिर से खींचें या खुद भरें' : '✓ ${autoF.length} चीज़ें अपने आप भरीं — बस जाँच लें',
                style: TextStyle(color: autoF.isEmpty ? const Color(0xFFE5A23B) : B.ok, fontSize: 11.5)),
        ]),
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        Row(children: [
          // प्रोफ़ाइल फ़ोटो
          GestureDetector(
            onTap: () async {
              final p = await pickPhoto(context, square: true);
              if (p != null) setState(() => c.avatar = p);
            },
            onLongPress: () => setState(() => c.avatar = ''),
            child: Column(children: [
              Stack(children: [
                Avatar(c, size: 66),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: B.gold, shape: BoxShape.circle, border: Border.all(color: B.ink, width: 2)),
                    child: Icon(Icons.photo_camera_rounded, size: 12, color: B.onGold),
                  ),
                ),
              ]),
              const SizedBox(height: 3),
              Text('प्रोफ़ाइल', style: TextStyle(color: B.dim, fontSize: 10.5)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SizedBox(
              height: 84,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in ph)
                  GestureDetector(
                    onLongPress: () => setState(() => c.photos.remove(p)),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(p), height: 84, width: 84, fit: BoxFit.cover, cacheWidth: 250)),
                    ),
                  ),
                GestureDetector(
                  onTap: () async {
                    final p = await pickPhoto(context);
                    if (p != null) setState(() => c.photos.add(p));
                  },
                  child: Container(
                    width: 84,
                    margin: const EdgeInsets.only(right: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: B.goldDeep)),
                    child: Text('+ माल की\nफ़ोटो', textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
                if (widget.fromCam)
                  GestureDetector(
                    onTap: () {
                      _apply();
                      Navigator.pop(context, 'back');
                    },
                    child: Container(
                      width: 84,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: B.line)),
                      child: Text('+ कार्ड के\nपीछे की', textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 10), child: Text('फ़ोटो लंबा दबाएँ = हटाएँ · पहली फ़ोटो सबसे बड़ी दिखेगी', style: TextStyle(color: B.dim, fontSize: 11))),
        if (dup != null && widget.isNew)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFE5A23B).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5A23B))),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, color: Color(0xFFE5A23B), size: 19),
              const SizedBox(width: 8),
              Expanded(child: Text('ये नंबर पहले से है: ${dup.title}', style: TextStyle(color: B.txt, fontSize: 12.5))),
              TextButton(
                onPressed: () async {
                  _apply();
                  dup.fillFrom(c);
                  dup.photos.addAll(c.photos.where((p) => !dup.photos.contains(p)));
                  await widget.h.save();
                  if (context.mounted) Navigator.pop(context, 'saved');
                },
                child: Text('उसी में जोड़ें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        _f(firm, 'दुकान / फ़र्म', 'firm'),
        Row(children: [
          Expanded(flex: 3, child: _f(name, 'नाम', 'name')),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: _f(role, 'पद', 'role')),
        ]),
        for (var i = 0; i < phs.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: phs[i],
                  keyboardType: TextInputType.phone,
                  style: TextStyle(color: B.txt, fontSize: 14.5),
                  decoration: InputDecoration(
                    labelText: 'मोबाइल ${i + 1}',
                    isDense: true,
                    prefixIcon: Icon(Icons.phone_outlined, size: 18, color: B.gold2),
                    suffixIcon: autoF.contains('phones') ? Padding(padding: const EdgeInsets.only(right: 8, top: 12), child: Text('✓', style: TextStyle(color: B.ok, fontWeight: FontWeight.w800))) : null,
                    suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: pls[i],
                  textCapitalization: TextCapitalization.words,
                  style: TextStyle(color: B.txt, fontSize: 13.5),
                  decoration: const InputDecoration(labelText: 'किसका', isDense: true),
                ),
              ),
              IconButton(
                onPressed: () => setState(() {
                  phs.removeAt(i);
                  pls.removeAt(i);
                }),
                icon: Icon(Icons.remove_circle_outline_rounded, color: B.dim, size: 20),
              ),
            ]),
          ),
        if (phs.length < 5)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                phs.add(TextEditingController());
                pls.add(TextEditingController());
              }),
              icon: Icon(Icons.add_rounded, color: B.gold2, size: 18),
              label: Text(phs.isEmpty ? 'मोबाइल नंबर जोड़ें' : 'एक और नंबर', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
            ),
          ),
        const SizedBox(height: 4),
        _f(addr, 'पता', 'addr', lines: 2),
        Row(children: [
          Expanded(flex: 3, child: _f(area, 'इलाका / बाज़ार', 'area')),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: _f(city, 'शहर', 'city')),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: _f(pin, 'पिन', 'pin', kb: TextInputType.number)),
        ]),
        _f(work, 'काम (एक लाइन)', 'work'),
        _f(gst, 'GST', 'gst', kb: TextInputType.text),
        _f(email, 'ईमेल', 'email', kb: TextInputType.emailAddress),
        _f(web, 'वेबसाइट / Instagram', 'web', kb: TextInputType.url),
        _f(note, 'अपना नोट (जैसे माल अच्छा, 30 दिन उधार)', 'note', lines: 2),
        const SizedBox(height: 4),
        Row(children: [
          Text('कैटेगरी', style: TextStyle(color: B.dim, fontSize: 12.5)),
          if (widget.auto && c.cat.isNotEmpty && cat == c.cat) Text('  (काम देखकर सुझाई)', style: TextStyle(color: B.dim, fontSize: 11)),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final ct in widget.h.cats)
            ChoiceChip(
              label: Text(catLabel(ct.$3, ct.$2)),
              selected: cat == ct.$1,
              showCheckmark: false,
              selectedColor: B.gold,
              backgroundColor: B.panel2,
              labelStyle: TextStyle(color: cat == ct.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600, fontSize: 12.5),
              onSelected: (_) => setState(() => cat = cat == ct.$1 ? '' : ct.$1),
            ),
        ]),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Row(children: [
            if (widget.fromCam) ...[
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, 'retake'),
                    style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.goldDeep), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    child: const Text('↺ फिर खींचें', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  child: Text(widget.fromCam ? '✓ सेव — अगला कार्ड' : '✓ कार्ड सेव करें', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ═════════════ कार्ड खोला ═════════════
class CardDetail extends StatefulWidget {
  final Holder h;
  final VCard c;
  const CardDetail({super.key, required this.h, required this.c});
  @override
  State<CardDetail> createState() => _CardDetailState();
}

class _CardDetailState extends State<CardDetail> {
  VCard get c => widget.c;
  late final note = TextEditingController(text: c.note);
  final flipKey = GlobalKey<_FlipCardState>();
  bool reading = false;

  Future<void> _edit() async {
    await openSheet<String>(context, CardReview(h: widget.h, c: c), h: 0.94);
    note.text = c.note;
    if (mounted) setState(() {});
  }

  Future<void> _reread() async {
    final ph = c.photos.where((p) => File(p).existsSync()).toList();
    if (ph.isEmpty) return;
    setState(() => reading = true);
    for (final p in ph) {
      try {
        c.fillFrom(await CardOcr.read(p, src: c.src));
      } catch (_) {}
    }
    setState(() => reading = false);
    if (!mounted) return;
    await openSheet<String>(context, CardReview(h: widget.h, c: c, auto: true), h: 0.94);
    if (mounted) setState(() {});
  }

  Future<void> _more() async {
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(c.fav ? Icons.star_rounded : Icons.star_border_rounded, color: B.gold2), title: Text(c.fav ? 'ख़ास से हटाएँ' : '⭐ ख़ास में डालें', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 'fav')),
          if (c.hasPhoto) ListTile(leading: Icon(Icons.document_scanner_outlined, color: B.gold2), title: Text('फ़ोटो फिर से पढ़ें', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 'read')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent), title: Text('कार्ड हटाएँ', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 'del')),
        ]),
      ),
    );
    if (r == 'fav') {
      c.fav = !c.fav;
      await widget.h.save();
      setState(() {});
    } else if (r == 'read') {
      _reread();
    } else if (r == 'del' && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('${c.title} का कार्ड हटाएँ?', style: TextStyle(color: B.txt)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('नहीं')),
            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('हाँ, हटाएँ', style: TextStyle(color: Colors.redAccent))),
          ],
        ),
      );
      if (ok == true) {
        widget.h.cards.remove(c);
        await widget.h.save();
        if (mounted) Navigator.pop(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ct = widget.h.cat(c.cat);
    Widget big(IconData i, String t, VoidCallback? f, {bool wa = false}) => Expanded(
          child: GestureDetector(
            onTap: f,
            child: Opacity(
              opacity: f == null ? 0.35 : 1,
              child: Column(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: wa ? _waG : B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: wa ? const Color(0xFF2C5A42) : B.line)),
                  child: Icon(i, color: wa ? _waF : B.gold2, size: 22),
                ),
                const SizedBox(height: 5),
                Text(t, style: TextStyle(color: B.dim, fontSize: 11.5)),
              ]),
            ),
          ),
        );
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        title: Text('${c.cat.isEmpty ? '' : '${catLabel(ct.$3, ct.$2)} · '}${_srcName[c.src] ?? ''} · ${_d(c.t)}', style: TextStyle(color: B.dim, fontSize: 12)),
        actions: [
          IconButton(onPressed: _edit, icon: Icon(Icons.edit_outlined, color: B.gold2)),
          IconButton(onPressed: _more, icon: Icon(Icons.more_vert_rounded, color: B.gold2)),
          closeX(context),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
        FlipCard(
          key: flipKey,
          canFlip: c.hasPhoto,
          front: CardFace(c: c, h: widget.h, big: true),
          back: PhotoSide(c: c, big: true),
        ),
        if (reading) Padding(padding: const EdgeInsets.only(top: 8), child: LinearProgressIndicator(color: B.gold, backgroundColor: B.line)),
        if (c.hasPhoto) Padding(padding: const EdgeInsets.only(top: 6), child: Center(child: Text('कार्ड पर टैप या खिसकाएँ — असली फ़ोटो देखें', style: TextStyle(color: B.dim, fontSize: 11.5)))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final p = await pickPhoto(context, square: true);
                if (p == null) return;
                c.avatar = p;
                await widget.h.save();
                setState(() {});
              },
              style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.line), padding: const EdgeInsets.symmetric(vertical: 10)),
              icon: const Icon(Icons.account_circle_outlined, size: 18),
              label: const Text('प्रोफ़ाइल फ़ोटो', style: TextStyle(fontSize: 12.5)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final p = await pickPhoto(context);
                if (p == null) return;
                c.photos.add(p);
                await widget.h.save();
                setState(() {});
              },
              style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.line), padding: const EdgeInsets.symmetric(vertical: 10)),
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('+ माल की फ़ोटो', style: TextStyle(fontSize: 12.5)),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          big(Icons.phone_outlined, 'कॉल', c.phone.isEmpty ? null : () => _callPick(), wa: true),
          big(Icons.chat_outlined, 'WhatsApp', c.phone.isEmpty ? null : () => waTo(c), wa: true),
          big(Icons.location_on_outlined, 'लोकेशन', c.addr.isEmpty && c.firm.isEmpty ? null : () => mapTo(c)),
          big(Icons.person_add_alt_1_outlined, 'फ़ोन में सेव', () => saveContact(c)),
          big(Icons.share_outlined, 'भेजें', () => shareCard(c)),
        ]),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: _toKhata,
          style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.goldDeep), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('उधार खाते में जोड़ें (सप्लायर / ग्राहक)', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (c.check)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: OutlinedButton.icon(
              onPressed: () async {
                c.check = false;
                await widget.h.save();
                setState(() {});
              },
              style: OutlinedButton.styleFrom(foregroundColor: B.ok, side: BorderSide(color: B.ok), padding: const EdgeInsets.symmetric(vertical: 12)),
              icon: const Icon(Icons.check_rounded),
              label: const Text('सब ठीक है — जाँच हो गई'),
            ),
          ),
        const SizedBox(height: 16),
        Text('अपना नोट', style: TextStyle(color: B.dim, fontSize: 12.5)),
        const SizedBox(height: 6),
        TextField(
          controller: note,
          maxLines: 3,
          minLines: 1,
          onChanged: (v) {
            c.note = v.trim();
            widget.h.save();
          },
          style: TextStyle(color: B.txt),
          decoration: const InputDecoration(hintText: 'जैसे सूट का माल अच्छा, 30 दिन उधार', isDense: true),
        ),
      ]),
    );
  }

  Future<void> _toKhata() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(14), child: Text('${c.title} को खाते में किस तरह जोड़ें?', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
          ListTile(leading: Icon(Icons.local_shipping_outlined, color: B.gold2), title: Text('सप्लायर (इनसे माल लेते हैं)', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 's')),
          ListTile(leading: Icon(Icons.person_outline_rounded, color: B.gold2), title: Text('ग्राहक (इन्हें माल देते हैं)', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 'c')),
        ]),
      ),
    );
    if (kind == null) return;
    final k = await Khata.load();
    final ph = c.mobile.isNotEmpty ? c.mobile : c.phone;
    final ex = ph.isEmpty ? null : k.list.where((x) => x.phone == ph).firstOrNull;
    if (!mounted) return;
    if (ex != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('ये नंबर पहले से खाते में है: ${ex.name}')));
      return;
    }
    final second = c.phones.where((p) => p != ph).firstOrNull ?? '';
    k.list.add(KCustomer(
      DateTime.now().microsecondsSinceEpoch.toString(),
      c.firm.isNotEmpty ? c.firm : c.name,
      ph,
      cat: kind,
      alias: [if (c.name.isNotEmpty && c.firm.isNotEmpty) c.name],
      x: {
        if (c.firm.isNotEmpty) 'firm': c.firm,
        if (second.isNotEmpty) 'phone2': second,
        if (c.email.isNotEmpty) 'email': c.email,
        if (c.addr.isNotEmpty || c.place.isNotEmpty) 'addr': [c.addr, if (!c.addr.contains(c.city)) c.place].where((e) => e.isNotEmpty).join(', '),
        if (c.gst.isNotEmpty) 'gst': c.gst,
      },
    ));
    await k.save();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ ${c.title} ${kind == 's' ? 'सप्लायर' : 'ग्राहक'} के रूप में खाते में जुड़ गए')));
  }

  Future<void> _callPick() async {
    if (c.phones.length == 1) return callTo(c.phone);
    final p = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final p in c.phones) ListTile(leading: Icon(Icons.phone_outlined, color: B.gold2), title: Text(_fmtPhone(p), style: TextStyle(color: B.txt)), subtitle: c.plabels[p] == null ? null : Text(c.plabels[p]!, style: TextStyle(color: B.dim)), onTap: () => Navigator.pop(s, p)),
        ]),
      ),
    );
    if (p != null) callTo(p);
  }
}

// ═════════════ छाँटें: कैटेगरी · शहर · कहाँ से · क्रम ═════════════
class _FilterSheet extends StatefulWidget {
  final Holder h;
  final String city, src, sort, cat;
  const _FilterSheet({required this.h, required this.city, required this.src, required this.sort, required this.cat});
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String city = widget.city, src = widget.src, sort = widget.sort, cat = widget.cat;

  int get _n => widget.h.cards
      .where((c) =>
          (cat.isEmpty || (cat == 'fav' ? c.fav : (cat == 'check' ? c.check : c.cat == cat))) &&
          (city.isEmpty || c.city == city) &&
          (src.isEmpty || c.src == src))
      .length;

  Widget _chips(List<(String, String)> o, String cur, void Function(String) on, {Map<String, int>? counts}) => Wrap(spacing: 7, runSpacing: 7, children: [
        for (final x in o)
          ChoiceChip(
            label: Text(counts != null && counts[x.$1] != null ? '${x.$2}  ${counts[x.$1]}' : x.$2),
            selected: cur == x.$1,
            showCheckmark: false,
            selectedColor: B.gold,
            backgroundColor: B.panel2,
            side: BorderSide(color: cur == x.$1 ? B.gold : B.line),
            labelStyle: TextStyle(color: cur == x.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600, fontSize: 12.5),
            onSelected: (_) => setState(() => on(cur == x.$1 && x.$1.isNotEmpty ? '' : x.$1)),
          ),
      ]);

  Widget _t(String s) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(s, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 14)));

  @override
  Widget build(BuildContext context) {
    final h = widget.h;
    final cities = h.cities;
    final srcCount = <String, int>{};
    for (final c in h.cards) {
      srcCount[c.src] = (srcCount[c.src] ?? 0) + 1;
    }
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Text('छाँटें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              city = '';
              src = '';
              sort = 'new';
              cat = '';
            }),
            child: Text('सब हटाएँ', style: TextStyle(color: B.dim)),
          ),
          closeX(context),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
        _t('📍 शहर'),
        if (cities.isEmpty)
          Text('अभी किसी कार्ड में शहर नहीं मिला', style: TextStyle(color: B.dim, fontSize: 12.5))
        else
          _chips([('', 'सभी शहर'), for (final c in cities) (c.$1, c.$1)], city, (v) => city = v, counts: {for (final c in cities) c.$1: c.$2}),
        _t('🗂️ कैटेगरी'),
        _chips([
          ('', 'सभी'),
          if (h.cards.any((c) => c.fav)) ('fav', '⭐ ख़ास'),
          if (h.cards.any((c) => c.check)) ('check', 'जाँचें'),
          for (final c in h.cats.where((c) => h.count(c.$1) > 0)) (c.$1, catLabel(c.$3, c.$2)),
        ], cat, (v) => cat = v, counts: {for (final c in h.cats) c.$1: h.count(c.$1)}),
        _t('📸 कहाँ से लिया'),
        _chips([('', 'सभी'), ('card', 'विज़िटिंग कार्ड'), ('bill', 'बिल बुक'), ('board', 'बोर्ड / होर्डिंग'), ('hand', 'हाथ से')], src, (v) => src = v, counts: srcCount),
        _t('↕ क्रम'),
        _chips([('new', 'नए पहले'), ('old', 'पुराने पहले'), ('az', 'नाम A→Z'), ('city', 'शहर के हिसाब से')], sort, (v) => sort = v.isEmpty ? 'new' : v),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, {'city': city, 'src': src, 'sort': sort, 'cat': cat}),
              style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: Text('✓ $_n कार्ड दिखाएँ', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════ Excel में निकालें ═════════════
Future<File> exportExcel(List<VCard> l, Holder h) async {
  final x = xl.Excel.createExcel();
  final name = x.getDefaultSheet() ?? 'Sheet1';
  final sh = x[name];
  const head = ['दुकान / फ़र्म', 'नाम', 'पद', 'मोबाइल 1', 'मोबाइल 2', 'मोबाइल 3', 'पता', 'इलाका', 'शहर', 'पिन', 'GST', 'ईमेल', 'वेबसाइट', 'काम', 'कैटेगरी', 'कहाँ से', 'नोट', 'जोड़ा'];
  sh.appendRow([for (final t in head) xl.TextCellValue(t)]);
  for (var i = 0; i < head.length; i++) {
    sh.cell(xl.CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0)).cellStyle = xl.CellStyle(bold: true);
  }
  String ph(VCard c, int i) => i < c.phones.length ? '${_fmtPhone(c.phones[i])}${c.plabels[c.phones[i]] != null ? ' (${c.plabels[c.phones[i]]})' : ''}' : '';
  for (final c in l) {
    sh.appendRow([
      for (final v in [
        c.firm, c.name, c.role, ph(c, 0), ph(c, 1), ph(c, 2), c.addr, c.area, c.city, c.pin, c.gst, c.email, c.web, c.work, //
        c.cat.isEmpty ? '' : h.cat(c.cat).$2, _srcName[c.src] ?? '', c.note, _d(c.t),
      ])
        xl.TextCellValue(v),
    ]);
  }
  for (var i = 0; i < head.length; i++) {
    sh.setColumnWidth(i, i == 6 ? 40 : (i == 0 ? 28 : 18));
  }
  final bytes = x.save()!;
  final dir = await getTemporaryDirectory();
  final now = DateTime.now();
  final f = File('${dir.path}/कार्ड_होल्डर_${now.day}-${now.month}-${now.year}.xlsx');
  await f.writeAsBytes(bytes);
  return f;
}


// ═════════════ श्रेणियाँ सजाएँ (कार्ड होल्डर) ═════════════
class _CatManager extends StatefulWidget {
  final Holder h;
  const _CatManager({required this.h});
  @override
  State<_CatManager> createState() => _CatManagerState();
}

class _CatManagerState extends State<_CatManager> {
  Holder get h => widget.h;

  Future<String?> _ask(String title, String init) async {
    final t = TextEditingController(text: init);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text(title, style: TextStyle(color: B.gold2)),
        content: TextField(controller: t, autofocus: true, style: TextStyle(color: B.txt), decoration: const InputDecoration(hintText: 'जैसे पैकिंग, थोक वाले')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('रद्द करें', style: TextStyle(color: B.dim))),
          FilledButton(onPressed: () => Navigator.pop(d, t.text.trim().isNotEmpty), style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold), child: const Text('सेव')),
        ],
      ),
    );
    return ok == true ? t.text.trim() : null;
  }

  Future<void> _edit(int i) async {
    final c = h.cats[i];
    final used = h.count(c.$1) > 0;
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.edit_outlined, color: B.gold2), title: Text('नाम बदलें', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(b, 'r')),
          ListTile(leading: Icon(Icons.photo_library_outlined, color: B.gold2), title: Text('फ़ोटो लगाएँ', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(b, 'p')),
          if (c.$3.startsWith('/')) ListTile(leading: Icon(Icons.hide_image_outlined, color: B.dim), title: Text('फ़ोटो हटाएँ', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(b, 'x')),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: used ? B.dim : Colors.redAccent),
            title: Text(used ? 'पहले इसके कार्ड दूसरी कैटेगरी में डालें' : 'कैटेगरी हटाएँ', style: TextStyle(color: used ? B.dim : Colors.redAccent)),
            onTap: used ? null : () => Navigator.pop(b, 'd'),
          ),
        ]),
      ),
    );
    if (r == 'r') {
      final n = await _ask('नया नाम', c.$2);
      if (n != null) h.cats[i] = (c.$1, n, c.$3);
    } else if (r == 'p') {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 300, maxHeight: 300);
      if (x != null) {
        final dir = await getApplicationDocumentsDirectory();
        final f = await File(x.path).copy('${dir.path}/hcat_${c.$1}_${DateTime.now().millisecondsSinceEpoch}.jpg');
        h.cats[i] = (c.$1, c.$2, f.path);
      }
    } else if (r == 'x') {
      final def = kHolderCats.where((k) => k.$1 == c.$1).firstOrNull;
      h.cats[i] = (c.$1, c.$2, def?.$3 ?? '📂');
    } else if (r == 'd') {
      h.cats.removeAt(i);
    }
    await h.save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('कैटेगरी सजाएँ', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 17)),
          Text('☰ पकड़कर ऊपर-नीचे करें = आगे-पीछे', style: TextStyle(color: B.dim, fontSize: 11.5)),
        ]),
        actions: [closeX(context)],
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
        buildDefaultDragHandles: false,
        itemCount: h.cats.length,
        footer: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: InkWell(
            onTap: () async {
              final n = await _ask('नई कैटेगरी', '');
              if (n == null) return;
              setState(() => h.cats.insert(h.cats.length, ('u${DateTime.now().millisecondsSinceEpoch}', n, '📂')));
              await h.save();
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
              child: Text('＋ नई कैटेगरी', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
        onReorder: (a, b) async {
          if (b > a) b--;
          final c = h.cats.removeAt(a);
          h.cats.insert(b, c);
          setState(() {});
          await h.save();
        },
        itemBuilder: (_, i) {
          final c = h.cats[i];
          return Container(
            key: ValueKey(c.$1),
            margin: const EdgeInsets.only(bottom: 7),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
            child: ListTile(
              leading: Row(mainAxisSize: MainAxisSize.min, children: [
                ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.drag_indicator_rounded, color: B.dim))),
                Container(width: 36, height: 36, alignment: Alignment.center, decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(10)), child: catIcon(c.$3, size: 20)),
              ]),
              title: Text(c.$2, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${h.count(c.$1)}', style: TextStyle(color: B.dim)),
                IconButton(onPressed: () => _edit(i), icon: Icon(Icons.edit_outlined, color: B.gold2, size: 20)),
              ]),
            ),
          );
        },
      ),
    );
  }
}
