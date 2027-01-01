import 'dart:io';
import 'dart:ui' as ui;
import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'backup.dart';
import 'khata_data.dart';
import 'pin.dart';
import 'sheet.dart';
import 'khata_more.dart';
import 'native.dart';
import 'theme.dart';
import 'wallet.dart';

// ───── रंग (डार्क/लाइट) ─────
Color _k(int d, int l) => Color(B.dark ? d : l);
Color get _red => _k(0xFFFF7A6E, 0xFFC0392B);
Color get _green => _k(0xFF5FD38F, 0xFF2F8A4F);
Color get _giveBg => _k(0xFF2A1614, 0xFFFFF1EF);
Color get _giveBr => _k(0xFF5A2A25, 0xFFF2C9C3);
Color get _rcvBg => _k(0xFF132A1C, 0xFFEEF8F1);
Color get _rcvBr => _k(0xFF2C5A42, 0xFFC3E5CF);
Color get _waBg => _k(0xFF1D3B2C, 0xFFE3F4E9);
Color get _waFg => _k(0xFFBFE8CF, 0xFF1F6B3D);
const _avatars = [Color(0xFF8A9BA3), Color(0xFFB7A93E), Color(0xFF5C8FD6), Color(0xFF7A7FD0), Color(0xFFC07A5C), Color(0xFF4FA38A), Color(0xFFB0679A)];
Color _avc(String n) => _avatars[n.codeUnits.fold(0, (a, b) => a + b) % _avatars.length];

const _mon = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
String _d(DateTime t) => '${t.day} ${_mon[t.month - 1]}';
String _dy(DateTime t) => '${t.day} ${_mon[t.month - 1]} ${t.year}';
bool _same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String _dayChip(DateTime t) {
  final n = DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days == 0) return 'आज';
  if (days == 1) return 'कल';
  return _dy(t);
}

String _ago(int ms) => ms == 0 ? '' : _dayChip(DateTime.fromMillisecondsSinceEpoch(ms));

Widget _avatar(String name, {double size = 42}) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _avc(name), shape: BoxShape.circle),
      child: Text(name.isEmpty ? '?' : name.characters.first, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.4)),
    );

/// ऐप: खाता — किसका कितना बाकी
class KhataScreen extends StatefulWidget {
  final bool startVoice;
  const KhataScreen({super.key, this.startVoice = false});
  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen> with WidgetsBindingObserver {
  Khata k = Khata();
  bool ready = false;
  String tab = 'c';
  bool searching = false;
  String q = '';
  String sort = 'recent';
  final stt = SpeechToText();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load().then((_) {
      if (widget.startVoice && mounted) _voice();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final nk = await Khata.load();
    if (!mounted) return;
    setState(() {
      k = nk;
      ready = true;
    });
    for (final m in nk.autoMsgs) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ $m — अपने आप')));
    }
  }

  bool _isDue(KCustomer c) {
    if (c.bal <= 0 || c.promise == 0) return false;
    final n = DateTime.now();
    return c.promise < DateTime(n.year, n.month, n.day + 1).millisecondsSinceEpoch;
  }

  Widget _catChips(String cat, void Function(String) on) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final ct in k.cats)
          ChoiceChip(
            label: Text(ct.$2),
            selected: cat == ct.$1,
            showCheckmark: false,
            selectedColor: B.gold,
            backgroundColor: B.panel2,
            labelStyle: TextStyle(color: cat == ct.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600),
            onSelected: (_) => on(ct.$1),
          ),
      ]);

  Future<KCustomer?> _addCustomer({String name = ''}) async {
    final nC = TextEditingController(text: name);
    final pC = TextEditingController();
    var cat = (tab == 'due' || tab == 'rem') ? 'c' : tab;
    final ok = await openSheet<bool>(
      context,
      StatefulBuilder(
        builder: (c, set) => Scaffold(
          backgroundColor: B.ink,
          appBar: AppBar(
            backgroundColor: B.ink,
            automaticallyImplyLeading: false,
            title: Text('नया खाता', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
            actions: [closeX(c)],
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final r = await Native.pickContact();
                if (r == null) return;
                final ph = r.$2.length > 10 ? r.$2.substring(r.$2.length - 10) : r.$2;
                set(() {
                  if (r.$1.isNotEmpty) nC.text = r.$1;
                  pC.text = ph;
                });
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
                child: Row(children: [
                  Icon(Icons.contacts_outlined, color: B.gold2),
                  const SizedBox(width: 10),
                  Expanded(child: Text('फ़ोन के संपर्क से चुनें', style: TextStyle(color: B.txt, fontWeight: FontWeight.w600))),
                  Icon(Icons.chevron_right_rounded, color: B.dim),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            TextField(controller: nC, autofocus: name.isEmpty, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'नाम', hintText: 'जैसे रमेश किराना')),
            const SizedBox(height: 10),
            TextField(controller: pC, keyboardType: TextInputType.phone, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'मोबाइल नंबर (WhatsApp के लिए)')),
            const SizedBox(height: 14),
            Text('श्रेणी', style: TextStyle(color: B.dim, fontSize: 12.5)),
            const SizedBox(height: 6),
            _catChips(cat, (v) => set(() => cat = v)),
            const SizedBox(height: 20),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: () => Navigator.pop(c, nC.text.trim().isNotEmpty),
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                child: const Text('✓ खाता जोड़ें', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
          ]),
        ),
      ),
      h: 0.7,
    );
    if (ok != true) return null;
    final c = KCustomer(DateTime.now().microsecondsSinceEpoch.toString(), nC.text.trim(), pC.text.replaceAll(RegExp(r'\D'), ''), cat: cat);
    setState(() => k.list.add(c));
    await k.save();
    return c;
  }

  Future<String?> _ask(String title, String hint, {String init = ''}) async {
    final c = TextEditingController(text: init);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text(title, style: TextStyle(color: B.gold2)),
        content: TextField(controller: c, autofocus: true, style: TextStyle(color: B.txt), decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('रद्द करें', style: TextStyle(color: B.dim))),
          FilledButton(
            onPressed: () => Navigator.pop(d, c.text.trim().isNotEmpty),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: const Text('सेव'),
          ),
        ],
      ),
    );
    return ok == true ? c.text.trim() : null;
  }

  Future<void> _addCat() async {
    final n = await _ask('नई श्रेणी', 'जैसे कारीगर, रिश्तेदार, स्टाफ़');
    if (n == null) return;
    final id = 'x${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      k.cats.add((id, n));
      tab = id;
    });
    await k.save();
  }

  Future<void> _catMenu(String id, String name) async {
    if (id == 'c' || id == 's' || id == 'due' || id == 'rem') return;
    final used = k.list.any((c) => c.cat == id);
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: Icon(Icons.edit_outlined, color: B.gold2), title: Text('"$name" का नाम बदलें', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, 'r')),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: used ? B.dim : _red),
            title: Text(used ? 'पहले इसके खाते दूसरी श्रेणी में ले जाएँ' : 'श्रेणी हटाएँ', style: TextStyle(color: used ? B.dim : _red)),
            onTap: used ? null : () => Navigator.pop(s, 'd'),
          ),
        ]),
      ),
    );
    if (r == 'd') {
      setState(() {
        k.cats.removeWhere((c) => c.$1 == id);
        tab = 'c';
      });
      await k.save();
    }
    if (r == 'r') {
      final n = await _ask('नया नाम', name, init: name);
      if (n != null) {
        final i = k.cats.indexWhere((e) => e.$1 == id);
        setState(() => k.cats[i] = (id, n));
        await k.save();
      }
    }
  }

  // ───── बोलकर: "रमेश 500 उधार" ─────
  Future<void> _voice() async {
    final heard = await listenOnce(context, stt, hint: 'बोलिए… जैसे "रमेश 500 उधार"', sub: 'या "सुनीता ने 200 दिए"');
    if (heard == null || heard.isEmpty || !mounted) return;
    final v = VoiceEntry.parse(heard);
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('समझ नहीं आया: "$heard" — नाम और रकम बोलें')));
      return;
    }
    KCustomer? c;
    for (final x in k.list) {
      if (x.name.contains(v.name) || v.name.contains(x.name.split(' ').first)) {
        c = x;
        break;
      }
    }
    c ??= await _addCustomer(name: v.name);
    if (c == null || !mounted) return;
    final cc = c;
    final e = await openSheet<KEntry>(context, EntryPage(c: cc, kind: v.k, amount: v.amt, note: v.note), h: 0.9);
    if (e != null) {
      cc.entries.add(e);
      await k.save();
      setState(() {});
    }
  }

  Future<void> _sortMenu() async {
    final r = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: B.panel,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in [('recent', 'हाल के लेन-देन पहले'), ('big', 'ज़्यादा बाकी पहले'), ('name', 'नाम से')])
            ListTile(
              title: Text(o.$2, style: TextStyle(color: B.txt)),
              trailing: sort == o.$1 ? Icon(Icons.check_rounded, color: B.gold2) : null,
              onTap: () => Navigator.pop(s, o.$1),
            ),
          Divider(color: B.line),
          ListTile(
            leading: Icon(Icons.notifications_active_outlined, color: B.gold2),
            title: Text('पुराने बाकी — सबको एक साथ याद', style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
            onTap: () => Navigator.pop(s, 'bulk'),
          ),
        ]),
      ),
    );
    if (r == 'bulk') {
      if (!mounted) return;
      final n = await openSheet<int>(context, BulkRemind(k: k), h: 0.9);
      if (n != null && n > 0 && mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ $n ग्राहकों को याद लग गई')));
      }
      return;
    }
    if (r != null) setState(() => sort = r);
  }

  @override
  Widget build(BuildContext context) {
    final nCust = k.list.where((c) => !c.supplier).length;
    final nSup = k.list.where((c) => c.supplier).length;
    final dueCount = k.list.where(_isDue).length;
    final remCount = k.todayRem.length;
    var list = k.list.where((c) => tab == 'due' ? _isDue(c) : (tab == 'rem' ? c.upcoming.isNotEmpty : c.cat == tab)).toList();
    if (q.isNotEmpty) list = k.list.where((c) => c.name.toLowerCase().contains(q.toLowerCase()) || c.phone.contains(q)).toList();
    list.sort((a, b) {
      if (sort == 'big') return b.bal.abs().compareTo(a.bal.abs());
      if (sort == 'name') return a.name.compareTo(b.name);
      return b.last.compareTo(a.last);
    });
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text('खाता', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'बैकअप',
            icon: Icon(Icons.cloud_upload_outlined, color: B.gold2),
            onPressed: () => openSheet(context, const BackupScreen()),
          ),
        ],
      ),
      body: !ready
          ? const SizedBox()
          : ListView(padding: const EdgeInsets.only(bottom: 16), children: [
              Container(
                margin: const EdgeInsets.fromLTRB(14, 2, 14, 0),
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: _sumBox('आपको लेने हैं', k.lene, _red)),
                    Container(width: 1, height: 42, color: B.line, margin: const EdgeInsets.symmetric(horizontal: 12)),
                    Expanded(child: _sumBox('आपको देने हैं', k.dene, _green)),
                  ]),
                  Divider(color: B.line, height: 18),
                  Row(children: [
                    Icon(Icons.person_outline_rounded, size: 15, color: B.dim),
                    const SizedBox(width: 5),
                    Text('$nCust ग्राहक · $nSup सप्लायर', style: TextStyle(color: B.dim, fontSize: 12)),
                    const Spacer(),
                    InkWell(onTap: _sortMenu, child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.filter_list_rounded, color: B.dim, size: 20))),
                  ]),
                ]),
              ),
              SizedBox(
                height: 54,
                child: Row(children: [
                  Expanded(
                    child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(14, 10, 4, 8), children: [
                      for (final c in k.cats) _tab(c.$1, c.$2),
                      _tab('rem', '🔔 याद', badge: remCount),
                      _tab('due', 'आज वसूली', badge: dueCount),
                      GestureDetector(
                        onTap: _addCat,
                        child: Container(
                          width: 34,
                          margin: const EdgeInsets.only(left: 2),
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: B.goldDeep)),
                          child: Icon(Icons.add_rounded, color: B.gold2, size: 18),
                        ),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12, top: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() {
                        searching = !searching;
                        if (!searching) q = '';
                      }),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: B.line), color: searching ? B.panel2 : null),
                        child: Icon(searching ? Icons.close_rounded : Icons.search_rounded, color: B.gold2, size: 19),
                      ),
                    ),
                  ),
                ]),
              ),
              if (searching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                  child: TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() => q = v.trim()),
                    style: TextStyle(color: B.txt),
                    decoration: InputDecoration(hintText: 'नाम या नंबर से खोजें (सारी श्रेणियों में)', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: B.dim)),
                  ),
                ),
              for (final p in k.pending) _pendingCard(p),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(30, 50, 30, 0),
                  child: Text(
                      tab == 'rem' ? 'किसी की याद नहीं लगी।\nग्राहक के हिसाब में 🔔 दबाकर तारीख़ें चुनें।' : tab == 'due' ? 'आज किसी से वसूली नहीं।\nग्राहक के हिसाब में "तारीख़" लगाएँ, उस दिन यहाँ दिखेगा।' : 'अभी कोई खाता नहीं।\nनीचे "जोड़ें" दबाएँ, या "बोलो" दबाकर कहें "रमेश 500 उधार"।',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: B.dim, height: 1.6)),
                ),
              for (final c in list) _row(c),
            ]),
      bottomNavigationBar: !ready
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: Row(children: [
                  Expanded(child: _halfBtn(Icons.mic_none_rounded, 'बोलो', _voice, gold: false)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _halfBtn(Icons.person_add_alt_1_outlined, tab == 's' ? 'सप्लायर जोड़ें' : 'ग्राहक जोड़ें', () async {
                      final c = await _addCustomer();
                      if (c != null && mounted) {
                        await openSheet(context, CustomerScreen(c: c, k: k), h: 0.97);
                        setState(() {});
                      }
                    }),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _halfBtn(IconData i, String t, VoidCallback onTap, {bool gold = true}) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            gradient: gold ? B.goldGrad : null,
            color: gold ? null : B.panel2,
            borderRadius: BorderRadius.circular(16),
            border: gold ? null : Border.all(color: B.goldDeep),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, color: gold ? B.onGold : B.gold2, size: 20),
            const SizedBox(width: 7),
            Text(t, style: TextStyle(color: gold ? B.onGold : B.gold2, fontWeight: FontWeight.w800, fontSize: 14.5)),
          ]),
        ),
      );

  Widget _tab(String id, String name, {int badge = 0}) {
    final on = tab == id && q.isEmpty;
    return GestureDetector(
      onTap: () => setState(() => tab = id),
      onLongPress: () => _catMenu(id, name),
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? B.goldDeep.withValues(alpha: 0.16) : B.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? B.goldDeep : B.line, width: 1.2),
        ),
        child: Row(children: [
          Text(name, style: TextStyle(color: on ? B.gold2 : B.txt, fontWeight: FontWeight.w600, fontSize: 12.5)),
          if (badge > 0)
            Container(
              margin: const EdgeInsets.only(left: 5),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: const Color(0xFFE5534B), borderRadius: BorderRadius.circular(8)),
              child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    );
  }

  Widget _sumBox(String t, double v, Color col) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: TextStyle(fontSize: 12, color: B.dim)),
        FittedBox(child: Text(rs(v), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: col))),
      ]);

  Widget _pendingCard(KPending p) => Container(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _rcvBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: _rcvBr)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.call_received_rounded, color: _green, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text('${rs(p.tx.amt)} आए · ${p.tx.from.isEmpty ? 'नाम नहीं आया' : p.tx.from}', style: TextStyle(color: _green, fontWeight: FontWeight.w700))),
          ]),
          Text('${p.tx.app} · ${_d(p.tx.t)} ${hhmm(p.tx.t)} — किसके खाते में जोड़ें?', style: TextStyle(color: B.dim, fontSize: 12)),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(
              onPressed: () => _assign(p),
              style: FilledButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
              child: const Text('ग्राहक चुनें'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                await k.skip(p);
                setState(() {});
              },
              child: Text('किसी खाते का नहीं', style: TextStyle(color: B.dim)),
            ),
          ]),
        ]),
      );

  Future<void> _assign(KPending p) async {
    final dues = k.list.where((c) => !c.supplier && c.bal > 0).toList()..sort((a, b) => b.bal.compareTo(a.bal));
    final c = await showModalBottomSheet<KCustomer>(
      context: context,
      backgroundColor: B.panel,
      builder: (sc) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          Padding(padding: const EdgeInsets.all(8), child: Text('किसने भेजे?', style: TextStyle(color: B.gold2, fontSize: 16, fontWeight: FontWeight.w700))),
          for (final c in dues)
            ListTile(
              leading: _avatar(c.name, size: 36),
              title: Text(c.name, style: TextStyle(color: B.txt)),
              trailing: Text(rs(c.bal), style: TextStyle(color: _red, fontWeight: FontWeight.w700)),
              onTap: () => Navigator.pop(sc, c),
            ),
        ]),
      ),
    );
    if (c == null) return;
    await k.assign(p, c);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ ${c.name} के खाते में ${rs(p.tx.amt)} जुड़ गए। अगली बार अपने आप पहचान लेगा।')));
  }

  Widget _row(KCustomer c) {
    final b = c.bal;
    final le = c.lastEntry;
    final sub = le == null
        ? 'जोड़ा'
        : le.del
            ? 'एंट्री हटाई · ${_ago(le.delAt)}'
            : '${rs(le.a)} ${le.k == 'u' ? c.uShort : c.mLabel} · ${_ago(le.t)}';
    final promise = c.promise > 0 && b > 0 ? ' · ${_d(DateTime.fromMillisecondsSinceEpoch(c.promise))} को देंगे' : '';
    return InkWell(
      onTap: () async {
        await openSheet(context, CustomerScreen(c: c, k: k), h: 0.97);
        setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: B.line.withValues(alpha: 0.6)))),
        child: Row(children: [
          remBadge(_avatar(c.name), c.upcoming.isNotEmpty),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: TextStyle(color: B.txt, fontSize: 15, fontWeight: FontWeight.w600)),
              Row(children: [
                Icon(le == null ? Icons.person_outline_rounded : Icons.check_rounded, size: 13, color: B.dim),
                const SizedBox(width: 3),
                Expanded(child: Text('$sub$promise', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 12))),
              ]),
              if (c.upcoming.isNotEmpty)
                Text('🔔 याद: ${c.upcoming.take(3).map((r) => _d(DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt()))).join(', ')}',
                    style: TextStyle(color: c.remToday ? B.gold : B.gold2, fontSize: 11.5, fontWeight: c.remToday ? FontWeight.w700 : FontWeight.w500)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rs(b.abs()), style: TextStyle(color: b > 0 ? _red : (b < 0 ? _green : B.dim), fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text(b > 0 ? 'लेने हैं' : (b < 0 ? 'देने हैं' : 'चुकता'), style: TextStyle(color: B.dim, fontSize: 11)),
          ]),
        ]),
      ),
    );
  }
}

/// एक बार सुनें (बोलकर लिखना)
Future<String?> listenOnce(BuildContext context, SpeechToText stt, {String hint = 'बोलिए…', String sub = ''}) async {
  final ok = await stt.initialize();
  if (!ok) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('माइक नहीं खुला — बोलो को माइक की अनुमति दें')));
    return null;
  }
  if (!context.mounted) return null;
  String heard = '';
  await showModalBottomSheet(
    context: context,
    backgroundColor: B.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sc) => StatefulBuilder(builder: (sc, set) {
      if (!stt.isListening && heard.isEmpty) {
        stt.listen(
          localeId: 'hi_IN',
          listenFor: const Duration(seconds: 10),
          onResult: (r) {
            set(() => heard = r.recognizedWords);
            if (r.finalResult) {
              Future.delayed(const Duration(milliseconds: 400), () {
                if (sc.mounted) Navigator.pop(sc);
              });
            }
          },
        );
      }
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 26),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 70,
              height: 70,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: B.goldGrad),
              child: const Icon(Icons.mic_rounded, color: B.onGold, size: 34),
            ),
            const SizedBox(height: 14),
            Text(heard.isEmpty ? hint : heard, textAlign: TextAlign.center, style: TextStyle(color: heard.isEmpty ? B.dim : B.txt, fontSize: 17)),
            if (sub.isNotEmpty) ...[const SizedBox(height: 6), Text(sub, style: TextStyle(color: B.dim, fontSize: 12.5))],
          ]),
        ),
      );
    }),
  );
  await stt.stop();
  return heard;
}

/// फ़ोटो जोड़ें: कैमरा या गैलरी (कई)
Future<List<String>> pickPhotos(BuildContext context) async {
  final src = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: B.panel,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (s) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.all(8), child: Text('फ़ोटो जोड़ें', style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 16))),
          ListTile(
            leading: CircleAvatar(backgroundColor: B.panel2, child: Icon(Icons.photo_camera_outlined, color: B.gold2)),
            title: Text('कैमरे से खींचें', style: TextStyle(color: B.txt)),
            subtitle: Text('बिल, माल या कपड़े की फ़ोटो अभी', style: TextStyle(color: B.dim)),
            onTap: () => Navigator.pop(s, 'cam'),
          ),
          ListTile(
            leading: CircleAvatar(backgroundColor: B.panel2, child: Icon(Icons.photo_library_outlined, color: B.gold2)),
            title: Text('गैलरी से चुनें', style: TextStyle(color: B.txt)),
            subtitle: Text('एक साथ कई फ़ोटो', style: TextStyle(color: B.dim)),
            onTap: () => Navigator.pop(s, 'gal'),
          ),
        ]),
      ),
    ),
  );
  if (src == null) return [];
  final picker = ImagePicker();
  List<XFile> files = [];
  try {
    if (src == 'cam') {
      final x = await picker.pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1400);
      if (x != null) files = [x];
    } else {
      files = await picker.pickMultiImage(imageQuality: 70, maxWidth: 1400);
    }
  } catch (_) {}
  final dir = await getApplicationDocumentsDirectory();
  final out = <String>[];
  for (int i = 0; i < files.length; i++) {
    final f = await File(files[i].path).copy('${dir.path}/kh_${DateTime.now().millisecondsSinceEpoch}_$i.jpg');
    out.add(f.path);
  }
  return out;
}

void openPhoto(BuildContext context, String path) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, automaticallyImplyLeading: false, actions: [closeX(context)]),
          body: Center(child: InteractiveViewer(maxScale: 5, child: Image.file(File(path)))),
        ),
      ),
    );

// ═════════════ एक ग्राहक का हिसाब (चैट जैसा) ═════════════
class CustomerScreen extends StatefulWidget {
  final KCustomer c;
  final Khata k;
  const CustomerScreen({super.key, required this.c, required this.k});
  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  KCustomer get c => widget.c;
  Khata get k => widget.k;
  bool panel = true;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  void _toEnd() {
    if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
  }

  String get _phone91 {
    final p = c.phone.replaceAll(RegExp(r'\D'), '');
    return p.length == 10 ? '91$p' : p;
  }

  Future<void> _remind() async {
    final w = await Wallet.load();
    final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
    final upi = w.cur?.upi ?? '';
    final msg = c.supplier
        ? 'नमस्ते ${c.name} जी 🙏\n$shop का आपके यहाँ ${rs(c.bal.abs())} का हिसाब है।\nधन्यवाद — $shop'
        : 'नमस्ते ${c.name} जी 🙏\n$shop में आपका *${rs(c.bal)}* बाकी है।${upi.isNotEmpty ? '\nUPI ID: $upi' : ''}\nधन्यवाद — $shop';
    final url = c.phone.isEmpty ? 'https://wa.me/?text=${Uri.encodeComponent(msg)}' : 'https://wa.me/$_phone91?text=${Uri.encodeComponent(msg)}';
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (ok) {
      c.remind = DateTime.now().millisecondsSinceEpoch;
      await k.save();
      if (mounted) setState(() {});
    }
  }

  Future<void> _sendQr() async {
    final w = await Wallet.load();
    final u = w.cur;
    if (u == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('पहले "QR और पैसे" में अपनी UPI ID जोड़ें')));
      return;
    }
    final amt = c.bal > 0 ? c.bal.round() : 0;
    final data = w.upiLink(u, amt);
    const W = 720.0, H = 960.0;
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, W, H), const Radius.circular(40)), Paint()..color = const Color(0xFFFBF6EA));
    void text(String s, double y, double size, {Color col = const Color(0xFF1D1609), FontWeight fw = FontWeight.w700}) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: size, color: col, fontWeight: fw)),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: W - 60);
      tp.paint(cv, Offset((W - tp.width) / 2, y));
    }

    text(u.name.isEmpty ? 'मेरी दुकान' : u.name, 50, 40);
    text(amt > 0 ? '₹ $amt' : 'रकम ग्राहक भरेगा', 110, amt > 0 ? 64 : 32);
    cv.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(110, 220, 500, 500), const Radius.circular(28)), Paint()..color = Colors.white);
    final qp = QrPainter(data: data, version: QrVersions.auto, errorCorrectionLevel: QrErrorCorrectLevel.M);
    cv.save();
    cv.translate(140, 250);
    qp.paint(cv, const Size(440, 440));
    cv.restore();
    text(u.upi, 740, 26, col: const Color(0xFF8A7B5C), fw: FontWeight.w400);
    text('${c.name} जी — स्कैन करके भुगतान करें', 800, 28, fw: FontWeight.w500);
    final img = await rec.endRecording().toImage(W.toInt(), H.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/khata_qr.png');
    await f.writeAsBytes(bytes!.buffer.asUint8List());
    await Share.shareXFiles([XFile(f.path)], text: '${c.name} जी, आपका ${rs(c.bal)} बाकी है — इस QR से भुगतान करें 🙏');
  }

  Future<void> _call() async {
    if (c.phone.isEmpty) return;
    try {
      await AndroidIntent(action: 'android.intent.action.DIAL', data: 'tel:${c.phone}').launch();
    } catch (_) {}
  }

  Future<void> _edit() async {
    final nC = TextEditingController(text: c.name);
    final pC = TextEditingController(text: c.phone);
    var cat = c.cat;
    final r = await showDialog<String>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('खाता बदलें', style: TextStyle(color: B.gold2)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: nC, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'नाम')),
              const SizedBox(height: 10),
              TextField(controller: pC, keyboardType: TextInputType.phone, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'मोबाइल नंबर')),
              const SizedBox(height: 12),
              Text('श्रेणी बदलें (ग्राहक / सप्लायर / आपकी श्रेणी)', style: TextStyle(color: B.dim, fontSize: 12.5)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final ct in k.cats)
                  ChoiceChip(
                    label: Text(ct.$2),
                    selected: cat == ct.$1,
                    showCheckmark: false,
                    selectedColor: B.gold,
                    backgroundColor: B.panel2,
                    labelStyle: TextStyle(color: cat == ct.$1 ? B.onGold : B.txt, fontWeight: FontWeight.w600),
                    onSelected: (_) => set(() => cat = ct.$1),
                  ),
              ]),
              if (c.alias.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('UPI में नाम: ${c.alias.join(', ')}', style: TextStyle(color: B.dim, fontSize: 12)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, 'del'), child: Text('खाता हटाएँ', style: TextStyle(color: _red))),
            FilledButton(
              onPressed: () => Navigator.pop(dc, 'ok'),
              style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
              child: const Text('सेव'),
            ),
          ],
        ),
      ),
    );
    if (r == 'ok') {
      c.name = nC.text.trim().isEmpty ? c.name : nC.text.trim();
      c.phone = pC.text.replaceAll(RegExp(r'\D'), '');
      c.cat = cat;
      await k.save();
      setState(() {});
    }
    if (r == 'del' && mounted) {
      if (!await Pin.ask(context, why: 'खाता हटाने के लिए')) return;
      if (!mounted) return;
      final sure = await showDialog<bool>(
        context: context,
        builder: (dc) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('${c.name} का पूरा खाता हटाएँ?', style: TextStyle(color: B.txt)),
          content: Text('इसके सारे लेन-देन भी हट जाएँगे।', style: TextStyle(color: B.dim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('नहीं')),
            TextButton(onPressed: () => Navigator.pop(dc, true), child: Text('हाँ, हटाएँ', style: TextStyle(color: _red))),
          ],
        ),
      );
      if (sure == true) {
        k.list.removeWhere((x) => x.id == c.id);
        await k.save();
        if (mounted) Navigator.pop(context);
      }
    }
  }

  Future<void> _add(String kind) async {
    final e = await openSheet<KEntry>(context, EntryPage(c: c, kind: kind), h: 0.9);
    if (e == null) return;
    final before = c.bal;
    c.entries.add(e);
    await k.save();
    setState(() {});
    if (c.limit > 0 && c.bal > c.limit && mounted) {
      showDialog(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('⚠ उधार सीमा पार', style: TextStyle(color: _red)),
          content: Text('${c.name} की सीमा ${rs(c.limit)} है।\nअब बाकी ${rs(c.bal)} हो गया${before <= c.limit ? '' : ' (पहले से ऊपर था)'}।', style: TextStyle(color: B.txt, height: 1.5)),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('ठीक है'))],
        ),
      );
    }
    Future.delayed(const Duration(milliseconds: 250), () {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = c.bal;
    final es = [...c.entries]..sort((a, b) => a.bd != b.bd ? a.bd.compareTo(b.bd) : a.t.compareTo(b.t));
    final rows = <Widget>[];
    DateTime? last;
    double run = 0;
    for (final e in es) {
      if (last == null || !_same(last, e.billTime)) {
        rows.add(Center(
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(10)),
            child: Text(_dayChip(e.billTime), style: TextStyle(color: B.dim, fontSize: 11.5)),
          ),
        ));
        last = e.billTime;
      }
      if (!e.del) run += (e.k == 'u' ? e.a : -e.a) * (c.supplier ? -1 : 1);
      rows.add(_bubble(e, run));
    }
    final catName = k.cats.firstWhere((x) => x.$1 == c.cat, orElse: () => ('c', 'ग्राहक')).$2;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        titleSpacing: 14,
        title: InkWell(
          onTap: _profile,
          child: Row(children: [
            remBadge(_avatar(c.name, size: 38), c.upcoming.isNotEmpty),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 16.5)),
                Text('${c.phone.isEmpty ? '' : '${c.phone} · '}$catName', style: TextStyle(color: B.gold2, fontSize: 11.5)),
              ]),
            ),
          ]),
        ),
        actions: [
          IconButton(tooltip: 'हिसाब PDF', onPressed: () => shareStatement(context, c), icon: Icon(Icons.picture_as_pdf_outlined, color: B.gold2)),
          IconButton(onPressed: _edit, icon: Icon(Icons.edit_outlined, color: B.gold2)),
          closeX(context),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: es.isEmpty
              ? Center(child: Text('अभी कोई लेन-देन नहीं\nनीचे "${c.uLabel}" या "${c.mLabel}" दबाएँ', textAlign: TextAlign.center, style: TextStyle(color: B.dim, height: 1.6)))
              : ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: rows),
        ),
        Container(
          decoration: BoxDecoration(color: B.ink, border: Border(top: BorderSide(color: B.line)), borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                InkWell(
                  onTap: () => setState(() => panel = !panel),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 40),
                    child: Icon(panel ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded, color: B.dim),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  child: !panel
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(children: [
                            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(b >= 0 ? 'कुल बाकी (लेने हैं)' : 'कुल (देने हैं)', style: TextStyle(color: B.dim, fontSize: 11.5)),
                              Text(rs(b.abs()), style: TextStyle(color: b > 0 ? _red : (b < 0 ? _green : B.dim), fontSize: 21, fontWeight: FontWeight.w800)),
                              if (c.upcoming.isNotEmpty)
                                Text('🔔 याद: ${c.upcoming.take(3).map((r) => _d(DateTime.fromMillisecondsSinceEpoch((r['t'] as num).toInt()))).join(', ')}', style: TextStyle(color: B.gold2, fontSize: 11))
                              else if (c.promise > 0 && b > 0)
                                Text('वादा: ${_d(DateTime.fromMillisecondsSinceEpoch(c.promise))}', style: TextStyle(color: B.gold2, fontSize: 11)),
                            ]),
                            const Spacer(),
                            _act(Icons.chat_outlined, _remind, wa: true),
                            _act(Icons.qr_code_2_rounded, _sendQr),
                            _act(Icons.call_outlined, c.phone.isEmpty ? null : _call),
                            _act(Icons.notifications_none_rounded, _reminders, gold: c.upcoming.isNotEmpty),
                          ]),
                        ),
                ),
                Row(children: [
                  Expanded(child: _big(Icons.south_rounded, c.mLabel, _rcvBg, _green, _rcvBr, 'm')),
                  const SizedBox(width: 10),
                  Expanded(child: _big(Icons.north_rounded, c.uLabel, _giveBg, _red, _giveBr, 'u')),
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _bubble(KEntry e, double run) {
    final give = e.k == 'u';
    final edited = e.hist.isNotEmpty && !e.del;
    final old = e.hist.isNotEmpty ? e.hist.first : null;
    const strike = TextDecoration.lineThrough;
    final bubble = GestureDetector(
      onTap: () async {
        await openSheet(context, EntryDetail(c: c, k: k, e: e), h: 0.72);
        setState(() {});
      },
      child: Opacity(
        opacity: e.del ? 0.55 : 1,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
          margin: const EdgeInsets.only(top: 6, bottom: 2),
          padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
          decoration: BoxDecoration(
            color: give ? _giveBg : _rcvBg,
            border: Border.all(color: give ? _giveBr : _rcvBr),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(give ? 16 : 4),
              topRight: Radius.circular(give ? 4 : 16),
              bottomLeft: const Radius.circular(16),
              bottomRight: const Radius.circular(16),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(give ? Icons.north_rounded : Icons.south_rounded, size: 17, color: give ? _red : _green),
              const SizedBox(width: 5),
              Text(rs(e.a), style: TextStyle(color: B.txt, fontSize: 18, fontWeight: FontWeight.w800, decoration: e.del ? strike : null, decorationThickness: 2)),
              if (edited && old != null && (old['a'] as num).toDouble() != e.a) ...[
                const SizedBox(width: 6),
                Text(rs((old['a'] as num).toDouble()), style: TextStyle(color: B.dim, fontSize: 12.5, decoration: strike)),
              ],
              const SizedBox(width: 12),
              Text(stamp(e.time), style: TextStyle(color: B.dim, fontSize: 10.5)),
            ]),
            if (e.photos.isNotEmpty) ...[
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(children: [
                  Image.file(File(e.photos.first), height: 130, width: 230, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 10)),
                  if (e.photos.length > 1)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                        child: Text('+${e.photos.length - 1}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                      ),
                    ),
                ]),
              ),
            ],
            if (e.note.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(e.note, style: TextStyle(color: B.txt, fontSize: 13, decoration: e.del ? strike : null)),
            ],
            if (e.auto) Text('UPI से अपने आप ✓', style: TextStyle(color: B.dim, fontSize: 11)),
            if (e.del)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('हटाई गई · ${_d(DateTime.fromMillisecondsSinceEpoch(e.delAt))} ${hhmm(DateTime.fromMillisecondsSinceEpoch(e.delAt))}',
                    style: TextStyle(color: _red, fontSize: 11, fontWeight: FontWeight.w600)),
              )
            else if (edited)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('✎ बदली गई (${e.hist.length} बार) — टैप करके देखें', style: TextStyle(color: B.gold2, fontSize: 11)),
              ),
          ]),
        ),
      ),
    );
    return Column(crossAxisAlignment: give ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      bubble,
      if (!e.del)
        Padding(
          padding: const EdgeInsets.only(bottom: 4, left: 2, right: 2),
          child: Text(run >= 0 ? '${rs(run)} बाकी' : '${rs(-run)} देने हैं', style: TextStyle(color: B.dim, fontSize: 11)),
        ),
    ]);
  }

  Future<void> _reminders() async {
    await openSheet(context, ReminderSheet(c: c, k: k), h: 0.86);
    if (mounted) setState(() {});
  }

  Future<void> _profile() async {
    await openSheet(context, CustomerProfile(c: c, k: k), h: 0.94);
    if (!mounted) return;
    if (!k.list.contains(c)) {
      Navigator.pop(context);
      return;
    }
    setState(() {});
  }

  Widget _act(IconData i, VoidCallback? onTap, {bool wa = false, bool gold = false}) => Padding(
        padding: const EdgeInsets.only(left: 7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Opacity(
            opacity: onTap == null ? 0.35 : 1,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: wa ? _waBg : B.panel2, borderRadius: BorderRadius.circular(12), border: gold ? Border.all(color: B.gold, width: 1.4) : null),
              child: Icon(i, size: 19, color: wa ? _waFg : B.gold2),
            ),
          ),
        ),
      );

  Widget _big(IconData i, String t, Color bg, Color fg, Color br, String kind) => InkWell(
        onTap: () => _add(kind),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 50,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: br)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, color: fg, size: 19),
            const SizedBox(width: 6),
            Text(t, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 15)),
          ]),
        ),
      );
}

// ═════════════ उधार / पैसा जोड़ना या बदलना — कैलकुलेटर पैड ═════════════
class EntryPage extends StatefulWidget {
  final KCustomer c;
  final String kind;
  final double amount;
  final String note;
  final KEntry? edit;
  const EntryPage({super.key, required this.c, this.kind = 'u', this.amount = 0, this.note = '', this.edit});
  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  late String kind = widget.edit?.k ?? widget.kind;
  late String expr = _fmtNum(widget.edit?.a ?? widget.amount);
  late final noteC = TextEditingController(text: widget.edit?.note ?? widget.note);
  late DateTime bill = widget.edit?.billTime ?? DateTime.now();
  late List<String> photos = [...?widget.edit?.photos];
  final stt = SpeechToText();

  static String _fmtNum(double v) => v <= 0 ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

  /// "7000+830×2" → 8660 (× पहले, फिर + −)
  static double? eval(String s) {
    if (s.isEmpty) return 0;
    final toks = RegExp(r'(\d+\.?\d*|[+\-×])').allMatches(s).map((m) => m.group(0)!).toList();
    final nums = <double>[];
    final ops = <String>[];
    double? cur;
    String? pend;
    for (final t in toks) {
      if (t == '+' || t == '-' || t == '×') {
        pend = t;
        continue;
      }
      final v = double.tryParse(t);
      if (v == null) return null;
      if (cur == null) {
        cur = v;
      } else if (pend == '×') {
        cur = cur * v;
      } else {
        nums.add(cur);
        ops.add(pend ?? '+');
        cur = v;
      }
      pend = null;
    }
    if (cur != null) nums.add(cur);
    var r = nums.isEmpty ? 0.0 : nums.first;
    for (int i = 1; i < nums.length; i++) {
      r = ops[i - 1] == '-' ? r - nums[i] : r + nums[i];
    }
    return r;
  }

  bool get _hasOp => RegExp(r'[+\-×]').hasMatch(expr);

  void _tap(String k) => setState(() {
        if (k == '⌫') {
          if (expr.isNotEmpty) expr = expr.substring(0, expr.length - 1);
        } else if (k == '=') {
          final v = eval(expr);
          if (v != null) expr = _fmtNum(v);
        } else if (k == '+' || k == '-' || k == '×') {
          if (expr.isEmpty) return;
          final l = expr[expr.length - 1];
          if (l == '+' || l == '-' || l == '×') expr = expr.substring(0, expr.length - 1);
          expr += k;
        } else if (k == '.') {
          final lastNum = expr.split(RegExp(r'[+\-×]')).last;
          if (!lastNum.contains('.')) expr += lastNum.isEmpty ? '0.' : '.';
        } else if (expr.length < 24) {
          expr += k;
        }
      });

  Future<void> _date() async {
    final d = await showDatePicker(context: context, initialDate: bill, firstDate: DateTime(2015), lastDate: DateTime.now());
    if (d != null) setState(() => bill = DateTime(d.year, d.month, d.day, bill.hour, bill.minute));
  }

  Future<void> _mic() async {
    final h = await listenOnce(context, stt, hint: 'बोलिए… जैसे "लहंगा कोटी 2 मीटर"');
    if (h != null && h.isNotEmpty) setState(() => noteC.text = noteC.text.isEmpty ? h : '${noteC.text} $h');
  }

  Future<void> _addPhotos() async {
    final p = await pickPhotos(context);
    if (p.isNotEmpty) setState(() => photos.addAll(p));
  }

  void _save() {
    final a = eval(expr) ?? 0;
    if (a <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('रकम डालें')));
      return;
    }
    final ed = widget.edit;
    if (ed != null) {
      ed.snapshot('बदली');
      ed
        ..a = a
        ..k = kind
        ..note = noteC.text.trim()
        ..bd = bill.millisecondsSinceEpoch
        ..photos = photos;
      Navigator.pop(context, ed);
      return;
    }
    final now = DateTime.now();
    final bd = _same(bill, now) ? now.millisecondsSinceEpoch : DateTime(bill.year, bill.month, bill.day, 12).millisecondsSinceEpoch;
    Navigator.pop(context, KEntry(now.millisecondsSinceEpoch, kind, a, bd: bd, note: noteC.text.trim(), photos: photos));
  }

  @override
  Widget build(BuildContext context) {
    final col = kind == 'u' ? _red : _green;
    final val = eval(expr) ?? 0;
    final c = widget.c;
    Widget key(String k) {
      final op = k == '+' || k == '-' || k == '×';
      final eq = k == '=';
      final del = k == '⌫';
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _tap(k),
            onLongPress: del ? () => setState(() => expr = '') : null,
            child: Container(
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: eq ? B.goldDeep : (del ? _giveBg : (op ? B.goldDeep.withValues(alpha: 0.15) : B.panel2)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: del
                  ? Icon(Icons.backspace_outlined, color: _red, size: 20)
                  : Text(k == '-' ? '−' : k, style: TextStyle(color: eq ? Colors.white : (op ? B.gold2 : B.txt), fontSize: 20, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        titleSpacing: 0,
        title: Row(children: [
          _avatar(c.name, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 15.5)),
              Text(widget.edit != null ? 'एंट्री बदलें' : '${rs(c.bal.abs())} ${c.bal >= 0 ? 'बाकी' : 'देने हैं'}',
                  style: TextStyle(color: widget.edit != null ? B.gold2 : _red, fontSize: 12)),
            ]),
          ),
        ]),
        automaticallyImplyLeading: false,
        actions: [closeX(context)],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 10), children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(13)),
              child: Row(children: [
                for (final t in [('u', c.uLabel), ('m', c.mLabel)])
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => kind = t.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: kind == t.$1 ? (t.$1 == 'u' ? _giveBg : _rcvBg) : Colors.transparent,
                          border: kind == t.$1 ? Border.all(color: t.$1 == 'u' ? _giveBr : _rcvBr) : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(t.$2, style: TextStyle(color: kind == t.$1 ? (t.$1 == 'u' ? _red : _green) : B.dim, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Center(child: FittedBox(child: Text(rs(val).replaceFirst('₹', '₹ '), style: TextStyle(color: col, fontSize: 44, fontWeight: FontWeight.w800)))),
            Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 50, vertical: 4), color: col.withValues(alpha: 0.7)),
            SizedBox(height: 18, child: Center(child: Text(_hasOp ? expr.replaceAll('-', '−') : '', style: TextStyle(color: B.dim, fontSize: 12.5)))),
            const SizedBox(height: 8),
            _field(
              Icons.description_outlined,
              TextField(
                controller: noteC,
                style: TextStyle(color: B.txt, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'नोट लिखें — जैसे "लहंगा कोटी 2 मीटर"',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                ),
              ),
              trail: IconButton(onPressed: _mic, icon: Icon(Icons.mic_none_rounded, color: B.gold2)),
            ),
            _field(
              Icons.event_outlined,
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('बिल की तारीख़', style: TextStyle(color: B.dim, fontSize: 11)),
                Text(_dy(bill), style: TextStyle(color: B.txt, fontSize: 14)),
              ]),
              trail: Icon(Icons.chevron_right_rounded, color: B.gold2),
              onTap: _date,
            ),
            _field(
              Icons.photo_camera_outlined,
              Row(children: [
                Text('फ़ोटो जोड़ें', style: TextStyle(color: B.txt, fontSize: 14)),
                const Spacer(),
                for (int i = 0; i < photos.length && i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.only(left: 5),
                    child: GestureDetector(
                      onTap: () => openPhoto(context, photos[i]),
                      onLongPress: () => setState(() => photos.removeAt(i)),
                      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(photos[i]), width: 36, height: 36, fit: BoxFit.cover)),
                    ),
                  ),
                if (photos.length > 4) Padding(padding: const EdgeInsets.only(left: 4), child: Text('+${photos.length - 4}', style: TextStyle(color: B.dim))),
              ]),
              trail: IconButton(onPressed: _addPhotos, icon: Icon(Icons.add_rounded, color: B.gold2)),
              onTap: _addPhotos,
            ),
            if (photos.isNotEmpty) Text('फ़ोटो हटाने के लिए उसे दबाकर रखें', style: TextStyle(color: B.dim, fontSize: 11)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          decoration: BoxDecoration(color: B.ink, border: Border(top: BorderSide(color: B.line))),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: GoldButton(widget.edit != null ? '✓ बदलाव सेव करें' : '✓ सेव करें', onTap: _save)),
              const SizedBox(height: 6),
              Row(children: [key('1'), key('2'), key('3'), key('⌫')]),
              Row(children: [key('4'), key('5'), key('6'), key('×')]),
              Row(children: [key('7'), key('8'), key('9'), key('-')]),
              Row(children: [key('.'), key('0'), key('='), key('+')]),
              const SizedBox(height: 6),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _field(IconData i, Widget child, {Widget? trail, VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          constraints: const BoxConstraints(minHeight: 56),
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
          child: Row(children: [
            Icon(i, color: B.gold2, size: 21),
            const SizedBox(width: 10),
            Expanded(child: child),
            if (trail != null) trail,
          ]),
        ),
      );
}

// ═════════════ एंट्री की पूरी जानकारी — बदलें, हटाएँ, दूसरे खाते में ═════════════
class EntryDetail extends StatefulWidget {
  final KCustomer c;
  final Khata k;
  final KEntry e;
  const EntryDetail({super.key, required this.c, required this.k, required this.e});
  @override
  State<EntryDetail> createState() => _EntryDetailState();
}

class _EntryDetailState extends State<EntryDetail> {
  KCustomer get c => widget.c;
  Khata get k => widget.k;
  KEntry get e => widget.e;

  Future<bool> _pin(String why) => Pin.ask(context, why: why);

  Future<void> _editAll() async {
    if (!await _pin('लेन-देन बदलने के लिए')) return;
    if (!mounted) return;
    final r = await openSheet<KEntry>(context, EntryPage(c: c, edit: e), h: 0.9);
    if (r != null) {
      await k.save();
      setState(() {});
    }
  }

  Future<void> _editNote() async {
    if (!await _pin('नोट बदलने के लिए')) return;
    if (!mounted) return;
    final t = TextEditingController(text: e.note);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('नोट बदलें', style: TextStyle(color: B.gold2)),
        content: TextField(controller: t, autofocus: true, maxLines: 3, style: TextStyle(color: B.txt)),
        actions: [FilledButton(onPressed: () => Navigator.pop(d, true), style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold), child: const Text('सेव'))],
      ),
    );
    if (ok == true && t.text.trim() != e.note) {
      e.snapshot('नोट बदला');
      e.note = t.text.trim();
      await k.save();
      setState(() {});
    }
  }

  Future<void> _editDate() async {
    if (!await _pin('तारीख़ बदलने के लिए')) return;
    if (!mounted) return;
    final d = await showDatePicker(context: context, initialDate: e.billTime, firstDate: DateTime(2015), lastDate: DateTime.now());
    if (d == null || _same(d, e.billTime)) return;
    e.snapshot('तारीख़ बदली');
    e.bd = DateTime(d.year, d.month, d.day, 12).millisecondsSinceEpoch;
    await k.save();
    setState(() {});
  }

  Future<void> _addPhotos() async {
    final p = await pickPhotos(context);
    if (p.isEmpty) return;
    e.snapshot('फ़ोटो जोड़ी');
    setState(() => e.photos.addAll(p));
    await k.save();
  }

  Future<void> _removePhoto(int i) async {
    if (!await _pin('फ़ोटो हटाने के लिए')) return;
    e.snapshot('फ़ोटो हटाई');
    setState(() => e.photos.removeAt(i));
    await k.save();
  }

  Future<void> _delete() async {
    if (!await _pin('एंट्री हटाने के लिए')) return;
    if (!mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('${rs(e.a)} वाली एंट्री हटाएँ?', style: TextStyle(color: B.txt)),
        content: Text('हिसाब से निकल जाएगी, पर रिकॉर्ड में काटा लगकर दिखती रहेगी।', style: TextStyle(color: B.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('नहीं')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text('हटाएँ', style: TextStyle(color: _red))),
        ],
      ),
    );
    if (sure != true) return;
    e.snapshot('हटाई');
    e.del = true;
    e.delAt = DateTime.now().millisecondsSinceEpoch;
    await k.save();
    setState(() {});
  }

  Future<void> _restore() async {
    if (!await _pin('एंट्री वापस लाने के लिए')) return;
    e.snapshot('वापस लाई');
    e.del = false;
    await k.save();
    setState(() {});
  }

  Future<void> _move() async {
    if (!await _pin('दूसरे खाते में ले जाने के लिए')) return;
    if (!mounted) return;
    var cat = c.cat;
    final to = await showModalBottomSheet<KCustomer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: B.panel,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (s) => StatefulBuilder(
        builder: (s, set) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(s).size.height * 0.6,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 6), child: Text('किस खाते में ले जाएँ?', style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 16))),
              SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
                  for (final ct in k.cats)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(ct.$2),
                        selected: cat == ct.$1,
                        showCheckmark: false,
                        selectedColor: B.gold,
                        backgroundColor: B.panel2,
                        labelStyle: TextStyle(color: cat == ct.$1 ? B.onGold : B.txt),
                        onSelected: (_) => set(() => cat = ct.$1),
                      ),
                    ),
                ]),
              ),
              Expanded(
                child: ListView(children: [
                  for (final x in k.list.where((x) => x.cat == cat && x.id != c.id))
                    ListTile(
                      leading: _avatar(x.name, size: 36),
                      title: Text(x.name, style: TextStyle(color: B.txt)),
                      subtitle: Text('${rs(x.bal.abs())} ${x.bal >= 0 ? 'बाकी' : 'देने हैं'}', style: TextStyle(color: B.dim)),
                      onTap: () => Navigator.pop(s, x),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
    if (to == null) return;
    final moved = KEntry(e.t, e.k, e.a, bd: e.bd, note: e.note, auto: e.auto, photos: [...e.photos], hist: [
      ...e.hist,
      {'at': DateTime.now().millisecondsSinceEpoch, 'w': '${c.name} के खाते से आई', 'a': e.a, 'k': e.k, 'n': e.note, 'bd': e.bd, 'ph': e.photos.length},
    ]);
    to.entries.add(moved);
    e.snapshot('${to.name} के खाते में गई');
    e.del = true;
    e.delAt = DateTime.now().millisecondsSinceEpoch;
    await k.save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✓ एंट्री ${to.name} के खाते में चली गई')));
    Navigator.pop(context);
  }

  Future<void> _share() async {
    final w = await Wallet.load();
    final shop = w.cur?.name.isNotEmpty == true ? w.cur!.name : 'हमारी दुकान';
    final txt = '$shop — ${c.name}\n${e.k == 'u' ? c.uLabel : c.mLabel}: ${rs(e.a)}\nतारीख़: ${_dy(e.billTime)}${e.note.isEmpty ? '' : '\n${e.note}'}\nकुल बाकी: ${rs(c.bal.abs())}';
    if (e.photos.isEmpty) {
      await Share.share(txt);
    } else {
      await Share.shareXFiles([for (final p in e.photos) XFile(p)], text: txt);
    }
  }

  @override
  Widget build(BuildContext context) {
    final give = e.k == 'u';
    final col = give ? _red : _green;
    const strike = TextDecoration.lineThrough;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        titleSpacing: 0,
        title: Row(children: [
          _avatar(c.name, size: 36),
          const SizedBox(width: 10),
          Expanded(child: Text('${c.name} · ${give ? c.uLabel : c.mLabel}', overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 16))),
        ]),
        automaticallyImplyLeading: false,
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(rs(e.a), style: TextStyle(color: col, fontSize: 40, fontWeight: FontWeight.w800, decoration: e.del ? strike : null, decorationThickness: 2.5)),
          const SizedBox(width: 10),
          if (!e.del)
            InkWell(
              onTap: _editAll,
              borderRadius: BorderRadius.circular(20),
              child: Container(width: 34, height: 34, decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle), child: Icon(Icons.edit_outlined, size: 17, color: B.gold2)),
            ),
        ]),
        if (e.del)
          Center(
            child: Text('ये एंट्री हटाई गई है · ${_d(DateTime.fromMillisecondsSinceEpoch(e.delAt))} ${hhmm(DateTime.fromMillisecondsSinceEpoch(e.delAt))}',
                style: TextStyle(color: _red, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 8),
        _sec('फ़ोटो', [
          SizedBox(
            height: 70,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              if (!e.del)
                GestureDetector(
                  onTap: _addPhotos,
                  child: Container(
                    width: 66,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: B.goldDeep)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add_a_photo_outlined, color: B.gold2, size: 20),
                      Text('जोड़ें', style: TextStyle(color: B.gold2, fontSize: 11)),
                    ]),
                  ),
                ),
              for (int i = 0; i < e.photos.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4),
                  child: Stack(clipBehavior: Clip.none, children: [
                    GestureDetector(
                      onTap: () => openPhoto(context, e.photos[i]),
                      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(e.photos[i]), width: 62, height: 62, fit: BoxFit.cover)),
                    ),
                    if (!e.del)
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => _removePhoto(i),
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: const BoxDecoration(color: Color(0xFFE5534B), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                          ),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ]),
        _sec('नोट', [Text(e.note.isEmpty ? '—' : e.note, style: TextStyle(color: B.txt, fontSize: 14, decoration: e.del ? strike : null))], action: e.del ? null : _editNote),
        _sec('', [
          _info(Icons.schedule_rounded, 'जोड़ा: ${_dy(e.time)}, ${hhmm(e.time)}'),
          _info(Icons.event_outlined, 'बिल की तारीख़: ${_dy(e.billTime)}', trail: e.del ? null : 'बदलें', onTap: e.del ? null : _editDate),
          if (!e.del) _info(Icons.lock_outline_rounded, 'लेन-देन बदलें', trail: 'कोड से', onTap: _editAll, gold: true),
          if (!e.del) _info(Icons.swap_horiz_rounded, 'दूसरे खाते में ले जाएँ', trail: '›', onTap: _move, gold: true),
          if (!e.del) _info(Icons.delete_outline_rounded, 'एंट्री हटाएँ', onTap: _delete, color: _red) else _info(Icons.restore_rounded, 'एंट्री वापस लाएँ', onTap: _restore, gold: true),
        ]),
        if (e.hist.isNotEmpty) _sec('बदलाव का रिकॉर्ड — पहले क्या था, अब क्या है', _history()),
        const SizedBox(height: 14),
        InkWell(
          onTap: _share,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 50,
            decoration: BoxDecoration(color: _waBg, borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.chat_outlined, color: _waFg),
              const SizedBox(width: 8),
              Text('WhatsApp पर भेजें', style: TextStyle(color: _waFg, fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
          ),
        ),
      ]),
    );
  }

  /// हर बदलाव: पहले क्या था (काटा) → बाद में क्या हुआ
  List<Widget> _history() {
    final out = <Widget>[];
    final strike = TextStyle(color: B.dim, decoration: TextDecoration.lineThrough, decorationThickness: 2, decorationColor: _red, fontSize: 13);
    final now = TextStyle(color: B.txt, fontSize: 13, fontWeight: FontWeight.w600);
    final lbl = TextStyle(color: B.dim, fontSize: 12.5);
    for (int i = e.hist.length - 1; i >= 0; i--) {
      final h = e.hist[i];
      final nx = i + 1 < e.hist.length ? e.hist[i + 1] : {'a': e.a, 'k': e.k, 'n': e.note, 'bd': e.bd, 'ph': e.photos.length};
      final at = DateTime.fromMillisecondsSinceEpoch((h['at'] as num).toInt());
      final what = '${h['w']}';
      final gone = what == 'हटाई' || what.endsWith('खाते में गई');
      final lines = <Widget>[];
      final oa = (h['a'] as num).toDouble(), na = (nx['a'] as num).toDouble();
      if (gone) {
        lines.add(Text('${h['k'] == 'u' ? c.uLabel : c.mLabel} ${rs(oa)}${'${h['n']}'.isEmpty ? '' : ' · ${h['n']}'}', style: strike));
      } else {
        if (oa != na) lines.add(Wrap(children: [Text('रकम: ', style: lbl), Text(rs(oa), style: strike), Text('  →  ${rs(na)}', style: now)]));
        if (h['k'] != nx['k']) {
          lines.add(Wrap(children: [Text(h['k'] == 'u' ? c.uLabel : c.mLabel, style: strike), Text('  →  ${nx['k'] == 'u' ? c.uLabel : c.mLabel}', style: now)]));
        }
        if ('${h['n']}' != '${nx['n']}') {
          lines.add(Wrap(children: [
            Text('नोट: ', style: lbl),
            Text('${h['n']}'.isEmpty ? '(खाली)' : '${h['n']}', style: strike),
            Text('  →  ${'${nx['n']}'.isEmpty ? '(खाली)' : nx['n']}', style: now),
          ]));
        }
        if ((h['bd'] as num).toInt() != (nx['bd'] as num).toInt()) {
          lines.add(Wrap(children: [
            Text('तारीख़: ', style: lbl),
            Text(_dy(DateTime.fromMillisecondsSinceEpoch((h['bd'] as num).toInt())), style: strike),
            Text('  →  ${_dy(DateTime.fromMillisecondsSinceEpoch((nx['bd'] as num).toInt()))}', style: now),
          ]));
        }
        final op = (h['ph'] as num?)?.toInt() ?? 0, np = (nx['ph'] as num?)?.toInt() ?? 0;
        if (op != np) lines.add(Text(op > np ? '${op - np} फ़ोटो हटाई' : '${np - op} फ़ोटो जोड़ी', style: op > np ? strike : now));
      }
      out.add(Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: B.line.withValues(alpha: 0.6)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(gone ? Icons.delete_outline_rounded : Icons.edit_outlined, size: 14, color: gone ? _red : B.gold2),
            const SizedBox(width: 5),
            Expanded(child: Text(what, style: TextStyle(color: gone ? _red : B.gold2, fontWeight: FontWeight.w700, fontSize: 12.5))),
            Text('${_d(at)}, ${hhmm(at)}', style: TextStyle(color: B.dim, fontSize: 11)),
          ]),
          const SizedBox(height: 3),
          ...lines,
        ]),
      ));
    }
    return out;
  }

  Widget _sec(String t, List<Widget> children, {VoidCallback? action}) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (t.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: Text(t, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700, fontSize: 13))),
                if (action != null) InkWell(onTap: action, child: Icon(Icons.edit_outlined, size: 16, color: B.gold2)),
              ]),
            ),
          ...children,
        ]),
      );

  Widget _info(IconData i, String t, {String? trail, VoidCallback? onTap, bool gold = false, Color? color}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Icon(i, size: 19, color: color ?? (gold ? B.gold2 : B.dim)),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(color: color ?? B.txt, fontSize: 13.5))),
            if (trail != null) Text(trail, style: TextStyle(color: B.gold2, fontSize: 12.5)),
          ]),
        ),
      );
}
