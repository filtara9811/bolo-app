import 'dart:io';
import 'package:flutter/material.dart';
import 'card.dart';
import 'holder.dart';
import 'holder_data.dart';
import 'theme.dart';

/// कार्ड दिखाने के 5 तरीके
const kViews = [('banner', 'बैनर', Icons.view_agenda_outlined), ('big', 'बड़ी फ़ोटो', Icons.crop_portrait_rounded), ('list', 'लिस्ट', Icons.view_list_rounded), ('grid', 'ग्रिड', Icons.grid_view_rounded), ('flip', 'पलटने वाला', Icons.flip_rounded)];

CardLook lookOf(VCard c) => kLooks[const [0, 2, 4, 3, 1][c.id.codeUnits.fold(0, (a, b) => a + b) % 5]];

String catLabel(String e, String n) => e.startsWith('/') ? n : '$e $n';

/// श्रेणी का निशान — emoji या फ़ोटो
Widget catIcon(String e, {double size = 18}) => e.startsWith('/') && File(e).existsSync()
    ? ClipOval(child: Image.file(File(e), width: size + 2, height: size + 2, fit: BoxFit.cover))
    : Text(e, style: TextStyle(fontSize: size * 0.85));

List<BoxShadow> get _shadow => [
      BoxShadow(color: Colors.black.withValues(alpha: B.dark ? 0.5 : 0.10), blurRadius: 6, offset: const Offset(0, 3)),
      BoxShadow(color: Colors.black.withValues(alpha: B.dark ? 0.45 : 0.16), blurRadius: 24, spreadRadius: -6, offset: const Offset(0, 14)),
    ];

/// गोल प्रोफ़ाइल फ़ोटो (न हो तो पहला अक्षर)
class Avatar extends StatelessWidget {
  final VCard c;
  final double size;
  final double border;
  const Avatar(this.c, {super.key, this.size = 56, this.border = 3});
  @override
  Widget build(BuildContext context) {
    final L = lookOf(c);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: L.light ? [const Color(0xFFD6B25E), const Color(0xFFF0D999)] : L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: B.dark ? B.panel : Colors.white, width: border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: c.hasAvatar
          ? Image.file(File(c.avatar), fit: BoxFit.cover, width: size, height: size)
          : Text(c.title.characters.first.toUpperCase(), style: TextStyle(color: L.light ? const Color(0xFF3A2806) : Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4)),
    );
  }
}

/// फ़ोटो की पट्टी (2-3 फ़ोटो एक साथ), नीचे हल्की छाया
class PhotoStrip extends StatelessWidget {
  final VCard c;
  final double height;
  final int max;
  const PhotoStrip(this.c, {super.key, this.height = 96, this.max = 3});
  @override
  Widget build(BuildContext context) {
    final ph = c.pics;
    final L = lookOf(c);
    return SizedBox(
      height: height,
      child: Stack(fit: StackFit.expand, children: [
        if (ph.isEmpty)
          DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(colors: L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight)),
            child: Align(alignment: const Alignment(0.85, 0), child: Icon(Icons.storefront_outlined, size: height * 0.55, color: L.accent.withValues(alpha: 0.25))),
          )
        else
          Row(children: [
            for (var i = 0; i < ph.length && i < max; i++) ...[
              if (i > 0) Container(width: 2, color: B.dark ? B.panel : Colors.white),
              Expanded(flex: i == 0 && ph.length > 1 ? 6 : 5, child: Image.file(File(ph[i]), fit: BoxFit.cover, height: height, cacheHeight: (height * 3).round())),
            ],
          ]),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.45, 1], colors: [Colors.transparent, Color(0x73000000)]))),
        if (ph.length > 1)
          Positioned(
            right: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
              child: Text('📷 ${ph.length}', style: const TextStyle(color: Colors.white, fontSize: 10.5)),
            ),
          ),
      ]),
    );
  }
}

Widget _act(IconData i, VoidCallback? f, {bool wa = false, double s = 34}) => GestureDetector(
      onTap: f,
      child: Opacity(
        opacity: f == null ? 0.35 : 1,
        child: Container(
          width: s,
          height: s,
          margin: const EdgeInsets.only(left: 7),
          decoration: BoxDecoration(color: wa ? (B.dark ? const Color(0xFF1D3B2C) : const Color(0xFFE3F4E9)) : B.panel2, borderRadius: BorderRadius.circular(11)),
          child: Icon(i, size: s * 0.48, color: wa ? (B.dark ? const Color(0xFFBFE8CF) : const Color(0xFF1F6B3D)) : B.gold2),
        ),
      ),
    );

Widget _line(IconData i, String t, {int lines = 2}) => t.isEmpty
    ? const SizedBox()
    : Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 14, color: B.gold2),
          const SizedBox(width: 7),
          Expanded(child: Text(t, maxLines: lines, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontSize: 12, height: 1.3))),
        ]),
      );

Widget _catTag(Holder h, VCard c, VoidCallback? onCat) {
  final ct = h.cat(c.cat);
  return GestureDetector(
    onTap: onCat,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(color: B.gold.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (c.cat.isNotEmpty) ...[catIcon(ct.$3, size: 12), const SizedBox(width: 4)],
        Text(c.cat.isEmpty ? '+ कैटेगरी' : ct.$2, style: TextStyle(color: B.gold2, fontSize: 10.5, fontWeight: FontWeight.w800)),
        if (c.check) ...[const SizedBox(width: 6), const Text('• जाँचें', style: TextStyle(color: Color(0xFFE5A23B), fontSize: 10, fontWeight: FontWeight.w800))],
      ]),
    ),
  );
}

String _phones(VCard c, int n) => c.phones.take(n).map((p) => p.length == 10 ? '+91 ${p.substring(0, 5)} ${p.substring(5)}' : p).join(' · ') + (c.phones.length > n ? '  +${c.phones.length - n}' : '');

// ═════════════ A · बैनर + प्रोफ़ाइल (मुख्य) ═════════════
class BannerCard extends StatelessWidget {
  final VCard c;
  final Holder h;
  final VoidCallback onOpen, onCat;
  const BannerCard({super.key, required this.c, required this.h, required this.onOpen, required this.onCat});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onCat,
      child: Container(
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: B.line), boxShadow: _shadow),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(clipBehavior: Clip.none, children: [
            PhotoStrip(c, height: 92),
            Positioned(left: 12, bottom: -26, child: Avatar(c, size: 54)),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(76, 6, 12, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontSize: 15.5, fontWeight: FontWeight.w800)),
                  if (c.person.isNotEmpty) Text(c.person, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 11.5)),
                ]),
              ),
              if (c.fav) Icon(Icons.star_rounded, color: B.gold, size: 18),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (c.phones.isNotEmpty) _line(Icons.phone_outlined, _phones(c, 2), lines: 1),
              _line(Icons.location_on_outlined, [c.addr, if (c.city.isNotEmpty && !c.addr.contains(c.city)) c.city].where((e) => e.isNotEmpty).join(', ')),
              const SizedBox(height: 8),
              Row(children: [
                _catTag(h, c, onCat),
                const Spacer(),
                _act(Icons.phone_outlined, c.phone.isEmpty ? null : () => callTo(c.phone)),
                _act(Icons.chat_outlined, c.phone.isEmpty ? null : () => waTo(c), wa: true),
                _act(Icons.location_on_outlined, c.addr.isEmpty && c.city.isEmpty ? null : () => mapTo(c)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ═════════════ B · बड़ी फ़ोटो ═════════════
class BigCard extends StatefulWidget {
  final VCard c;
  final Holder h;
  final VoidCallback onOpen, onCat;
  const BigCard({super.key, required this.c, required this.h, required this.onOpen, required this.onCat});
  @override
  State<BigCard> createState() => _BigCardState();
}

class _BigCardState extends State<BigCard> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final ph = c.pics;
    final L = lookOf(c);
    return GestureDetector(
      onTap: widget.onOpen,
      onLongPress: widget.onCat,
      child: Container(
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(20), border: Border.all(color: B.line), boxShadow: _shadow),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 190,
            child: Stack(fit: StackFit.expand, children: [
              if (ph.isEmpty)
                DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight)))
              else
                PageView.builder(
                  itemCount: ph.length,
                  onPageChanged: (v) => setState(() => i = v),
                  itemBuilder: (_, k) => Image.file(File(ph[k]), fit: BoxFit.cover, cacheHeight: 600),
                ),
              const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.4, 1], colors: [Colors.transparent, Color(0xB3000000)])))),
              if (ph.length > 1)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                    child: Text('${i + 1} / ${ph.length}', style: const TextStyle(color: Colors.white, fontSize: 10.5)),
                  ),
                ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: IgnorePointer(
                  child: Row(children: [
                    Avatar(c, size: 46, border: 2.5),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 6)])),
                        Text([c.name, c.place].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (ph.length > 1)
                Row(children: [
                  for (var k = 0; k < ph.length && k < 6; k++)
                    Container(width: 7, height: 7, margin: const EdgeInsets.only(right: 5), decoration: BoxDecoration(shape: BoxShape.circle, color: k == i ? B.gold : B.line)),
                ]),
              if (c.phones.isNotEmpty) _line(Icons.phone_outlined, _phones(c, 2), lines: 1),
              if (c.work.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(c.work, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 11.5))),
              const SizedBox(height: 8),
              Row(children: [
                _catTag(widget.h, c, widget.onCat),
                const Spacer(),
                _act(Icons.phone_outlined, c.phone.isEmpty ? null : () => callTo(c.phone)),
                _act(Icons.chat_outlined, c.phone.isEmpty ? null : () => waTo(c), wa: true),
                _act(Icons.location_on_outlined, c.addr.isEmpty && c.city.isEmpty ? null : () => mapTo(c)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ═════════════ C · छोटी लिस्ट ═════════════
class ListCard extends StatelessWidget {
  final VCard c;
  final Holder h;
  final VoidCallback onOpen, onCat;
  const ListCard({super.key, required this.c, required this.h, required this.onOpen, required this.onCat});
  @override
  Widget build(BuildContext context) {
    final ph = c.pics;
    final L = lookOf(c);
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onCat,
      child: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line), boxShadow: _shadow),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 76,
              height: 76,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: ph.isEmpty ? LinearGradient(colors: L.bg) : null,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, 3))],
              ),
              child: ph.isEmpty ? Icon(Icons.storefront_outlined, color: L.accent.withValues(alpha: 0.5)) : Image.file(File(ph.first), fit: BoxFit.cover, cacheWidth: 240),
            ),
            Positioned(right: -6, bottom: -6, child: Avatar(c, size: 28, border: 2)),
          ]),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontSize: 14.5, fontWeight: FontWeight.w800)),
              Text([c.name, c.place].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 11.5)),
              const SizedBox(height: 6),
              Row(children: [
                Flexible(child: _catTag(h, c, onCat)),
                const Spacer(),
                _act(Icons.phone_outlined, c.phone.isEmpty ? null : () => callTo(c.phone), s: 30),
                _act(Icons.chat_outlined, c.phone.isEmpty ? null : () => waTo(c), wa: true, s: 30),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ═════════════ D · ग्रिड ═════════════
class GridCard extends StatelessWidget {
  final VCard c;
  final Holder h;
  final VoidCallback onOpen, onCat;
  const GridCard({super.key, required this.c, required this.h, required this.onOpen, required this.onCat});
  @override
  Widget build(BuildContext context) {
    final ph = c.pics;
    final L = lookOf(c);
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onCat,
      child: Container(
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line), boxShadow: _shadow),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
              ph.isEmpty
                  ? DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: L.bg, begin: Alignment.topLeft, end: Alignment.bottomRight)))
                  : Image.file(File(ph.first), fit: BoxFit.cover, cacheWidth: 400),
              if (ph.length > 1)
                Positioned(
                  right: 7,
                  top: 7,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(9)),
                    child: Text('📷 ${ph.length}', style: const TextStyle(color: Colors.white, fontSize: 10)),
                  ),
                ),
              Positioned(right: 8, bottom: -16, child: Avatar(c, size: 34, border: 2.5)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(right: 30), child: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontSize: 13, fontWeight: FontWeight.w800))),
              Text(c.place.isNotEmpty ? c.place : (c.name.isNotEmpty ? c.name : ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 10.5)),
              const SizedBox(height: 6),
              Row(children: [
                Transform.translate(offset: const Offset(-7, 0), child: _act(Icons.phone_outlined, c.phone.isEmpty ? null : () => callTo(c.phone), s: 28)),
                Transform.translate(offset: const Offset(-7, 0), child: _act(Icons.chat_outlined, c.phone.isEmpty ? null : () => waTo(c), wa: true, s: 28)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
