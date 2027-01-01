import 'dart:io';
import 'dart:math' as math;
import 'package:android_intent_plus/android_intent.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'card.dart';
import 'holder_data.dart';
import 'sheet.dart';
import 'theme.dart';

const _srcs = [('card', 'विज़िटिंग कार्ड'), ('bill', 'बिल बुक'), ('board', 'बोर्ड / होर्डिंग')];
const _srcName = {'card': 'विज़िटिंग कार्ड से', 'bill': 'बिल बुक से', 'board': 'बोर्ड / होर्डिंग से', 'hand': 'हाथ से लिखा'};
const _waG = Color(0xFF1D3B2C), _waF = Color(0xFFBFE8CF);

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
  final q = [c.firm, c.addr].where((e) => e.isNotEmpty).join(', ');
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
    if (!mounted) return;
    setState(() {
      h = n;
      ready = true;
    });
  }

  void _menu(bool v) {
    setState(() => menu = v);
    v ? fabA.forward() : fabA.reverse();
  }

  List<VCard> get _list {
    var l = h.cards.where((c) => cat.isEmpty || (cat == 'fav' ? c.fav : (cat == 'check' ? c.check : c.cat == cat))).toList();
    if (q.isNotEmpty) {
      final s = q.toLowerCase();
      l = h.cards.where((c) => c.search.contains(s)).toList();
    }
    l.sort((a, b) => b.t.compareTo(a.t));
    return l;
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
    final usedCats = h.cats.where((c) => h.count(c.$1) > 0).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text('कार्ड होल्डर', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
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
              ListView(padding: const EdgeInsets.only(bottom: 110), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => q = v.trim()),
                    style: TextStyle(color: B.txt),
                    decoration: InputDecoration(hintText: 'नाम, दुकान, नंबर या शहर से खोजें', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: B.dim)),
                  ),
                ),
                SizedBox(
                  height: 38,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
                    _chip('सभी', h.cards.length, cat.isEmpty, () => setState(() => cat = '')),
                    if (checkN > 0) _chip('जाँचें', checkN, cat == 'check', () => setState(() => cat = 'check'), warn: true),
                    if (h.cards.any((c) => c.fav)) _chip('⭐ ख़ास', h.cards.where((c) => c.fav).length, cat == 'fav', () => setState(() => cat = 'fav')),
                    for (final c in usedCats) _chip(c.$2, h.count(c.$1), cat == c.$1, () => setState(() => cat = c.$1)),
                  ]),
                ),
                InkWell(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CardScreen())),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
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
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(30, 50, 30, 0),
                    child: Column(children: [
                      Icon(Icons.style_outlined, size: 56, color: B.goldDeep),
                      const SizedBox(height: 12),
                      Text(
                        q.isNotEmpty ? 'कुछ नहीं मिला' : 'अभी कोई कार्ड नहीं।\nनीचे + दबाएँ और किसी भी विज़िटिंग कार्ड, बिल बुक या दुकान के बोर्ड की फ़ोटो खींचें — सब अपने आप भर जाएगा।',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: B.dim, height: 1.6),
                      ),
                    ]),
                  ),
                for (final c in list)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: FlipCard(
                      key: ValueKey(c.id),
                      front: CardFace(c: c, h: h, onOpen: () => _open(c), onCat: () => _moveCat(c)),
                      back: PhotoSide(c: c, onOpen: () => _open(c)),
                      canFlip: c.hasPhoto,
                      onTapNoFlip: () => _open(c),
                      onLong: () => _moveCat(c),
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

  Widget _chip(String t, int n, bool on, VoidCallback onTap, {bool warn = false}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: on ? B.gold.withValues(alpha: 0.16) : null,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: on ? B.gold : (warn ? const Color(0xFFE5A23B) : B.line), width: on ? 1.4 : 1.1),
            ),
            child: Row(children: [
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
      ),
      child: Stack(children: [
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
            if (c.phones.isNotEmpty) line(Icons.phone_outlined, c.phones.take(big ? 3 : 2).map(_fmtPhone).join(' · ')),
            line(Icons.location_on_outlined, c.addr),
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
                    child: Text(c.cat.isEmpty ? '+ कैटेगरी' : '${ct.$3} ${ct.$2}', style: TextStyle(color: L.text, fontSize: 10.5, fontWeight: FontWeight.w700)),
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
      onLongPress: widget.onLong,
      onHorizontalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0).abs() > 200) flip();
      },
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
              Container(width: 38, height: 38, alignment: Alignment.center, decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(11)), child: Text(e, style: const TextStyle(fontSize: 18))),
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

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cs = await availableCameras();
      final back = cs.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cs.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await c.initialize();
      await c.setFlashMode(FlashMode.off);
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      if (!mounted) return;
      setState(() => cam = c);
    } catch (e) {
      if (mounted) setState(() => err = 'कैमरा नहीं खुला। सेटिंग में बोलो को कैमरे की अनुमति दें।');
    }
  }

  @override
  void dispose() {
    cam?.dispose();
    super.dispose();
  }

  Future<void> _shoot() async {
    final c = cam;
    if (c == null || busy) return;
    setState(() => busy = true);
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
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('फ़ोटो नहीं बनी, फिर से दबाएँ')));
    }
    if (mounted) setState(() => busy = false);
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
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 92);
    if (x == null) return;
    setState(() => busy = true);
    final path = await _keepPhoto(x.path);
    final r = await CardOcr.read(path, src: src);
    r.photos = [path];
    if (mounted) setState(() => busy = false);
    await _review(r);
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
  late final phones = TextEditingController(text: c.phones.join(', '));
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
    c.phones = CardOcr.phonesIn(phones.text);
    if (c.phones.isEmpty) {
      c.phones = phones.text.split(RegExp(r'[,/]')).map((e) => e.replaceAll(RegExp(r'\D'), '')).where((e) => e.length >= 6).toList();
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
            suffixIcon: autoF.contains(key) ? Padding(padding: const EdgeInsets.only(right: 10, top: 12), child: Text('✓ अपने आप', style: TextStyle(color: B.ok, fontSize: 11, fontWeight: FontWeight.w700))) : null,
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
        if (ph.isNotEmpty)
          SizedBox(
            height: 80,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final p in ph)
                Padding(padding: const EdgeInsets.only(right: 8), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(p), height: 80, fit: BoxFit.cover))),
              if (widget.fromCam)
                GestureDetector(
                  onTap: () {
                    _apply();
                    Navigator.pop(context, 'back');
                  },
                  child: Container(
                    width: 96,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: B.goldDeep)),
                    child: Text('+ पीछे की\nफ़ोटो', textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
            ]),
          ),
        if (ph.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5, bottom: 10), child: Text('असली फ़ोटो भी साथ में रहेगी — कार्ड पलटने पर दिखेगी', style: TextStyle(color: B.dim, fontSize: 11.5))),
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
        _f(phones, 'मोबाइल (एक से ज़्यादा हों तो , लगाएँ)', 'phones', kb: TextInputType.phone),
        _f(addr, 'पता', 'addr', lines: 2),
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
              label: Text('${ct.$3} ${ct.$2}'),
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
        title: Text('${c.cat.isEmpty ? '' : '${ct.$3} ${ct.$2} · '}${_srcName[c.src] ?? ''} · ${_d(c.t)}', style: TextStyle(color: B.dim, fontSize: 12)),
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
        const SizedBox(height: 16),
        Row(children: [
          big(Icons.phone_outlined, 'कॉल', c.phone.isEmpty ? null : () => _callPick(), wa: true),
          big(Icons.chat_outlined, 'WhatsApp', c.phone.isEmpty ? null : () => waTo(c), wa: true),
          big(Icons.location_on_outlined, 'लोकेशन', c.addr.isEmpty && c.firm.isEmpty ? null : () => mapTo(c)),
          big(Icons.person_add_alt_1_outlined, 'फ़ोन में सेव', () => saveContact(c)),
          big(Icons.share_outlined, 'भेजें', () => shareCard(c)),
        ]),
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

  Future<void> _callPick() async {
    if (c.phones.length == 1) return callTo(c.phone);
    final p = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final p in c.phones) ListTile(leading: Icon(Icons.phone_outlined, color: B.gold2), title: Text(_fmtPhone(p), style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, p)),
        ]),
      ),
    );
    if (p != null) callTo(p);
  }
}
