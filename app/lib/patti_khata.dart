part of 'patti.dart';

// ═════════════ पॉपअप के अंदर पूरा खाता — ऐप नहीं खुलता ═════════════
enum _KP { list, cust, entry, detail, add, rems, pend, qr, voice, remSet }

class _PopKhata extends StatefulWidget {
  final VoidCallback onClose; // पॉपअप छोटा करें
  final VoidCallback onApps; // ऐप बदलें
  final void Function(bool up) onKeyboard; // कीबोर्ड आए तो पॉपअप ऊपर
  const _PopKhata({super.key, required this.onClose, required this.onApps, required this.onKeyboard});
  @override
  State<_PopKhata> createState() => _PopKhataState();
}

class _PopKhataState extends State<_PopKhata> {
  Khata k = Khata();
  Wallet w = Wallet();
  bool ready = false;
  _KP pg = _KP.list;
  final back = <_KP>[];
  String tab = 'c';
  bool searching = false;
  String q = '';
  KCustomer? c;
  KEntry? e;
  // एंट्री
  String kind = 'u';
  String expr = '';
  int dayOff = 0;
  KEntry? editing;
  String newName = '';
  final noteC = TextEditingController();
  // नया खाता
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  String cat = 'c';
  // आवाज़
  String heard = '';
  bool listening = false;
  String voiceFor = 'entry';
  // सूचना
  String toast = '';
  Timer? _toastT, _tick;
  KPending? pick;
  final searchC = TextEditingController();

  static bool startRems = false; // पट्टी की 🔔 से खुला

  void showRems() {
    back
      ..clear()
      ..add(_KP.list);
    setState(() => pg = _KP.rems);
  }

  @override
  void initState() {
    super.initState();
    if (startRems) {
      startRems = false;
      back.add(_KP.list);
      pg = _KP.rems;
    }
    _load();
    _tick = Timer.periodic(Duration(seconds: 5), (_) {
      if (pg == _KP.list && !searching) _load();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _toastT?.cancel();
    Native.stopListen();
    super.dispose();
  }

  Future<void> _load() async {
    final nk = await Khata.load();
    final nw = await Wallet.load();
    if (!mounted) return;
    setState(() {
      k = nk;
      w = nw;
      ready = true;
    });
  }

  void _say(String t) {
    _toastT?.cancel();
    setState(() => toast = t);
    _toastT = Timer(Duration(milliseconds: 2800), () {
      if (mounted) setState(() => toast = '');
    });
  }

  void _go(_KP p) {
    FocusScope.of(context).unfocus();
    widget.onKeyboard(false);
    setState(() {
      back.add(pg);
      pg = p;
    });
  }

  void _back() {
    FocusScope.of(context).unfocus();
    widget.onKeyboard(false);
    if (listening) Native.stopListen();
    if (back.isEmpty) {
      widget.onClose();
      return;
    }
    setState(() {
      pg = back.removeLast();
      listening = false;
    });
  }

  void _home() {
    back.clear();
    setState(() => pg = _KP.list);
  }

  String get _shop => w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';

  // ───── बनावट के छोटे हिस्से ─────
  Widget _top({Widget? lead, required String title, String sub = '', List<Widget> acts = const []}) => Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Row(children: [
          if (pg != _KP.list)
            GestureDetector(
              onTap: _back,
              child: Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.chevron_left_rounded, size: 24, color: _ink)),
            ),
          if (lead != null) ...[lead, SizedBox(width: 7)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
              if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: _muted)),
            ]),
          ),
          ...acts,
          SizedBox(width: 4),
          GestureDetector(
            onTap: () => pg == _KP.list ? widget.onClose() : _back(),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: _soft, shape: BoxShape.circle),
              child: Icon(Icons.close_rounded, size: 17, color: _brown),
            ),
          ),
        ]),
      );

  Widget _ava(String n, {double s = 34, bool bell = false}) {
    const cols = [Color(0xFF8A9BA3), Color(0xFFB7A93E), Color(0xFF5C8FD6), Color(0xFF7A7FD0), Color(0xFFC07A5C), Color(0xFF4FA38A), Color(0xFFB0679A)];
    final a = Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: cols[n.codeUnits.fold(0, (a, b) => a + b) % cols.length], shape: BoxShape.circle),
      child: Text(n.isEmpty ? '?' : n.characters.first, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: s * 0.4)),
    );
    return remBadge(a, bell);
  }

  Widget _btn(String t, VoidCallback onTap, {IconData? icon, Color? bg, Color? fg, Color? border, double h = 40, bool gold = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: h,
          decoration: BoxDecoration(
            gradient: gold ? B.goldGrad : null,
            color: gold ? null : (bg ?? _soft),
            borderRadius: BorderRadius.circular(12),
            border: border == null ? null : Border.all(color: border),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: gold ? B.onGold : (fg ?? _ink)), SizedBox(width: 5)],
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: gold ? B.onGold : (fg ?? _ink)))),
          ]),
        ),
      );

  Widget _chip(String t, bool on, VoidCallback onTap, {int badge = 0}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: EdgeInsets.only(right: 5),
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: on ? B.gold.withValues(alpha: 0.18) : null,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? B.gold : _edge, width: on ? 1.4 : 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: on ? B.gold2 : _ink)),
            if (badge > 0) ...[
              SizedBox(width: 4),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(8)),
                child: Text('$badge', style: TextStyle(fontSize: 9.5, color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            ],
          ]),
        ),
      );

  Widget _field(TextEditingController t, String hint, {TextInputType? kb, IconData? mic, VoidCallback? onMic, bool auto = false, ValueChanged<String>? onChanged}) => Container(
        height: 40,
        padding: EdgeInsets.only(left: 10),
        decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Row(children: [
          Expanded(
            child: Focus(
              onFocusChange: (f) => widget.onKeyboard(f),
              child: TextField(
                controller: t,
                autofocus: auto,
                keyboardType: kb,
                onChanged: onChanged,
                style: TextStyle(fontSize: 13, color: _ink),
                decoration: InputDecoration(
                  hintText: hint,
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
          if (onMic != null)
            GestureDetector(onTap: onMic, child: Padding(padding: EdgeInsets.symmetric(horizontal: 9), child: Icon(Icons.mic_none_rounded, size: 19, color: B.gold2))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (!ready) return Center(child: CircularProgressIndicator(color: B.gold, strokeWidth: 2));
    final Widget body = switch (pg) {
      _KP.list => _list(),
      _KP.cust => _cust(),
      _KP.entry => _entry(),
      _KP.detail => _detail(),
      _KP.add => _add(),
      _KP.rems => _rems(),
      _KP.pend => _pend(),
      _KP.qr => _qr(),
      _KP.voice => _voice(),
      _KP.remSet => _remSet(),
    };
    return Stack(children: [
      AnimatedSwitcher(
        duration: Duration(milliseconds: 180),
        transitionBuilder: (ch, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: Offset(0.04, 0), end: Offset.zero).animate(a), child: ch)),
        child: KeyedSubtree(key: ValueKey(pg), child: body),
      ),
      if (toast.isNotEmpty)
        Positioned(
          left: 0,
          right: 0,
          bottom: 56,
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 10)]),
              child: Text(toast, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: _gl, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
    ]);
  }

  // ───── 1. लिस्ट ─────
  bool _isDue(KCustomer x) {
    if (x.bal <= 0 || x.promise == 0) return false;
    final n = DateTime.now();
    return x.promise < DateTime(n.year, n.month, n.day + 1).millisecondsSinceEpoch;
  }

  Widget _list() {
    final remN = k.todayRem.length;
    final dueN = k.list.where(_isDue).length;
    var list = k.list.where((x) => tab == 'due' ? _isDue(x) : (tab == 'rem' ? x.upcoming.isNotEmpty : x.cat == tab)).toList();
    if (q.isNotEmpty) list = k.list.where((x) => x.name.toLowerCase().contains(q.toLowerCase()) || x.phone.contains(q)).toList();
    list.sort((a, b) => b.last.compareTo(a.last));
    return Column(children: [
      _top(
        lead: GestureDetector(onTap: widget.onApps, child: BoloLogo(size: 30)),
        title: 'उधार खाता ⌄',
        acts: [
          GestureDetector(
            onTap: () => _openFull(),
            child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.open_in_new_rounded, size: 17, color: _muted)),
          ),
        ],
      ),
      Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(14), border: Border.all(color: _edge)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('लेने हैं', style: TextStyle(fontSize: 10, color: _muted)),
              Text(rs(k.lene), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _red)),
            ]),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('देने हैं', style: TextStyle(fontSize: 10, color: _muted)),
              Text(rs(k.dene), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _green)),
            ]),
          ),
        ]),
      ),
      if (k.pending.isNotEmpty)
        GestureDetector(
          onTap: () => _go(_KP.pend),
          child: Container(
            margin: EdgeInsets.only(top: 6),
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: _m(0xFF132A1C, 0xFFE8F5EC), borderRadius: BorderRadius.circular(11)),
            child: Row(children: [
              Icon(Icons.call_received_rounded, size: 14, color: _green),
              SizedBox(width: 5),
              Expanded(child: Text('${k.pending.length} भुगतान आए — किसके खाते में?', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: _green, fontWeight: FontWeight.w700))),
              Icon(Icons.chevron_right_rounded, size: 16, color: _green),
            ]),
          ),
        ),
      if (remN > 0 && tab != 'rem')
        GestureDetector(
          onTap: () => _go(_KP.rems),
          child: Container(
            margin: EdgeInsets.only(top: 6),
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: B.gold.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11), border: Border.all(color: B.goldDeep)),
            child: Row(children: [
              Icon(Icons.notifications_active_outlined, size: 15, color: B.gold2),
              SizedBox(width: 5),
              Expanded(child: Text('आज $remN लोगों को याद दिलाना है', style: TextStyle(fontSize: 11, color: B.gold2, fontWeight: FontWeight.w700))),
              Icon(Icons.chevron_right_rounded, size: 16, color: B.gold2),
            ]),
          ),
        ),
      SizedBox(height: 8),
      SizedBox(
        height: 30,
        child: Row(children: [
          Expanded(
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final ct in k.cats) _chip(ct.$2, tab == ct.$1 && q.isEmpty, () => setState(() => tab = ct.$1)),
              _chip('🔔 याद', tab == 'rem' && q.isEmpty, () => setState(() => tab = 'rem'), badge: remN),
              _chip('आज वसूली', tab == 'due' && q.isEmpty, () => setState(() => tab = 'due'), badge: dueN),
            ]),
          ),
          SizedBox(width: 4),
          GestureDetector(
            onTap: () => setState(() {
              searching = !searching;
              if (!searching) {
                q = '';
                searchC.clear();
                widget.onKeyboard(false);
              }
            }),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _edge), color: searching ? _soft : null),
              child: Icon(searching ? Icons.close_rounded : Icons.search_rounded, size: 16, color: B.gold2),
            ),
          ),
        ]),
      ),
      if (searching) ...[
        SizedBox(height: 6),
        _field(searchC, 'नाम या नंबर खोजें', auto: true, onChanged: (v) => setState(() => q = v.trim())),
      ],
      SizedBox(height: 4),
      Expanded(
        child: list.isEmpty
            ? Center(
                child: Text(
                  tab == 'rem' ? 'किसी की याद नहीं लगी।\nग्राहक खोलकर 🔔 दबाएँ।' : 'यहाँ कोई खाता नहीं।\n"बोलकर लिखें" दबाकर कहें\n"रमेश 500 उधार"',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: _muted, height: 1.5),
                ),
              )
            : ListView(padding: EdgeInsets.zero, children: [for (final x in list) _row(x)]),
      ),
      SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 42,
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: () => _startVoice('entry'),
                child: Container(
                  color: _dark,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.mic_none_rounded, size: 17, color: _gl),
                    SizedBox(width: 4),
                    Text('बोलकर लिखें', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _gl)),
                  ]),
                ),
              ),
            ),
            Container(width: 1.5, color: B.goldDeep),
            Expanded(
              child: GestureDetector(
                onTap: () {
                  nameC.clear();
                  phoneC.clear();
                  cat = (tab == 'rem' || tab == 'due') ? 'c' : tab;
                  _go(_KP.add);
                },
                child: Container(
                  decoration: BoxDecoration(gradient: B.goldGrad),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.person_add_alt_1_outlined, size: 16, color: B.onGold),
                    SizedBox(width: 4),
                    Text(tab == 's' ? 'सप्लायर जोड़ें' : 'ग्राहक जोड़ें', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: B.onGold)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Future<void> _openFull() async {
    try {
      final p = await SharedPreferences.getInstance();
      if ((p.getString('ovOpen') ?? '').isEmpty) await p.setString('ovOpen', 'udhar');
    } catch (_) {}
    try {
      await AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: kAppId,
        componentName: kActivity,
        flags: [Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_REORDER_TO_FRONT],
      ).launch();
    } catch (_) {}
    widget.onClose();
  }

  Widget _row(KCustomer x) {
    final b = x.bal;
    final le = x.lastEntry;
    final sub = x.upcoming.isNotEmpty
        ? '🔔 ${x.upcoming.take(2).map((r) => _dm(DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt()))).join(', ')}${x.sent.isNotEmpty ? ' · ✓ ${x.sent.length} भेजी' : ''}'
        : le == null
            ? 'जोड़ा'
            : '${rs(le.a)} ${le.k == 'u' ? x.uShort : x.mLabel} · ${_dm(le.billTime)}';
    return GestureDetector(
      onTap: () {
        c = x;
        _go(_KP.cust);
      },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _edge))),
        child: Row(children: [
          _ava(x.name, bell: x.upcoming.isNotEmpty),
          SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: x.remToday ? B.gold2 : _muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rs(b.abs()), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: b > 0 ? _red : (b < 0 ? _green : _muted))),
            Text(b > 0 ? 'लेने हैं' : (b < 0 ? 'देने हैं' : 'चुकता'), style: TextStyle(fontSize: 9.5, color: _muted)),
          ]),
        ]),
      ),
    );
  }

  static const _mn = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
  String _dm(DateTime t) => '${t.day} ${_mn[t.month - 1]}';
  String _chipDay(DateTime t) {
    final n = DateTime.now();
    final d = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    return d == 0 ? 'आज' : (d == 1 ? 'कल' : '${_dm(t)} ${t.year}');
  }

  // ───── 2. एक ग्राहक का हिसाब ─────
  Widget _cust() {
    final x = c!;
    final b = x.bal;
    final es = [...x.entries]..sort((a, b) => a.bd != b.bd ? a.bd.compareTo(b.bd) : a.t.compareTo(b.t));
    final rows = <Widget>[];
    DateTime? last;
    double run = 0;
    for (final en in es) {
      final bt = en.billTime;
      if (last == null || last.year != bt.year || last.month != bt.month || last.day != bt.day) {
        rows.add(Center(
          child: Container(
            margin: EdgeInsets.symmetric(vertical: 6),
            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(9)),
            child: Text(_chipDay(bt), style: TextStyle(fontSize: 10.5, color: _muted)),
          ),
        ));
        last = bt;
      }
      if (!en.del) run += (en.k == 'u' ? en.a : -en.a) * (x.supplier ? -1 : 1);
      rows.add(_bubble(en, run));
    }
    return Column(children: [
      _top(lead: _ava(x.name, s: 30, bell: x.upcoming.isNotEmpty), title: x.name, sub: x.phone.isEmpty ? (x.supplier ? 'सप्लायर' : 'ग्राहक') : x.phone),
      Expanded(
        child: es.isEmpty
            ? Center(child: Text('अभी कोई लेन-देन नहीं\nनीचे बटन दबाएँ', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _muted, height: 1.5)))
            : ListView(reverse: true, padding: EdgeInsets.zero, children: rows.reversed.toList()),
      ),
      SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b >= 0 ? 'कुल बाकी' : 'कुल (देने हैं)', style: TextStyle(fontSize: 10, color: _muted)),
            Text(rs(b.abs()), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: b > 0 ? _red : (b < 0 ? _green : _muted))),
            if (x.upcoming.isNotEmpty)
              Text('🔔 ${x.upcoming.take(2).map((r) => _dm(DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt()))).join(', ')}',
                  style: TextStyle(fontSize: 9.5, color: B.gold2)),
          ]),
        ),
        _ic(Icons.chat_outlined, _sendRemind, wa: true),
        _ic(Icons.qr_code_2_rounded, () => _go(_KP.qr)),
        _ic(Icons.call_outlined, x.phone.isEmpty ? null : () => Native.view('tel:${x.phone}', action: 'android.intent.action.DIAL').then((_) => widget.onClose())),
        _ic(Icons.notifications_none_rounded, () => _go(_KP.remSet), gold: x.upcoming.isNotEmpty),
      ]),
      SizedBox(height: 7),
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 42,
          child: Row(children: [
            Expanded(child: _half(Icons.south_rounded, x.mLabel, _m(0xFF132A1C, 0xFFEEF8F1), _green, 'm')),
            Container(width: 1.5, color: _edge),
            Expanded(child: _half(Icons.north_rounded, x.uLabel, _m(0xFF2A1715, 0xFFFDF0EE), _red, 'u')),
          ]),
        ),
      ),
    ]);
  }

  Widget _half(IconData i, String t, Color bg, Color fg, String kd) => GestureDetector(
        onTap: () => _newEntry(kd),
        child: Container(
          color: bg,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, size: 15, color: fg),
            SizedBox(width: 3),
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg))),
          ]),
        ),
      );

  Widget _ic(IconData i, VoidCallback? onTap, {bool wa = false, bool gold = false}) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.35 : 1,
          child: Container(
            width: 34,
            height: 34,
            margin: EdgeInsets.only(left: 5),
            decoration: BoxDecoration(
              color: wa ? _m(0xFF1D3B2C, 0xFFE3F4E9) : _soft,
              borderRadius: BorderRadius.circular(10),
              border: gold ? Border.all(color: B.gold, width: 1.3) : null,
            ),
            child: Icon(i, size: 17, color: wa ? _m(0xFFBFE8CF, 0xFF1F6B3D) : B.gold2),
          ),
        ),
      );

  Widget _bubble(KEntry en, double run) {
    final give = en.k == 'u';
    const strike = TextDecoration.lineThrough;
    final maxW = MediaQuery.of(context).size.width * 0.72;
    return Column(crossAxisAlignment: give ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      GestureDetector(
        onTap: () {
          e = en;
          _go(_KP.detail);
        },
        child: Opacity(
          opacity: en.del ? 0.55 : 1,
          child: Container(
            constraints: BoxConstraints(maxWidth: maxW),
            margin: EdgeInsets.only(top: 5, bottom: 1),
            padding: EdgeInsets.fromLTRB(9, 7, 9, 7),
            decoration: BoxDecoration(
              color: give ? _m(0xFF2A1715, 0xFFFDF0EE) : _m(0xFF132A1C, 0xFFEEF8F1),
              border: Border.all(color: give ? _m(0xFF5A2E2A, 0xFFF2C9C2) : _m(0xFF2C5A42, 0xFFC3E5CF)),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(give ? 13 : 3),
                topRight: Radius.circular(give ? 3 : 13),
                bottomLeft: Radius.circular(13),
                bottomRight: Radius.circular(13),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(give ? Icons.north_rounded : Icons.south_rounded, size: 14, color: give ? _red : _green),
                SizedBox(width: 3),
                Text(rs(en.a), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink, decoration: en.del ? strike : null, decorationThickness: 2)),
                SizedBox(width: 9),
                Text(stamp(en.time), style: TextStyle(fontSize: 9.5, color: _muted)),
              ]),
              if (en.photos.isNotEmpty) Text('📷 ${en.photos.length} फ़ोटो', style: TextStyle(fontSize: 10.5, color: _muted)),
              if (en.note.isNotEmpty) Text(en.note, style: TextStyle(fontSize: 12, color: _ink, decoration: en.del ? strike : null)),
              if (en.auto) Text('UPI से अपने आप ✓', style: TextStyle(fontSize: 10, color: _muted)),
              if (en.del)
                Text('हटाई गई', style: TextStyle(fontSize: 10, color: _red, fontWeight: FontWeight.w700))
              else if (en.hist.isNotEmpty)
                Text('✎ बदली गई', style: TextStyle(fontSize: 10, color: B.gold2)),
            ]),
          ),
        ),
      ),
      if (!en.del) Text(run >= 0 ? '${rs(run)} बाकी' : '${rs(-run)} देने हैं', style: TextStyle(fontSize: 9.5, color: _muted)),
    ]);
  }

  Future<void> _sendRemind() async {
    final x = c!;
    final ok = await Native.view(Khata.waLink(x, Khata.defaultMsg(x, _shop, w.cur?.upi ?? '')));
    if (ok) {
      x.remind = DateTime.now().millisecondsSinceEpoch;
      await k.save();
      widget.onClose();
    } else {
      _say('WhatsApp नहीं खुला');
    }
  }

  // ───── 3. उधार / पैसा — कैलकुलेटर ─────
  void _newEntry(String kd, {double amt = 0, String note = ''}) {
    editing = null;
    kind = kd;
    expr = amt > 0 ? _fmt(amt) : '';
    dayOff = 0;
    noteC.text = note;
    _go(_KP.entry);
  }

  String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  double _eval(String s) {
    double sum = 0, prod = 0;
    int sign = 1;
    bool mul = false;
    for (final m in RegExp(r'(\d+\.?\d*|[+\-×])').allMatches(s)) {
      final t = m.group(0)!;
      if (t == '×') {
        mul = true;
      } else if (t == '+' || t == '-') {
        sum += sign * prod;
        sign = t == '+' ? 1 : -1;
        prod = 0;
        mul = false;
      } else {
        final v = double.tryParse(t) ?? 0;
        prod = mul ? prod * v : v;
        mul = false;
      }
    }
    return sum + sign * prod;
  }

  void _key(String t) {
    setState(() {
      if (t == '⌫') {
        if (expr.isNotEmpty) expr = expr.substring(0, expr.length - 1);
      } else if (t == '=') {
        final v = _eval(expr);
        expr = v > 0 ? _fmt(v) : '';
      } else if ('+-×'.contains(t)) {
        if (expr.isEmpty) return;
        if ('+-×'.contains(expr[expr.length - 1])) expr = expr.substring(0, expr.length - 1);
        expr += t;
      } else if (t == '.') {
        final lastNum = expr.split(RegExp(r'[+\-×]')).last;
        if (!lastNum.contains('.')) expr += expr.isEmpty || '+-×'.contains(expr[expr.length - 1]) ? '0.' : '.';
      } else {
        if (expr.length < 24) expr += t;
      }
    });
  }

  Widget _entry() {
    final x = c;
    final name = x?.name ?? newName;
    final uL = x?.uLabel ?? 'उधार दिया', mL = x?.mLabel ?? 'पैसा मिला';
    final v = _eval(expr);
    final col = kind == 'u' ? _red : _green;
    final hasOp = RegExp(r'[+\-×]').hasMatch(expr);
    final d = DateTime.now().subtract(Duration(days: dayOff));
    return Column(children: [
      _top(title: '$name · ${editing != null ? 'बदलें' : 'जोड़ें'}', sub: x == null ? 'नया खाता बनेगा' : ''),
      Container(
        padding: EdgeInsets.all(3),
        decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          for (final o in [('u', uL), ('m', mL)])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => kind = o.$1),
                child: Container(
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kind == o.$1 ? (o.$1 == 'u' ? _m(0xFF2A1715, 0xFFFDF0EE) : _m(0xFF132A1C, 0xFFEEF8F1)) : null,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(o.$2, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: kind == o.$1 ? (o.$1 == 'u' ? _red : _green) : _muted)),
                ),
              ),
            ),
        ]),
      ),
      SizedBox(height: 6),
      FittedBox(child: Text('₹ ${v > 0 ? _fmtIn(v) : '0'}', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: col))),
      SizedBox(height: 14, child: Text(hasOp ? expr.replaceAllMapped(RegExp(r'[+\-×]'), (m) => ' ${m[0]} ') : '', style: TextStyle(fontSize: 11, color: _muted))),
      SizedBox(height: 6),
      Row(children: [
        Expanded(flex: 3, child: _field(noteC, 'नोट (जैसे चीनी 5kg)', onMic: () => _startVoice('note'))),
        SizedBox(width: 6),
        Expanded(
          flex: 2,
          child: Container(
            height: 40,
            decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
            child: Row(children: [
              GestureDetector(onTap: () => setState(() => dayOff = (dayOff + 1).clamp(0, 365)), child: Padding(padding: EdgeInsets.all(5), child: Icon(Icons.chevron_left_rounded, size: 18, color: _brown))),
              Expanded(child: Text(_chipDay(d), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _ink))),
              GestureDetector(onTap: () => setState(() => dayOff = (dayOff - 1).clamp(0, 365)), child: Padding(padding: EdgeInsets.all(5), child: Icon(Icons.chevron_right_rounded, size: 18, color: dayOff == 0 ? _edge : _brown))),
            ]),
          ),
        ),
      ]),
      SizedBox(height: 6),
      Expanded(
        child: LayoutBuilder(builder: (_, cs) {
          final kh = ((cs.maxHeight - 18) / 4).clamp(30.0, 52.0);
          Widget key(String t, {Color? bg, Color? fg}) => Expanded(
                child: GestureDetector(
                  onTap: () => _key(t),
                  child: Container(
                    height: kh,
                    margin: EdgeInsets.all(2.5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: bg ?? _soft, borderRadius: BorderRadius.circular(11)),
                    child: t == '⌫' ? Icon(Icons.backspace_outlined, size: 18, color: _red) : Text(t, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: fg ?? _ink)),
                  ),
                ),
              );
          final op = _m(0xFF2E2719, 0xFFEFE3C6);
          return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
            Row(children: [key('1'), key('2'), key('3'), key('⌫', bg: _m(0xFF2A1715, 0xFFFDF0EE))]),
            Row(children: [key('4'), key('5'), key('6'), key('×', bg: op, fg: B.gold2)]),
            Row(children: [key('7'), key('8'), key('9'), key('-', bg: op, fg: B.gold2)]),
            Row(children: [key('.'), key('0'), key('=', bg: B.gold, fg: B.onGold), key('+', bg: op, fg: B.gold2)]),
          ]);
        }),
      ),
      SizedBox(height: 6),
      _btn(editing != null ? '✓ बदलाव सेव करें' : '✓ सेव करें', _saveEntry, gold: true, h: 44),
      if (editing == null) Padding(padding: EdgeInsets.only(top: 3), child: Text('फ़ोटो जोड़नी हो तो ऊपर ↗ से पूरा ऐप', style: TextStyle(fontSize: 9.5, color: _muted))),
    ]);
  }

  String _fmtIn(double v) {
    final s = _fmt(v);
    final parts = s.split('.');
    var n = parts[0];
    if (n.length > 3) {
      final last3 = n.substring(n.length - 3);
      var rest = n.substring(0, n.length - 3);
      final out = <String>[];
      while (rest.length > 2) {
        out.insert(0, rest.substring(rest.length - 2));
        rest = rest.substring(0, rest.length - 2);
      }
      if (rest.isNotEmpty) out.insert(0, rest);
      n = '${out.join(',')},$last3';
    }
    return parts.length > 1 ? '$n.${parts[1]}' : n;
  }

  Future<void> _saveEntry() async {
    final amt = _eval(expr);
    if (amt <= 0) {
      _say('पहले रकम लिखें');
      return;
    }
    final now = DateTime.now();
    final bd = DateTime(now.year, now.month, now.day - dayOff, now.hour, now.minute).millisecondsSinceEpoch;
    if (editing != null) {
      final en = editing!;
      en.snapshot('बदली');
      en.a = amt;
      en.k = kind;
      en.note = noteC.text.trim();
      en.bd = bd;
    } else {
      if (c == null) {
        final nc = KCustomer(now.microsecondsSinceEpoch.toString(), newName, '', cat: 'c');
        k.list.add(nc);
        c = nc;
      }
      c!.entries.add(KEntry(now.millisecondsSinceEpoch, kind, amt, bd: bd, note: noteC.text.trim()));
    }
    await k.save();
    final x = c!;
    final wasEdit = editing != null;
    editing = null;
    back
      ..clear()
      ..add(_KP.list);
    FocusScope.of(context).unfocus();
    widget.onKeyboard(false);
    setState(() => pg = _KP.cust);
    if (x.limit > 0 && x.bal > x.limit) {
      _say('⚠ उधार सीमा ${rs(x.limit)} पार — अब ${rs(x.bal)}');
    } else {
      _say(wasEdit ? '✓ बदल गई' : '✓ ${rs(amt)} जुड़ गए');
    }
  }

  // ───── 4. एंट्री की जानकारी ─────
  Widget _detail() {
    final x = c!, en = e!;
    final give = en.k == 'u';
    final col = give ? _red : _green;
    const strike = TextDecoration.lineThrough;
    return Column(children: [
      _top(title: '${x.name} · ${give ? x.uLabel : x.mLabel}'),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          Center(child: Text(rs(en.a), style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: col, decoration: en.del ? strike : null, decorationThickness: 2.5))),
          if (en.del) Center(child: Text('ये एंट्री हटाई गई है', style: TextStyle(fontSize: 11.5, color: _red, fontWeight: FontWeight.w700))),
          SizedBox(height: 8),
          _info(Icons.event_outlined, 'बिल की तारीख़', '${_dm(en.billTime)} ${en.billTime.year}'),
          _info(Icons.schedule_rounded, 'जोड़ा', stamp(en.time)),
          if (en.note.isNotEmpty) _info(Icons.notes_rounded, 'नोट', en.note),
          if (en.auto) _info(Icons.bolt_rounded, 'तरीका', 'UPI सूचना से अपने आप'),
          if (en.photos.isNotEmpty) ...[
            SizedBox(height: 6),
            SizedBox(
              height: 74,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final p in en.photos)
                  Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(p), width: 74, height: 74, fit: BoxFit.cover, errorBuilder: (_, __, ___) => SizedBox(width: 74))),
                  ),
              ]),
            ),
          ],
          if (en.hist.isNotEmpty) ...[
            SizedBox(height: 10),
            Text('बदलाव का रिकॉर्ड', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: B.gold2)),
            for (final h in en.hist.reversed)
              Padding(
                padding: EdgeInsets.only(top: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('• ', style: TextStyle(color: _muted)),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${h['w']} · ${stamp(DateTime.fromMillisecondsSinceEpoch((h['at'] as num).toInt()))}\n', style: TextStyle(fontSize: 10, color: _muted)),
                      TextSpan(text: 'पहले: ', style: TextStyle(fontSize: 11, color: _muted)),
                      TextSpan(text: '${rs((h['a'] as num).toDouble())} ${'${h['n'] ?? ''}'}', style: TextStyle(fontSize: 11, color: _red, decoration: strike)),
                    ])),
                  ),
                ]),
              ),
          ],
        ]),
      ),
      SizedBox(height: 6),
      Row(children: [
        if (!en.del) ...[
          Expanded(
            child: _btn('बदलें', () async {
              if (!await Pin.ask(context, why: 'लेन-देन बदलने के लिए')) return;
              editing = en;
              kind = en.k;
              expr = _fmt(en.a);
              noteC.text = en.note;
              final n = DateTime.now();
              dayOff = DateTime(n.year, n.month, n.day).difference(DateTime(en.billTime.year, en.billTime.month, en.billTime.day)).inDays.clamp(0, 365);
              _go(_KP.entry);
            }, icon: Icons.edit_outlined, border: _edge),
          ),
          SizedBox(width: 6),
        ],
        Expanded(
          child: _btn(en.del ? 'वापस लाएँ' : 'हटाएँ', () async {
            if (!await Pin.ask(context, why: en.del ? 'एंट्री वापस लाने के लिए' : 'एंट्री हटाने के लिए')) return;
            if (en.del) {
              en.snapshot('वापस लाई');
              en.del = false;
            } else {
              en.snapshot('हटाई');
              en.del = true;
              en.delAt = DateTime.now().millisecondsSinceEpoch;
            }
            await k.save();
            setState(() {});
            _say(en.del ? 'हटाई गई — रिकॉर्ड में काटा लगकर दिखेगी' : '✓ वापस आ गई');
          }, icon: en.del ? Icons.restore_rounded : Icons.delete_outline_rounded, fg: en.del ? _green : _red, border: _edge),
        ),
      ]),
    ]);
  }

  Widget _info(IconData i, String l, String v) => Container(
        margin: EdgeInsets.only(top: 5),
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(11)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 15, color: B.gold2),
          SizedBox(width: 7),
          Text('$l: ', style: TextStyle(fontSize: 11.5, color: _muted)),
          Expanded(child: Text(v, style: TextStyle(fontSize: 12, color: _ink, fontWeight: FontWeight.w600))),
        ]),
      );

  // ───── 5. नया ग्राहक ─────
  Widget _add() => Column(children: [
        _top(title: cat == 's' ? 'नया सप्लायर' : 'नया ग्राहक'),
        _field(nameC, 'नाम', auto: true, onMic: () => _startVoice('name')),
        SizedBox(height: 7),
        _field(phoneC, 'मोबाइल (WhatsApp के लिए)', kb: TextInputType.phone),
        SizedBox(height: 10),
        Align(alignment: Alignment.centerLeft, child: Text('श्रेणी', style: TextStyle(fontSize: 11, color: _muted))),
        SizedBox(height: 5),
        Align(
          alignment: Alignment.centerLeft,
          child: Wrap(runSpacing: 5, children: [for (final ct in k.cats) _chip(ct.$2, cat == ct.$1, () => setState(() => cat = ct.$1))]),
        ),
        Spacer(),
        Text('संपर्क से चुनना और फ़ोटो — पूरे ऐप में', style: TextStyle(fontSize: 9.5, color: _muted)),
        SizedBox(height: 5),
        _btn('✓ खाता जोड़ें', () async {
          final n = nameC.text.trim();
          if (n.isEmpty) {
            _say('नाम लिखें');
            return;
          }
          var ph = phoneC.text.replaceAll(RegExp(r'\D'), '');
          if (ph.length > 10) ph = ph.substring(ph.length - 10);
          final nc = KCustomer(DateTime.now().microsecondsSinceEpoch.toString(), n, ph, cat: cat);
          k.list.add(nc);
          await k.save();
          c = nc;
          back
            ..clear()
            ..add(_KP.list);
          FocusScope.of(context).unfocus();
          widget.onKeyboard(false);
          setState(() => pg = _KP.cust);
          _say('✓ $n जुड़ गए');
        }, gold: true, h: 44),
      ]);

  // ───── 6. आज की याद ─────
  Widget _rems() {
    final today = k.todayRem;
    final sent = k.todaySent;
    final soon = k.list.where((x) => x.upcoming.isNotEmpty && x.todayRemMap == null).toList();
    Widget head(String t, Color c) => Padding(padding: EdgeInsets.only(top: 10, bottom: 2), child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)));
    return Column(children: [
      _top(title: '🔔 याद और सूचनाएँ', sub: 'भेजें दबाएँ — WhatsApp पर सब तैयार'),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          if (k.pending.isNotEmpty)
            GestureDetector(
              onTap: () => _go(_KP.pend),
              child: Container(
                margin: EdgeInsets.only(bottom: 4),
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(color: _m(0xFF132A1C, 0xFFE8F5EC), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Icon(Icons.call_received_rounded, size: 16, color: _green),
                  SizedBox(width: 6),
                  Expanded(child: Text('${k.pending.length} भुगतान आए — किसके खाते में?', style: TextStyle(fontSize: 12, color: _green, fontWeight: FontWeight.w700))),
                  Icon(Icons.chevron_right_rounded, size: 18, color: _green),
                ]),
              ),
            ),
          if (today.isNotEmpty) head('आज भेजनी है · ${today.length}', B.gold2),
          for (final x in today) _remRow(x, 'today'),
          if (sent.isNotEmpty) head('✓ आज भेज दी · ${sent.length}', _green),
          for (final x in sent) _remRow(x, 'sent'),
          if (soon.isNotEmpty) head('आगे की याद · ${soon.length}', _muted),
          for (final x in soon) _remRow(x, 'soon'),
          if (today.isEmpty && sent.isEmpty && soon.isEmpty && k.pending.isEmpty)
            Padding(padding: EdgeInsets.only(top: 40), child: Center(child: Text('कोई याद या सूचना नहीं', style: TextStyle(color: _muted, fontSize: 12)))),
        ]),
      ),
    ]);
  }

  Widget _remRow(KCustomer x, String kind) {
    final r = kind == 'soon' ? x.upcoming.first : (x.todayRemMap ?? x.upcoming.first);
    final t = DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt());
    final att = ((r['a'] as List?) ?? []).length + (r['v'] == true ? 1 : 0);
    final sentAt = r['sent'] == null ? null : DateTime.fromMillisecondsSinceEpoch((r['sent'] as num).toInt());
    final line = [
      rs(x.bal.abs()),
      kind == 'soon' ? _dm(t) : hhmm(t),
      if (att > 0) '📎 $att',
      if (x.sent.isNotEmpty) 'कुल ${x.sent.length} बार भेजी',
    ].join(' · ');
    return Container(
      padding: EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _edge))),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          _ava(x.name, s: 32),
          if (x.sent.isNotEmpty)
            Positioned(
              right: -4,
              bottom: -3,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(8), border: Border.all(color: _bg, width: 1.5)),
                child: Text('${x.sent.length}', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
              ),
            ),
        ]),
        SizedBox(width: 9),
        Expanded(
          child: GestureDetector(
            onTap: () {
              c = x;
              _go(_KP.cust);
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
              Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: _muted)),
              if (sentAt != null) Text('✓ भेजी ${hhmm(sentAt)}', style: TextStyle(fontSize: 10, color: _green, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        if (PendingFiles.map.containsKey(x.id))
          GestureDetector(
            onTap: () async {
              final res = await sendPendingFiles(null, x.id);
              if (res.startsWith('ok')) {
                widget.onClose();
              } else {
                _say('फ़ाइलें नहीं गईं: ${res.substring(4)}');
              }
              setState(() {});
            },
            child: Container(
              margin: EdgeInsets.only(right: 5),
              padding: EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(color: Color(0xFF2E5FA8), borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.attach_file_rounded, size: 13, color: Colors.white),
                Text('${PendingFiles.map[x.id]!.$2.length}', style: TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        if (kind != 'soon')
          GestureDetector(
            onTap: () async {
              final ok = await sendReminder(null, k, x, Map<String, dynamic>.from(r));
              if (ok) widget.onClose();
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(color: kind == 'sent' ? _soft : Color(0xFF1F8A4C), borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.send_rounded, size: 13, color: kind == 'sent' ? _green : Colors.white),
                SizedBox(width: 4),
                Text(kind == 'sent' ? 'फिर' : 'भेजें', style: TextStyle(fontSize: 11.5, color: kind == 'sent' ? _green : Colors.white, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        PopupMenuButton<String>(
          padding: EdgeInsets.zero,
          color: _card,
          icon: Icon(Icons.more_vert_rounded, size: 19, color: _muted),
          onSelected: (v) async {
            final n = DateTime.now();
            final d0 = DateTime(n.year, n.month, n.day).millisecondsSinceEpoch;
            if (v == 'today') x.rems.removeWhere((q) => q == r);
            if (v == 'stop') x.rems.removeWhere((q) => (q['t'] as num).toInt() >= d0);
            if (v == 'open') {
              c = x;
              _go(_KP.remSet);
              return;
            }
            await k.save();
            setState(() {});
            _say(v == 'stop' ? '${x.name} की सारी याद बंद' : 'ये याद हटा दी');
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'open', child: Text('याद बदलें / तारीख़ें', style: TextStyle(color: _onCard))),
            PopupMenuItem(value: 'today', child: Text(kind == 'soon' ? 'ये याद हटाएँ' : 'आज की याद हटाएँ', style: TextStyle(color: _onCard))),
            PopupMenuItem(value: 'stop', child: Text('सारी याद बंद करें', style: TextStyle(color: _red))),
          ],
        ),
      ]),
    );
  }

  Widget _remSet() => Theme(
        data: boloTheme(),
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: ReminderSheet(
            c: c!,
            k: k,
            compact: true,
            onDone: () {
              _back();
              _say(c!.upcoming.isEmpty ? 'याद हटा दी' : '✓ ${c!.upcoming.length} याद लग गई');
            },
          ),
        ),
      );

  // ───── 7. आए भुगतान — किसके खाते में ─────
  Widget _pend() {
    final dues = k.list.where((x) => !x.supplier).toList()..sort((a, b) => b.bal.compareTo(a.bal));
    return Column(children: [
      _top(title: 'आए भुगतान', sub: 'किसके खाते में जोड़ें?'),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          for (final p in k.pending) ...[
            GestureDetector(
              onTap: () => setState(() => pick = pick == p ? null : p),
              child: Container(
                margin: EdgeInsets.only(top: 6),
                padding: EdgeInsets.all(10),
                decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: pick == p ? B.gold : _edge)),
                child: Row(children: [
                  Icon(Icons.call_received_rounded, size: 16, color: _green),
                  SizedBox(width: 6),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rs(p.tx.amt), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _green)),
                      Text('${p.tx.from.isEmpty ? p.tx.app : p.tx.from} · ${hhmm(p.tx.t)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: _muted)),
                    ]),
                  ),
                  GestureDetector(
                    onTap: () async {
                      await k.skip(p);
                      setState(() => pick = null);
                    },
                    child: Text('किसी का नहीं', style: TextStyle(fontSize: 10.5, color: _muted, decoration: TextDecoration.underline)),
                  ),
                ]),
              ),
            ),
            if (pick == p)
              for (final x in dues.take(12))
                GestureDetector(
                  onTap: () async {
                    await k.assign(p, x);
                    setState(() => pick = null);
                    _say('✓ ${x.name} के खाते में ${rs(p.tx.amt)} — अगली बार अपने आप');
                    if (k.pending.isEmpty) _back();
                  },
                  child: Container(
                    padding: EdgeInsets.fromLTRB(14, 7, 4, 7),
                    child: Row(children: [
                      _ava(x.name, s: 24),
                      SizedBox(width: 7),
                      Expanded(child: Text(x.name, style: TextStyle(fontSize: 12.5, color: _ink))),
                      Text(rs(x.bal), style: TextStyle(fontSize: 12, color: x.bal > 0 ? _red : _muted, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
          ],
        ]),
      ),
    ]);
  }

  // ───── 8. QR — ग्राहक सामने स्कैन करे ─────
  Widget _qr() {
    final x = c!;
    final u = w.cur;
    final amt = x.bal > 0 ? x.bal.round() : 0;
    return Column(children: [
      _top(title: 'QR से भुगतान', sub: x.name),
      if (u == null)
        Expanded(child: Center(child: Text('पहले QR ऐप में अपनी UPI ID जोड़ें', textAlign: TextAlign.center, style: TextStyle(color: _muted))))
      else ...[
        Text(amt > 0 ? rs(amt.toDouble()) : 'रकम ग्राहक भरेगा', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: _ink)),
        SizedBox(height: 6),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Center(child: BadgeQr(data: w.upiLink(u, amt), badge: u.mark.short, color: u.mark.color, img: u.hasImg ? u.img : '')),
          ),
        ),
        SizedBox(height: 4),
        Text(u.upi, style: TextStyle(fontSize: 10.5, color: _muted)),
        SizedBox(height: 2),
        Text('पैसे आते ही अपने आप ${x.name} के खाते में जुड़ेंगे', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: _muted)),
      ],
    ]);
  }

  // ───── 9. बोलकर ─────
  Future<void> _startVoice(String forWhat) async {
    voiceFor = forWhat;
    FocusScope.of(context).unfocus();
    widget.onKeyboard(false);
    setState(() {
      heard = '';
      listening = true;
      back.add(pg);
      pg = _KP.voice;
    });
    final t = await Native.listen(partial: (p) {
      if (mounted) setState(() => heard = p);
    });
    if (!mounted || pg != _KP.voice) return;
    setState(() => listening = false);
    if (t == null) {
      setState(() => heard = '');
      return; // स्क्रीन पर "फिर से" बटन
    }
    heard = t;
    if (voiceFor == 'note') {
      noteC.text = noteC.text.isEmpty ? t : '${noteC.text} $t';
      _back();
      return;
    }
    if (voiceFor == 'name') {
      nameC.text = t;
      _back();
      return;
    }
    final v = VoiceEntry.parse(t);
    if (v == null) {
      setState(() {});
      _say('समझ नहीं आया — नाम और रकम बोलें');
      return;
    }
    KCustomer? hit;
    for (final x in k.list) {
      if (x.name.contains(v.name) || v.name.contains(x.name.split(' ').first)) {
        hit = x;
        break;
      }
    }
    c = hit;
    newName = v.name;
    back
      ..clear()
      ..add(_KP.list);
    if (hit != null) back.add(_KP.cust);
    editing = null;
    kind = v.k;
    expr = _fmt(v.amt);
    dayOff = 0;
    noteC.text = v.note;
    setState(() => pg = _KP.entry);
  }

  Widget _voice() => Column(children: [
        _top(title: voiceFor == 'entry' ? 'बोलकर लिखें' : (voiceFor == 'note' ? 'नोट बोलें' : 'नाम बोलें')),
        Spacer(),
        AnimatedContainer(
          duration: Duration(milliseconds: 400),
          width: listening ? 96 : 80,
          height: listening ? 96 : 80,
          decoration: BoxDecoration(
            gradient: listening ? B.goldGrad : null,
            color: listening ? null : _soft,
            shape: BoxShape.circle,
            boxShadow: listening ? [BoxShadow(color: B.gold.withValues(alpha: 0.45), blurRadius: 26, spreadRadius: 4)] : null,
          ),
          child: GestureDetector(
            onTap: listening ? () => Native.stopListen() : () => _restartVoice(),
            child: Icon(listening ? Icons.mic_rounded : Icons.mic_none_rounded, size: 40, color: listening ? B.onGold : B.gold2),
          ),
        ),
        SizedBox(height: 14),
        Text(
          listening ? (heard.isEmpty ? 'बोलिए…' : heard) : (heard.isEmpty ? 'आवाज़ नहीं आई — माइक दबाकर फिर बोलें' : heard),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: listening && heard.isEmpty ? 16 : 14, fontWeight: FontWeight.w700, color: _ink, height: 1.4),
        ),
        SizedBox(height: 6),
        if (voiceFor == 'entry') Text('जैसे "रमेश 500 उधार" या "सुनीता ने 200 दिए"', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: _muted)),
        Spacer(),
        if (!listening)
          _btn('माइक की अनुमति / ऐप में बोलें', () async {
            final p = await SharedPreferences.getInstance();
            await p.setString('ovOpen', 'udhar:voice');
            _openFull();
          }, border: _edge, h: 36),
      ]);

  void _restartVoice() {
    final f = voiceFor;
    if (back.isNotEmpty) pg = back.removeLast();
    _startVoice(f);
  }
}
