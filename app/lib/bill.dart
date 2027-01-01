import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'holder.dart' show pickPhoto;
import 'khata_data.dart';
import 'native.dart';
import 'sheet.dart';
import 'theme.dart';
import 'wallet.dart';

// ═════════════ डेटा ═════════════
class BItem {
  final String id;
  String name, photo;
  double rate, stock;
  BItem(this.id, this.name, this.rate, {this.stock = -1, this.photo = ''});
  Map<String, dynamic> toJson() => {'id': id, 'n': name, 'r': rate, 's': stock, 'p': photo};
  static BItem from(Map m) => BItem('${m['id']}', '${m['n']}', (m['r'] as num).toDouble(), stock: (m['s'] as num?)?.toDouble() ?? -1, photo: '${m['p'] ?? ''}');
}

class BLine {
  String name;
  double qty, rate;
  String itemId;
  BLine(this.name, this.qty, this.rate, {this.itemId = ''});
  double get amt => qty * rate;
  Map<String, dynamic> toJson() => {'n': name, 'q': qty, 'r': rate, 'i': itemId};
  static BLine from(Map m) => BLine('${m['n']}', (m['q'] as num).toDouble(), (m['r'] as num).toDouble(), itemId: '${m['i'] ?? ''}');
}

class Bill {
  int no, t;
  String custId, custName, custPhone, pay; // pay: cash | upi | udhar | split
  List<BLine> lines;
  double disc, gst, paidNow; // gst = % (0 = बंद) · split में अभी मिला
  Bill(this.no, {int? t, this.custId = '', this.custName = '', this.custPhone = '', this.pay = 'cash', List<BLine>? lines, this.disc = 0, this.gst = 0, this.paidNow = 0})
      : t = t ?? DateTime.now().millisecondsSinceEpoch,
        lines = lines ?? [];
  double get sub => lines.fold(0, (a, l) => a + l.amt);
  double get gstAmt => ((sub - disc) * gst / 100).roundToDouble();
  double get total => (sub - disc + gstAmt).roundToDouble();
  double get udhar => pay == 'udhar' ? total : (pay == 'split' ? (total - paidNow).clamp(0, total) : 0);
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(t);
  Map<String, dynamic> toJson() => {'no': no, 't': t, 'ci': custId, 'cn': custName, 'cp': custPhone, 'pay': pay, 'l': lines.map((e) => e.toJson()).toList(), 'd': disc, 'g': gst, 'pn': paidNow};
  static Bill from(Map m) => Bill((m['no'] as num).toInt(),
      t: (m['t'] as num).toInt(),
      custId: '${m['ci'] ?? ''}',
      custName: '${m['cn'] ?? ''}',
      custPhone: '${m['cp'] ?? ''}',
      pay: '${m['pay'] ?? 'cash'}',
      lines: [for (final l in (m['l'] as List? ?? [])) BLine.from(l as Map)],
      disc: (m['d'] as num?)?.toDouble() ?? 0,
      gst: (m['g'] as num?)?.toDouble() ?? 0,
      paidNow: (m['pn'] as num?)?.toDouble() ?? 0);
}

class BillBook {
  List<Bill> bills = [];
  List<BItem> items = [];
  Map<String, String> shop = {};
  int nextNo = 1;

  static Future<File> _f() async => File('${(await getApplicationDocumentsDirectory()).path}/bills.json');

  static Future<BillBook> load() async {
    final b = BillBook();
    try {
      final f = await _f();
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString()) as Map;
        b.bills = [for (final x in (m['b'] as List? ?? [])) Bill.from(x as Map)];
        b.items = [for (final x in (m['i'] as List? ?? [])) BItem.from(x as Map)];
        b.shop = {for (final e in ((m['s'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'};
        b.nextNo = (m['n'] as num?)?.toInt() ?? (b.bills.isEmpty ? 1 : b.bills.map((x) => x.no).reduce((a, c) => a > c ? a : c) + 1);
      }
    } catch (_) {}
    if ((b.shop['name'] ?? '').isEmpty) {
      final w = await Wallet.load();
      b.shop['name'] = w.cur?.name ?? '';
    }
    return b;
  }

  Future<void> save() async {
    final f = await _f();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'b': bills.map((e) => e.toJson()).toList(), 'i': items.map((e) => e.toJson()).toList(), 's': shop, 'n': nextNo}));
    await tmp.rename(f.path);
  }
}

String _rs(double v) => rs(v);
const _mn = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
String _day(DateTime t) => '${t.day} ${_mn[t.month - 1]} ${t.year}';
String _fq(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
const _payName = {'cash': 'नकद', 'upi': 'UPI', 'udhar': 'उधार', 'split': 'आधा-आधा'};
Color _payColor(String p) => switch (p) { 'udhar' => const Color(0xFFD9433A), 'upi' => const Color(0xFF2F9E5F), 'split' => const Color(0xFFE09A1B), _ => B.dim };

/// "सूट 2 पीस 1200" → (सूट, 2, 1200)
BLine? parseVoiceLine(String s) {
  final t = s.replaceAll(',', '').trim();
  final nums = RegExp(r'\d+(\.\d+)?').allMatches(t).map((m) => double.parse(m[0]!)).toList();
  if (nums.isEmpty) return null;
  var name = t.replaceAll(RegExp(r'\d+(\.\d+)?'), ' ').replaceAll(RegExp(r'(पीस|पिस|नग|मीटर|किलो|kg|रुपये|रुपए|रुपया|का|की|के|रेट|pcs|piece|meter|₹)', caseSensitive: false), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty) name = 'माल';
  if (nums.length == 1) return BLine(name, 1, nums[0]);
  return BLine(name, nums[0], nums.last);
}

// ═════════════ बिल बनाओ — घर ═════════════
class BillHome extends StatefulWidget {
  const BillHome({super.key});
  @override
  State<BillHome> createState() => _BillHomeState();
}

class _BillHomeState extends State<BillHome> {
  BillBook b = BillBook();
  bool ready = false;
  String tab = 'today';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final n = await BillBook.load();
    if (!mounted) return;
    setState(() {
      b = n;
      ready = true;
    });
  }

  bool _in(Bill x, String tb) {
    final n = DateTime.now();
    final d0 = DateTime(n.year, n.month, n.day);
    final t = x.time;
    return switch (tb) {
      'today' => !t.isBefore(d0),
      'yday' => !t.isBefore(d0.subtract(const Duration(days: 1))) && t.isBefore(d0),
      'week' => !t.isBefore(d0.subtract(const Duration(days: 6))),
      'udhar' => x.udhar > 0,
      'gst' => x.gst > 0,
      _ => true,
    };
  }

  Future<void> _new({bool voice = false}) async {
    if ((b.shop['name'] ?? '').isEmpty) {
      await _settings();
      if ((b.shop['name'] ?? '').isEmpty) return;
    }
    final r = await openSheet<Bill>(context, NewBill(b: b, voice: voice), h: 0.96);
    await _load();
    if (r != null && mounted) await openSheet(context, BillView(b: b, bill: r), h: 0.96);
  }

  Future<void> _settings() async {
    await openSheet(context, _ShopSheet(b: b), h: 0.8);
    await b.save();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final today = b.bills.where((x) => _in(x, 'today')).toList();
    final sale = today.fold<double>(0, (a, x) => a + x.total);
    final udh = today.fold<double>(0, (a, x) => a + x.udhar);
    final list = b.bills.where((x) => _in(x, tab)).toList()..sort((a, c) => c.t.compareTo(a.t));
    Widget stat(String t, double v, String sub, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 14, offset: const Offset(0, 6))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: TextStyle(color: B.dim, fontSize: 12)),
              FittedBox(child: Text(_rs(v), style: TextStyle(color: c, fontSize: 22, fontWeight: FontWeight.w800))),
              Text(sub, style: TextStyle(color: B.dim, fontSize: 11.5)),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: B.ink,
        title: Text('बिल बनाओ', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(tooltip: 'माल की लिस्ट', onPressed: () async {
            await openSheet(context, ItemPicker(b: b, manage: true), h: 0.9);
            setState(() {});
          }, icon: Icon(Icons.inventory_2_outlined, color: B.gold2)),
          IconButton(tooltip: 'दुकान की जानकारी', onPressed: _settings, icon: Icon(Icons.settings_outlined, color: B.gold2)),
        ],
      ),
      body: !ready
          ? const SizedBox()
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Row(children: [
                  stat('आज की बिक्री', sale, '${today.length} बिल', const Color(0xFF2F9E5F)),
                  const SizedBox(width: 10),
                  stat('आज उधार गया', udh, udh > 0 ? 'खाते में जुड़ा ✓' : '—', const Color(0xFFD9433A)),
                ]),
              ),
              SizedBox(
                height: 36,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 14), children: [
                  for (final o in const [('today', 'आज'), ('yday', 'कल'), ('week', 'इस हफ़्ते'), ('udhar', 'उधार वाले'), ('gst', 'GST'), ('all', 'सब')])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(o.$2),
                        selected: tab == o.$1,
                        showCheckmark: false,
                        selectedColor: B.gold.withValues(alpha: 0.2),
                        backgroundColor: B.panel,
                        side: BorderSide(color: tab == o.$1 ? B.gold : B.line),
                        labelStyle: TextStyle(color: tab == o.$1 ? B.gold2 : B.txt, fontWeight: FontWeight.w700, fontSize: 12.5),
                        onSelected: (_) => setState(() => tab = o.$1),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text(b.bills.isEmpty ? 'पहला बिल बनाइए 👇\n"बोलकर बिल" दबाकर कहें "सूट 2 पीस 1200"' : 'यहाँ कोई बिल नहीं', textAlign: TextAlign.center, style: TextStyle(color: B.dim, height: 1.6)))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 100),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final x = list[i];
                          return GestureDetector(
                            onTap: () async {
                              await openSheet(context, BillView(b: b, bill: x), h: 0.96);
                              _load();
                            },
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
                              child: Row(children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle),
                                  child: Text('#${x.no}', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 11.5)),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(x.custName.isEmpty ? 'बिना नाम' : x.custName, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700)),
                                    Text('${x.lines.take(2).map((l) => '${l.name} × ${_fq(l.qty)}').join(', ')}${x.lines.length > 2 ? ' +${x.lines.length - 2}' : ''} · ${hhmm(x.time)}',
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.dim, fontSize: 11.5)),
                                  ]),
                                ),
                                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                  Text(_rs(x.total), style: TextStyle(color: B.txt, fontWeight: FontWeight.w800, fontSize: 15)),
                                  Text(_payName[x.pay] ?? '', style: TextStyle(color: _payColor(x.pay), fontWeight: FontWeight.w700, fontSize: 11)),
                                ]),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 54,
              child: Row(children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _new(voice: true),
                    child: Container(
                      color: const Color(0xFF2A2214),
                      alignment: Alignment.center,
                      child: const Text('🎤 बोलकर बिल', style: TextStyle(color: Color(0xFFF0D999), fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => _new(),
                    child: Container(
                      decoration: BoxDecoration(gradient: B.goldGrad),
                      alignment: Alignment.center,
                      child: Text('＋ नया बिल', style: TextStyle(color: B.onGold, fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════ नया बिल ═════════════
class NewBill extends StatefulWidget {
  final BillBook b;
  final bool voice;
  const NewBill({super.key, required this.b, this.voice = false});
  @override
  State<NewBill> createState() => _NewBillState();
}

class _NewBillState extends State<NewBill> {
  late final Bill x = Bill(widget.b.nextNo);
  KCustomer? cust;
  Khata? k;
  bool listening = false;
  final paidC = TextEditingController();
  final discC = TextEditingController();

  @override
  void initState() {
    super.initState();
    Khata.load().then((v) => setState(() => k = v));
    if (widget.voice) WidgetsBinding.instance.addPostFrameCallback((_) => _voice());
  }

  Future<void> _voice() async {
    setState(() => listening = true);
    final t = await Native.listen();
    if (!mounted) return;
    setState(() => listening = false);
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('आवाज़ नहीं आई — फिर से 🎤 दबाएँ (माइक की अनुमति: प्रोफ़ाइल › बोलो को चालू रखें)')));
      return;
    }
    // "और" से कई माल एक साथ
    var added = 0;
    for (final part in t.split(RegExp(r'\s+(और|फिर|,)\s+'))) {
      final l = parseVoiceLine(part);
      if (l == null) continue;
      final it = widget.b.items.where((i) => i.name.contains(l.name) || l.name.contains(i.name)).firstOrNull;
      if (it != null) {
        l.name = it.name;
        l.itemId = it.id;
        if (RegExp(r'\d+').allMatches(part).length == 1) {
          l.qty = l.rate;
          l.rate = it.rate;
        }
      }
      x.lines.add(l);
      added++;
    }
    setState(() {});
    if (added == 0) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('समझ नहीं आया: "$t"')));
  }

  Future<void> _pickCust() async {
    final kk = k ?? await Khata.load();
    if (!mounted) return;
    final r = await showModalBottomSheet<KCustomer?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: B.panel,
      builder: (s) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.all(14), children: [
          Text('ग्राहक चुनें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 6),
          ListTile(leading: Icon(Icons.person_off_outlined, color: B.dim), title: Text('बिना नाम (नकद ग्राहक)', style: TextStyle(color: B.txt)), onTap: () => Navigator.pop(s, null)),
          for (final c in kk.list.where((c) => !c.supplier))
            ListTile(
              leading: CircleAvatar(backgroundColor: B.panel2, child: Text(c.name.characters.first, style: TextStyle(color: B.gold2))),
              title: Text(c.name, style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
              subtitle: Text('${c.phone} · ${c.bal > 0 ? 'पहले से ${rs(c.bal)} बाकी' : 'कुछ बाकी नहीं'}', style: TextStyle(color: B.dim, fontSize: 12)),
              onTap: () => Navigator.pop(s, c),
            ),
        ]),
      ),
    );
    setState(() {
      cust = r;
      x.custId = r?.id ?? '';
      x.custName = r?.name ?? '';
      x.custPhone = r?.phone ?? '';
      if (r == null && (x.pay == 'udhar' || x.pay == 'split')) x.pay = 'cash';
    });
  }

  Future<void> _editLine(int i) async {
    final l = x.lines[i];
    final n = TextEditingController(text: l.name), q = TextEditingController(text: _fq(l.qty)), r = TextEditingController(text: _fq(l.rate));
    final res = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('माल बदलें', style: TextStyle(color: B.gold2)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: n, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'माल')),
          Row(children: [
            Expanded(child: TextField(controller: q, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'गिनती'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: r, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'रेट ₹'))),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'del'), child: const Text('हटाएँ', style: TextStyle(color: Colors.redAccent))),
          TextButton(onPressed: () => Navigator.pop(d, 'ok'), child: const Text('ठीक है')),
        ],
      ),
    );
    setState(() {
      if (res == 'del') {
        x.lines.removeAt(i);
      } else if (res == 'ok') {
        l.name = n.text.trim().isEmpty ? l.name : n.text.trim();
        l.qty = double.tryParse(q.text) ?? l.qty;
        l.rate = double.tryParse(r.text) ?? l.rate;
      }
    });
  }

  Future<void> _addItems() async {
    final r = await openSheet<List<BLine>>(context, ItemPicker(b: widget.b), h: 0.9);
    if (r != null) setState(() => x.lines.addAll(r));
  }

  Future<void> _save() async {
    if (x.lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('पहले माल जोड़ें')));
      return;
    }
    x.disc = double.tryParse(discC.text) ?? 0;
    x.paidNow = double.tryParse(paidC.text) ?? 0;
    x.t = DateTime.now().millisecondsSinceEpoch;
    final b = widget.b;
    b.bills.add(x);
    b.nextNo = x.no + 1;
    // स्टॉक घटाएँ
    for (final l in x.lines) {
      final it = b.items.where((i) => i.id == l.itemId).firstOrNull;
      if (it != null && it.stock >= 0) it.stock = (it.stock - l.qty).clamp(0, double.infinity);
    }
    await b.save();
    // उधार → खाते में अपने आप
    if (x.udhar > 0 && cust != null) {
      final kk = await Khata.load();
      final c = kk.list.where((c) => c.id == cust!.id).firstOrNull;
      if (c != null) {
        final now = DateTime.now().millisecondsSinceEpoch;
        c.entries.add(KEntry(now, 'u', x.udhar, note: 'बिल #${x.no} · ${x.lines.map((l) => l.name).take(3).join(', ')}'));
        await kk.save();
      }
    }
    if (mounted) Navigator.pop(context, x);
  }

  @override
  Widget build(BuildContext context) {
    x.disc = double.tryParse(discC.text) ?? 0;
    x.paidNow = double.tryParse(paidC.text) ?? 0;
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Row(children: [
          Text('नया बिल', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800)),
          Text('  #${x.no}', style: TextStyle(color: B.dim, fontSize: 14)),
        ]),
        actions: [closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 16), children: [
        InkWell(
          onTap: _pickCust,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep, width: 1.3)),
            child: Row(children: [
              CircleAvatar(backgroundColor: B.panel2, child: Icon(cust == null ? Icons.person_outline_rounded : Icons.person_rounded, color: B.gold2)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cust?.name ?? 'ग्राहक चुनें (ज़रूरी नहीं)', style: TextStyle(color: B.txt, fontWeight: FontWeight.w700)),
                  Text(cust == null ? 'उधार के लिए ग्राहक चुनना ज़रूरी' : '${cust!.phone}${cust!.bal > 0 ? ' · पहले से ${rs(cust!.bal)} बाकी' : ''}', style: TextStyle(color: B.dim, fontSize: 12)),
                ]),
              ),
              Text(cust == null ? 'चुनें' : 'बदलें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Container(
              color: B.panel2,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Expanded(child: Text('माल', style: TextStyle(color: B.dim, fontSize: 11, fontWeight: FontWeight.w800))),
                SizedBox(width: 44, child: Text('गिनती', textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 11, fontWeight: FontWeight.w800))),
                SizedBox(width: 62, child: Text('रेट', textAlign: TextAlign.right, style: TextStyle(color: B.dim, fontSize: 11, fontWeight: FontWeight.w800))),
                SizedBox(width: 72, child: Text('रकम', textAlign: TextAlign.right, style: TextStyle(color: B.dim, fontSize: 11, fontWeight: FontWeight.w800))),
              ]),
            ),
            for (var i = 0; i < x.lines.length; i++)
              InkWell(
                onTap: () => _editLine(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: B.line))),
                  child: Row(children: [
                    Expanded(child: Text(x.lines[i].name, style: TextStyle(color: B.txt, fontWeight: FontWeight.w600))),
                    SizedBox(width: 44, child: Text(_fq(x.lines[i].qty), textAlign: TextAlign.center, style: TextStyle(color: B.txt))),
                    SizedBox(width: 62, child: Text(_rs(x.lines[i].rate), textAlign: TextAlign.right, style: TextStyle(color: B.dim, fontSize: 12.5))),
                    SizedBox(width: 72, child: Text(_rs(x.lines[i].amt), textAlign: TextAlign.right, style: TextStyle(color: B.txt, fontWeight: FontWeight.w800))),
                  ]),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: B.line))),
              child: Row(children: [
                Expanded(child: OutlinedButton(onPressed: _addItems, style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.line)), child: const Text('＋ माल जोड़ें'))),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: listening ? () => Native.stopListen() : _voice,
                    style: OutlinedButton.styleFrom(foregroundColor: listening ? const Color(0xFFD9433A) : B.gold2, side: BorderSide(color: listening ? const Color(0xFFD9433A) : B.line)),
                    child: Text(listening ? '● सुन रहे हैं…' : '🎤 बोलें'),
                  ),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text('छूट ₹', style: TextStyle(color: B.dim))),
              SizedBox(
                width: 100,
                child: TextField(controller: discC, onChanged: (_) => setState(() {}), keyboardType: TextInputType.number, textAlign: TextAlign.right, style: TextStyle(color: B.txt), decoration: const InputDecoration(isDense: true, hintText: '0')),
              ),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Text('GST', style: TextStyle(color: B.dim)),
              const SizedBox(width: 8),
              for (final g in const [0.0, 5.0, 12.0, 18.0])
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: ChoiceChip(
                    label: Text(g == 0 ? 'नहीं' : '${g.toInt()}%'),
                    selected: x.gst == g,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: B.gold,
                    backgroundColor: B.panel2,
                    labelStyle: TextStyle(color: x.gst == g ? B.onGold : B.txt, fontWeight: FontWeight.w700, fontSize: 11.5),
                    onSelected: (_) => setState(() => x.gst = g),
                  ),
                ),
              const Spacer(),
              if (x.gst > 0) Text('+ ${_rs(x.gstAmt)}', style: TextStyle(color: B.txt)),
            ]),
            Divider(color: B.line),
            Row(children: [
              Text('कुल', style: TextStyle(color: B.txt, fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              Text(_rs(x.total), style: TextStyle(color: B.txt, fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        Text('पैसे कैसे मिले?', style: TextStyle(color: B.dim, fontWeight: FontWeight.w800, fontSize: 12.5)),
        const SizedBox(height: 6),
        Row(children: [
          for (final p in const [('cash', '💵 नकद'), ('upi', '📱 UPI'), ('udhar', '📒 उधार'), ('split', 'आधा-आधा')])
            Expanded(
              child: GestureDetector(
                onTap: () {
                  if ((p.$1 == 'udhar' || p.$1 == 'split') && cust == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('उधार के लिए पहले ग्राहक चुनें')));
                    _pickCust();
                    return;
                  }
                  setState(() => x.pay = p.$1);
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: x.pay == p.$1 ? B.gold.withValues(alpha: 0.18) : B.panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: x.pay == p.$1 ? B.goldDeep : B.line, width: x.pay == p.$1 ? 1.5 : 1),
                  ),
                  child: Text(p.$2, style: TextStyle(color: p.$1 == 'udhar' ? const Color(0xFFD9433A) : B.txt, fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
            ),
        ]),
        if (x.pay == 'split') ...[
          const SizedBox(height: 10),
          TextField(
            controller: paidC,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.number,
            style: TextStyle(color: B.txt),
            decoration: InputDecoration(labelText: 'अभी कितने मिले ₹', helperText: 'बाकी ${_rs(x.udhar)} खाते में उधार जुड़ेगा', isDense: true),
          ),
        ],
        if (x.pay == 'udhar') Padding(padding: const EdgeInsets.only(top: 8), child: Text('✓ ${_rs(x.total)} ${cust?.name ?? ''} के खाते में उधार जुड़ जाएगा', style: TextStyle(color: B.dim, fontSize: 12))),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: Text('✓ बिल बनाएँ · ${_rs(x.total)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════ माल चुनें / माल की लिस्ट ═════════════
class ItemPicker extends StatefulWidget {
  final BillBook b;
  final bool manage;
  const ItemPicker({super.key, required this.b, this.manage = false});
  @override
  State<ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<ItemPicker> {
  final qty = <String, double>{};
  String q = '';

  Future<void> _edit([BItem? it]) async {
    final n = TextEditingController(text: it?.name ?? ''), r = TextEditingController(text: it == null ? '' : _fq(it.rate)), s = TextEditingController(text: it == null || it.stock < 0 ? '' : _fq(it.stock));
    var photo = it?.photo ?? '';
    final res = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          backgroundColor: B.panel,
          title: Text(it == null ? 'नया माल' : 'माल बदलें', style: TextStyle(color: B.gold2)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                onTap: () async {
                  final p = await pickPhoto(d);
                  if (p != null) set(() => photo = p);
                },
                child: Container(
                  width: 90,
                  height: 90,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
                  child: photo.isNotEmpty && File(photo).existsSync() ? Image.file(File(photo), fit: BoxFit.cover) : Icon(Icons.add_a_photo_outlined, color: B.gold2),
                ),
              ),
              TextField(controller: n, autofocus: it == null, style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'माल का नाम')),
              TextField(controller: r, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'रेट ₹')),
              TextField(controller: s, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: TextStyle(color: B.txt), decoration: const InputDecoration(labelText: 'कितने हैं (ख़ाली = गिनती नहीं)')),
            ]),
          ),
          actions: [
            if (it != null) TextButton(onPressed: () => Navigator.pop(d, 'del'), child: const Text('हटाएँ', style: TextStyle(color: Colors.redAccent))),
            TextButton(onPressed: () => Navigator.pop(d, 'ok'), child: const Text('सेव')),
          ],
        ),
      ),
    );
    final b = widget.b;
    if (res == 'del' && it != null) {
      b.items.remove(it);
    } else if (res == 'ok' && n.text.trim().isNotEmpty) {
      final rate = double.tryParse(r.text) ?? 0;
      final st = s.text.trim().isEmpty ? -1.0 : (double.tryParse(s.text) ?? -1);
      if (it == null) {
        b.items.add(BItem(DateTime.now().microsecondsSinceEpoch.toString(), n.text.trim(), rate, stock: st, photo: photo));
      } else {
        it
          ..name = n.text.trim()
          ..rate = rate
          ..stock = st
          ..photo = photo;
      }
    } else {
      return;
    }
    await b.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.b.items.where((i) => q.isEmpty || i.name.contains(q)).toList();
    final picked = qty.entries.where((e) => e.value > 0).toList();
    final sum = picked.fold<double>(0, (a, e) => a + e.value * (widget.b.items.firstWhere((i) => i.id == e.key).rate));
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(
        backgroundColor: B.ink,
        automaticallyImplyLeading: false,
        title: Text(widget.manage ? 'माल की लिस्ट' : 'माल चुनें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
        actions: [closeX(context)],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: TextField(onChanged: (v) => setState(() => q = v.trim()), style: TextStyle(color: B.txt), decoration: InputDecoration(hintText: 'माल का नाम', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: B.dim))),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.92),
            itemCount: items.length + 1,
            itemBuilder: (_, i) {
              if (i == items.length) {
                return GestureDetector(
                  onTap: () => _edit(),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: B.goldDeep)),
                    child: Text('＋ नया माल\n(नाम, रेट, फ़ोटो)', textAlign: TextAlign.center, style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
                  ),
                );
              }
              final it = items[i];
              final n = qty[it.id] ?? 0;
              final low = it.stock >= 0 && it.stock <= 3;
              return GestureDetector(
                onTap: widget.manage ? () => _edit(it) : () => setState(() => qty[it.id] = n + 1),
                onLongPress: () => _edit(it),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: n > 0 ? B.gold : B.line, width: n > 0 ? 1.6 : 1)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: it.photo.isNotEmpty && File(it.photo).existsSync()
                          ? Image.file(File(it.photo), fit: BoxFit.cover, width: double.infinity, cacheWidth: 300)
                          : Container(color: B.panel2, alignment: Alignment.center, child: Icon(Icons.inventory_2_outlined, color: B.dim)),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700)),
                        Text('${_rs(it.rate)}${it.stock >= 0 ? ' · बचे ${_fq(it.stock)}${low ? ' ⚠' : ''}' : ''}', style: TextStyle(color: low ? const Color(0xFFE09A1B) : B.dim, fontSize: 11.5)),
                        if (!widget.manage && n > 0)
                          Row(children: [
                            GestureDetector(onTap: () => setState(() => qty[it.id] = n - 1), child: Icon(Icons.remove_circle_outline_rounded, color: B.gold2, size: 22)),
                            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(_fq(n), style: TextStyle(color: B.txt, fontWeight: FontWeight.w800))),
                            GestureDetector(onTap: () => setState(() => qty[it.id] = n + 1), child: Icon(Icons.add_circle_rounded, color: B.gold2, size: 22)),
                          ]),
                      ]),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
      bottomNavigationBar: widget.manage
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: picked.isEmpty
                        ? null
                        : () => Navigator.pop(context, [
                              for (final e in picked)
                                () {
                                  final it = widget.b.items.firstWhere((i) => i.id == e.key);
                                  return BLine(it.name, e.value, it.rate, itemId: it.id);
                                }()
                            ]),
                    style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    child: Text(picked.isEmpty ? 'माल पर टैप करें' : '✓ ${picked.length} माल जोड़ें · ${_rs(sum)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                ),
              ),
            ),
    );
  }
}

// ═════════════ दुकान की जानकारी ═════════════
class _ShopSheet extends StatefulWidget {
  final BillBook b;
  const _ShopSheet({required this.b});
  @override
  State<_ShopSheet> createState() => _ShopSheetState();
}

class _ShopSheetState extends State<_ShopSheet> {
  late final m = widget.b.shop;
  late final c = {for (final k in ['name', 'addr', 'phone', 'gstin', 'foot']) k: TextEditingController(text: m[k] ?? '')};
  @override
  Widget build(BuildContext context) {
    Widget f(String k, String l, {TextInputType? kb}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(controller: c[k], keyboardType: kb, style: TextStyle(color: B.txt), decoration: InputDecoration(labelText: l, isDense: true)),
        );
    return Scaffold(
      backgroundColor: B.ink,
      appBar: AppBar(backgroundColor: B.ink, automaticallyImplyLeading: false, title: Text('बिल पर दुकान की जानकारी', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)), actions: [closeX(context)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
        f('name', 'दुकान का नाम'),
        f('addr', 'पता'),
        f('phone', 'मोबाइल', kb: TextInputType.phone),
        f('gstin', 'GSTIN (ज़रूरी नहीं)'),
        f('foot', 'नीचे की लाइन (जैसे "बिका माल वापस नहीं होगा")'),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: SizedBox(
            height: 50,
            child: FilledButton(
              onPressed: () {
                c.forEach((k, v) => m[k] = v.text.trim());
                Navigator.pop(context);
              },
              style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
              child: const Text('✓ सेव करें', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════ बिल का रूप + भेजें ═════════════
class BillView extends StatefulWidget {
  final BillBook b;
  final Bill bill;
  final bool pick; // याद में जोड़ने के लिए
  const BillView({super.key, required this.b, required this.bill, this.pick = false});
  @override
  State<BillView> createState() => _BillViewState();
}

class _BillViewState extends State<BillView> {
  final key = GlobalKey();
  Wallet? w;

  @override
  void initState() {
    super.initState();
    Wallet.load().then((v) => setState(() => w = v));
  }

  Future<File?> _pdf() async {
    await Future.delayed(const Duration(milliseconds: 80));
    final ro = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (ro == null) return null;
    final img = await ro.toImage(pixelRatio: 3.5);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final png = bd!.buffer.asUint8List();
    final doc = pw.Document();
    final im = pw.MemoryImage(png);
    doc.addPage(pw.Page(pageFormat: pdf.PdfPageFormat.a5, margin: const pw.EdgeInsets.all(14), build: (_) => pw.Center(child: pw.Image(im, fit: pw.BoxFit.contain))));
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/बिल_${widget.bill.no}.pdf');
    await f.writeAsBytes(await doc.save());
    return f;
  }

  Future<void> _send() async {
    final f = await _pdf();
    if (f == null) return;
    final x = widget.bill;
    await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')], text: '${widget.b.shop['name'] ?? ''} — बिल #${x.no} · कुल ${_rs(x.total)}${x.custName.isNotEmpty ? '\n${x.custName} जी, धन्यवाद 🙏' : ''}');
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('बिल #${widget.bill.no} हटाएँ?', style: TextStyle(color: B.txt)),
        content: Text(widget.bill.udhar > 0 ? 'खाते में जुड़ा उधार अपने आप नहीं हटेगा — उसे खाते में जाकर हटाएँ।' : '', style: TextStyle(color: B.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('नहीं')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('हाँ, हटाएँ', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok != true) return;
    widget.b.bills.remove(widget.bill);
    await widget.b.save();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.bill;
    final s = widget.b.shop;
    final u = w?.cur;
    const ink = Color(0xFF1D1609), sub = Color(0xFF6E5F43);
    TextStyle t(double sz, {FontWeight fw = FontWeight.w500, Color c = ink}) => TextStyle(color: c, fontSize: sz, fontWeight: fw, height: 1.3);
    Widget row(String a, String b2, String c2, String d2, {bool head = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(a, style: t(head ? 10.5 : 11.5, fw: head ? FontWeight.w800 : FontWeight.w500))),
            SizedBox(width: 34, child: Text(b2, textAlign: TextAlign.center, style: t(head ? 10.5 : 11.5, fw: head ? FontWeight.w800 : FontWeight.w500))),
            SizedBox(width: 54, child: Text(c2, textAlign: TextAlign.right, style: t(head ? 10.5 : 11.5, fw: head ? FontWeight.w800 : FontWeight.w500))),
            SizedBox(width: 62, child: Text(d2, textAlign: TextAlign.right, style: t(head ? 10.5 : 11.5, fw: FontWeight.w800))),
          ]),
        );
    String n0(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
    final paper = Container(
      width: 340,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text((s['name'] ?? '').toUpperCase(), textAlign: TextAlign.center, style: t(18, fw: FontWeight.w800)),
        if ((s['addr'] ?? '').isNotEmpty || (s['phone'] ?? '').isNotEmpty)
          Text([s['addr'] ?? '', s['phone'] ?? ''].where((e) => e.isNotEmpty).join(' · '), textAlign: TextAlign.center, style: t(10, c: sub)),
        if ((s['gstin'] ?? '').isNotEmpty) Text('GSTIN ${s['gstin']}', textAlign: TextAlign.center, style: t(10, c: sub)),
        const SizedBox(height: 6),
        Container(height: 2, color: ink),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text('बिल: #${x.no}${x.custName.isNotEmpty ? '\nग्राहक: ${x.custName}' : ''}', style: t(11))),
          Text('${_day(x.time)}\n${hhmm(x.time)}', textAlign: TextAlign.right, style: t(11)),
        ]),
        const SizedBox(height: 6),
        Container(height: 1, color: const Color(0xFFCCCCCC)),
        row('माल', 'गि.', 'रेट', 'रकम', head: true),
        Container(height: 1, color: const Color(0xFFCCCCCC)),
        for (final l in x.lines) row(l.name, _fq(l.qty), n0(l.rate), n0(l.amt)),
        Container(height: 1, color: const Color(0xFFCCCCCC), margin: const EdgeInsets.only(top: 4)),
        if (x.disc > 0) Padding(padding: const EdgeInsets.only(top: 3), child: Row(children: [Expanded(child: Text('छूट', style: t(11))), Text('− ${n0(x.disc)}', style: t(11))])),
        if (x.gst > 0) Padding(padding: const EdgeInsets.only(top: 3), child: Row(children: [Expanded(child: Text('GST ${x.gst.toInt()}%', style: t(11))), Text(n0(x.gstAmt), style: t(11))])),
        Container(height: 2, color: ink, margin: const EdgeInsets.only(top: 5)),
        Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Expanded(child: Text('कुल', style: t(16, fw: FontWeight.w800))), Text(_rs(x.total), style: t(16, fw: FontWeight.w800))])),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            x.pay == 'split' ? 'अभी मिले ${_rs(x.paidNow)} · बाकी ${_rs(x.udhar)} उधार' : (x.pay == 'udhar' ? 'उधार — खाते में जुड़ा' : '${_payName[x.pay]} से मिला ✓'),
            textAlign: TextAlign.right,
            style: t(10.5, c: _payColor(x.pay), fw: FontWeight.w700),
          ),
        ),
        if (u != null && x.pay != 'cash' && x.pay != 'upi') ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFB8862B))),
            child: Row(children: [
              QrImageView(data: w!.upiLink(u, x.udhar.round()), size: 72, padding: EdgeInsets.zero),
              const SizedBox(width: 10),
              Expanded(child: Text('स्कैन करके भुगतान करें\n${u.upi}\n${_rs(x.udhar)}', style: t(10.5, fw: FontWeight.w600))),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        if ((s['foot'] ?? '').isNotEmpty) Text(s['foot']!, textAlign: TextAlign.center, style: t(9.5, c: sub)),
        Text('धन्यवाद 🙏 · बोलो ऐप से बना', textAlign: TextAlign.center, style: t(9, c: const Color(0xFF9A8B6C))),
      ]),
    );
    return Scaffold(
      backgroundColor: B.dark ? const Color(0xFF1A1610) : const Color(0xFFE9E2D2),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        automaticallyImplyLeading: false,
        title: Text('बिल #${x.no}', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800)),
        actions: [IconButton(onPressed: _delete, icon: Icon(Icons.delete_outline_rounded, color: B.dim)), closeX(context)],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 16), children: [
        Center(
          child: Container(
            decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 24, offset: const Offset(0, 10))]),
            child: FittedBox(child: RepaintBoundary(key: key, child: paper)),
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: widget.pick
              ? SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: () async {
                      final f = await _pdf();
                      if (f != null && context.mounted) Navigator.pop(context, f.path);
                    },
                    style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    child: const Text('✓ ये बिल याद में जोड़ें', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                )
              : Row(children: [
            Expanded(
              flex: 3,
              child: SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _send,
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1F8A4C), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('WhatsApp / भेजें', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final f = await _pdf();
                    if (f != null) await Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')]);
                  },
                  style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.goldDeep), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: const Text('PDF / छापें'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
