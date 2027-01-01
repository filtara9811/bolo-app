part of 'patti.dart';

// ═════════════ पॉपअप में कार्ड खोज — किसी भी ऐप के ऊपर से कॉल ═════════════
class _PopCards extends StatefulWidget {
  final VoidCallback onClose, onApps;
  final void Function(bool up) onKeyboard;
  const _PopCards({required this.onClose, required this.onApps, required this.onKeyboard});
  @override
  State<_PopCards> createState() => _PopCardsState();
}

class _PopCardsState extends State<_PopCards> {
  Holder h = Holder();
  bool ready = false;
  String q = '', cat = '', city = '';
  String? open;
  final qc = TextEditingController();

  @override
  void initState() {
    super.initState();
    Holder.load().then((n) {
      if (mounted) {
        setState(() {
          h = n;
          ready = true;
        });
      }
    });
  }

  String _fp(String p) => p.length == 10 ? '${p.substring(0, 5)} ${p.substring(5)}' : p;

  Future<void> _go(String url, {String? action}) async {
    if (await Native.view(url, action: action)) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return Center(child: CircularProgressIndicator(color: B.gold, strokeWidth: 2));
    final s = q.toLowerCase();
    final list = h.cards.where((c) => (cat.isEmpty || c.cat == cat) && (city.isEmpty || c.city == city) && (s.isEmpty || c.search.contains(s))).toList()
      ..sort((a, b) => s.isEmpty ? b.t.compareTo(a.t) : a.title.compareTo(b.title));
    final cats = h.cats.where((c) => h.count(c.$1) > 0).toList();
    final cities = h.cities.take(8).toList();
    Widget chip(String t, bool on, VoidCallback f) => GestureDetector(
          onTap: f,
          child: Container(
            margin: EdgeInsets.only(right: 5),
            padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: on ? B.gold.withValues(alpha: 0.18) : null, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? B.gold : _edge)),
            child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: on ? B.gold2 : _ink)),
          ),
        );
    return Column(children: [
      Row(children: [
        GestureDetector(onTap: widget.onApps, child: BoloLogo(size: 30)),
        SizedBox(width: 7),
        Expanded(
          child: GestureDetector(
            onTap: widget.onApps,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('कार्ड होल्डर ⌄', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
              Text('${h.cards.length} कार्ड', style: TextStyle(fontSize: 10.5, color: _muted)),
            ]),
          ),
        ),
        GestureDetector(
          onTap: widget.onClose,
          child: Container(width: 30, height: 30, decoration: BoxDecoration(color: _soft, shape: BoxShape.circle), child: Icon(Icons.close_rounded, size: 17, color: _brown)),
        ),
      ]),
      SizedBox(height: 8),
      Container(
        height: 40,
        padding: EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Row(children: [
          Icon(Icons.search_rounded, size: 18, color: _muted),
          SizedBox(width: 6),
          Expanded(
            child: Focus(
              onFocusChange: widget.onKeyboard,
              child: TextField(
                controller: qc,
                onChanged: (v) => setState(() => q = v.trim()),
                style: TextStyle(fontSize: 13, color: _ink),
                decoration: InputDecoration(
                  hintText: 'नाम, दुकान, नंबर, शहर…',
                  hintStyle: TextStyle(fontSize: 12.5, color: _muted),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
          if (q.isNotEmpty)
            GestureDetector(
              onTap: () => setState(() {
                q = '';
                qc.clear();
              }),
              child: Icon(Icons.close_rounded, size: 16, color: _muted),
            ),
        ]),
      ),
      if (cats.isNotEmpty || cities.isNotEmpty) ...[
        SizedBox(height: 6),
        SizedBox(
          height: 26,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in cities) chip('📍 ${c.$1}', city == c.$1, () => setState(() => city = city == c.$1 ? '' : c.$1)),
            for (final c in cats) chip(catLabel(c.$3, c.$2), cat == c.$1, () => setState(() => cat = cat == c.$1 ? '' : c.$1)),
          ]),
        ),
      ],
      SizedBox(height: 4),
      Expanded(
        child: list.isEmpty
            ? Center(child: Text(h.cards.isEmpty ? 'अभी कोई कार्ड नहीं।\nऐप में कार्ड होल्डर से फ़ोटो खींचें।' : 'कुछ नहीं मिला', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _muted, height: 1.5)))
            : ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  final isOpen = open == c.id;
                  return GestureDetector(
                    onTap: () => setState(() => open = isOpen ? null : c.id),
                    child: Container(
                      margin: EdgeInsets.only(top: 6),
                      padding: EdgeInsets.fromLTRB(10, 8, 6, 8),
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: isOpen ? B.goldDeep : _edge),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 8, offset: Offset(0, 3))],
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _onCard)),
                              Text([c.name, c.place].where((e) => e.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: _muted)),
                            ]),
                          ),
                          _act(Icons.phone_outlined, c.phone.isEmpty ? null : () => _go('tel:${c.phone}', action: 'android.intent.action.DIAL')),
                          _act(Icons.chat_outlined, c.phone.isEmpty ? null : () => _go('https://wa.me/${(c.mobile.isNotEmpty ? c.mobile : c.phone).length == 10 ? '91' : ''}${c.mobile.isNotEmpty ? c.mobile : c.phone}'), wa: true),
                        ]),
                        if (isOpen) ...[
                          SizedBox(height: 6),
                          for (final p in c.phones)
                            GestureDetector(
                              onTap: () => _go('tel:$p', action: 'android.intent.action.DIAL'),
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 3),
                                child: Row(children: [
                                  Icon(Icons.phone_outlined, size: 13, color: B.gold2),
                                  SizedBox(width: 6),
                                  Text(_fp(p), style: TextStyle(fontSize: 12.5, color: _onCard, fontWeight: FontWeight.w600)),
                                  if (c.plabels[p] != null) Text('  · ${c.plabels[p]}', style: TextStyle(fontSize: 11, color: _muted)),
                                ]),
                              ),
                            ),
                          if (c.addr.isNotEmpty || c.place.isNotEmpty)
                            GestureDetector(
                              onTap: () => _go('geo:0,0?q=${Uri.encodeComponent([c.firm, c.addr, c.city].where((e) => e.isNotEmpty).join(', '))}'),
                              child: Padding(
                                padding: EdgeInsets.only(top: 3),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Icon(Icons.location_on_outlined, size: 13, color: B.gold2),
                                  SizedBox(width: 6),
                                  Expanded(child: Text(c.addr.isEmpty ? c.place : c.addr, style: TextStyle(fontSize: 11.5, color: _onCard))),
                                  Text('नक्शा ›', style: TextStyle(fontSize: 11, color: B.gold2, fontWeight: FontWeight.w700)),
                                ]),
                              ),
                            ),
                          if (c.note.isNotEmpty) Padding(padding: EdgeInsets.only(top: 4), child: Text('📝 ${c.note}', style: TextStyle(fontSize: 11, color: _muted))),
                        ],
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _act(IconData i, VoidCallback? f, {bool wa = false}) => GestureDetector(
        onTap: f,
        child: Opacity(
          opacity: f == null ? 0.3 : 1,
          child: Container(
            width: 32,
            height: 32,
            margin: EdgeInsets.only(left: 5),
            decoration: BoxDecoration(color: wa ? _m(0xFF1D3B2C, 0xFFE3F4E9) : _soft, borderRadius: BorderRadius.circular(10)),
            child: Icon(i, size: 16, color: wa ? _m(0xFFBFE8CF, 0xFF1F6B3D) : B.gold2),
          ),
        ),
      );
}
