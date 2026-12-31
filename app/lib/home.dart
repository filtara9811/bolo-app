import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'patti_ctl.dart';
import 'qr.dart';
import 'khata.dart';
import 'backup.dart';
import 'theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Store.i.fetchActive().then((_) => mounted ? setState(() {}) : null);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fromPatti());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _fromPatti();
      Patti.hide(); // ऐप सामने हो तो पट्टी की ज़रूरत नहीं
    }
    if (s == AppLifecycleState.paused && Store.i.patti) Patti.show();
  }

  /// पट्टी से कोई ऐप खुलवाया गया हो
  Future<void> _fromPatti() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final t = p.getString('ovOpen');
    if (t == null) return;
    await p.remove('ovOpen');
    if (!mounted) return;
    openMiniApp(context, t);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: index == 0
              ? HomeTab(key: const ValueKey('h'), onChanged: () => setState(() {}))
              : ProfileTab(key: const ValueKey('p'), onChanged: () => setState(() {})),
        ),
      ),
      bottomNavigationBar: _nav(),
    );
  }

  Widget _nav() {
    return Container(
      height: 86,
      decoration: const BoxDecoration(color: Color(0xFF100E0A), border: Border(top: BorderSide(color: B.line))),
      child: Row(children: [
        _navItem(Icons.home_rounded, 'होम', 0),
        Expanded(
          child: GestureDetector(
            onTap: () => showStore(context, () => setState(() {})),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(center: Alignment(-0.2, -0.3), colors: [B.gold2, B.gold, Color(0xFF7D5E1C)]),
                  boxShadow: [BoxShadow(color: B.gold.withValues(alpha: 0.45), blurRadius: 22)],
                ),
                child: const Icon(Icons.apps_rounded, color: B.onGold, size: 30),
              ),
              const SizedBox(height: 2),
              const Text('सभी ऐप', style: TextStyle(fontSize: 11.5, color: B.gold2)),
            ]),
          ),
        ),
        _navItem(Icons.person_rounded, 'प्रोफ़ाइल', 1),
      ]),
    );
  }

  Widget _navItem(IconData ic, String t, int i) => Expanded(
        child: InkWell(
          onTap: () => setState(() => index = i),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, color: index == i ? B.gold2 : B.dim),
            const SizedBox(height: 3),
            Text(t, style: TextStyle(fontSize: 12, color: index == i ? B.gold2 : B.dim)),
          ]),
        ),
      );
}

/// किसी छोटे ऐप को खोलना
void openMiniApp(BuildContext context, String id) {
  if (id == 'pay:setup') {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QrScreen(action: 'setup')));
    return;
  }
  if (id == 'qr' || id.startsWith('qr:')) {
    final act = id.startsWith('qr:') ? id.substring(3) : null;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => QrScreen(action: act)));
    return;
  }
  if (id == 'udhar' || id == 'udhar:voice') {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => KhataScreen(startVoice: id == 'udhar:voice')));
    return;
  }
  final a = appById(id);
  if (a == null) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => SoonScreen(app: a)));
}

// ───────────── होम ─────────────
class HomeTab extends StatefulWidget {
  final VoidCallback onChanged;
  const HomeTab({super.key, required this.onChanged});
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with SingleTickerProviderStateMixin {
  late final AnimationController spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  double rot = 0; // उँगली से घुमाया कोण

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mine = Store.i.owned.map(appById).whereType<AppItem>().toList();
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 24), children: [
      Row(children: [
        const BoloLogo(size: 46),
        const SizedBox(width: 12),
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('बोलो', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: B.gold2, height: 1.05)),
          Text('Powered by Filipra', style: TextStyle(fontSize: 12, color: B.dim)),
        ]),
        const Spacer(),
        InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: () => showStore(context, () => setState(widget.onChanged)),
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: B.line)),
            child: const Icon(Icons.shopping_basket_outlined, color: B.gold2),
          ),
        ),
      ]),
      const SizedBox(height: 18),
      AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (context, c) {
          final size = c.maxWidth;
          final r = size / 2 - 42;
          final n = mine.length;
          final ctr = Offset(size / 2, size / 2);
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanUpdate: (d) {
              final p2 = d.localPosition - ctr;
              final p1 = p2 - d.delta;
              if (p2.distance < 40) return;
              setState(() => rot += math.atan2(p2.dy, p2.dx) - math.atan2(p1.dy, p1.dx));
            },
            child: AnimatedBuilder(
            animation: spin,
            builder: (context, _) {
              final t = Curves.easeOutBack.transform(spin.value);
              return Stack(children: [
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('मेरे चालू ऐप', style: TextStyle(color: B.dim, fontSize: 15)),
                    Text('$n', style: const TextStyle(color: B.gold2, fontSize: 64, fontWeight: FontWeight.w800, height: 1.1)),
                    Text('${kApps.length} में से', style: const TextStyle(color: B.dim, fontSize: 14)),
                    const SizedBox(height: 10),
                    _pattiSwitch(),
                  ]),
                ),
                for (int i = 0; i < n; i++)
                  Builder(builder: (_) {
                    final ang = -math.pi / 2 + rot + (2 * math.pi * i / math.max(n, 1)) * t;
                    final x = size / 2 + r * math.cos(ang) - 38;
                    final y = size / 2 + r * math.sin(ang) - 28;
                    return Positioned(
                      left: x,
                      top: y,
                      child: Opacity(opacity: spin.value, child: _ringIcon(mine[i])),
                    );
                  }),
              ]);
            },
          ),
          );
        }),
      ),
      const SizedBox(height: 8),
      const Text('गोला उँगली से घुमाएँ · ऐप पर टैप करें, खुल जाएगा',
          textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 13.5)),
      const SizedBox(height: 16),
      Row(children: [
        _stat('${mine.length}', 'मेरे ऐप'),
        const SizedBox(width: 10),
        _stat(Store.i.patti ? 'चालू' : 'बंद', 'तैरती पट्टी'),
        const SizedBox(width: 10),
        _stat(Store.i.plan, 'प्लान'),
      ]),
    ]);
  }

  Widget _ringIcon(AppItem a) => GestureDetector(
        onTap: () => openMiniApp(context, a.id),
        child: SizedBox(
          width: 76,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: B.panel2,
                  shape: BoxShape.circle,
                  border: Border.all(color: B.goldDeep, width: 1.4),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4))],
                ),
                child: Icon(iconOf(a.id), color: B.gold2, size: 25),
              ),
              if (a.ai)
                Positioned(
                  right: -6,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(8)),
                    child: const Text('AI', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: B.onGold)),
                  ),
                ),
            ]),
            const SizedBox(height: 3),
            Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: B.dim, fontSize: 10.5)),
          ]),
        ),
      );

  Widget _pattiSwitch() => GestureDetector(
        onTap: () => togglePatti(context, !Store.i.patti, () => setState(widget.onChanged)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(30), border: Border.all(color: B.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 46,
              height: 26,
              padding: const EdgeInsets.all(3),
              alignment: Store.i.patti ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(color: Store.i.patti ? B.ok : const Color(0xFF3A3122), borderRadius: BorderRadius.circular(14)),
              child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
            ),
            const SizedBox(width: 10),
            const Text('तैरती पट्टी', style: TextStyle(color: B.txt, fontSize: 15)),
          ]),
        ),
      );

  Widget _stat(String v, String l) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
          child: Column(children: [
            Text(v, style: const TextStyle(fontSize: 24, color: B.gold2, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(l, style: const TextStyle(fontSize: 13, color: B.dim)),
          ]),
        ),
      );
}

/// पट्टी चालू/बंद — पहले साफ़ बताओ कि अनुमति क्यों चाहिए (Play का नियम)
Future<void> togglePatti(BuildContext context, bool on, VoidCallback done) async {
  if (!on) {
    await Store.i.setPatti(false);
    await Patti.hide();
    done();
    return;
  }
  if (!await Patti.ok()) {
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: B.panel,
        title: const Text('तैरती पट्टी', style: TextStyle(color: B.gold2)),
        content: const Text(
          'बोलो की पट्टी दूसरे ऐप (जैसे WhatsApp) के ऊपर किनारे पर दिखेगी, ताकि QR और आपके ऐप एक टैप में खुलें।\n\n'
          'इसके लिए अगली स्क्रीन पर "दूसरे ऐप के ऊपर दिखाएँ" की अनुमति चालू करें। '
          'पट्टी आपकी स्क्रीन नहीं पढ़ती और कभी भी बंद की जा सकती है।',
          style: TextStyle(color: B.txt, height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('अभी नहीं', style: TextStyle(color: B.dim))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('अनुमति दें', style: TextStyle(color: B.gold2))),
        ],
      ),
    );
    if (go != true) return;
    await Patti.ask();
    if (!await Patti.ok()) return;
  }
  await Store.i.setPatti(true);
  done();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('पट्टी चालू — होम बटन दबाइए, पट्टी किनारे पर दिखेगी')),
    );
  }
}

// ───────────── ऐप दुकान (नीचे से) ─────────────
void showStore(BuildContext context, VoidCallback changed) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _StoreSheet(changed: changed),
  );
}

class _StoreSheet extends StatefulWidget {
  final VoidCallback changed;
  const _StoreSheet({required this.changed});
  @override
  State<_StoreSheet> createState() => _StoreSheetState();
}

class _StoreSheetState extends State<_StoreSheet> {
  String cat = 'सभी';
  String q = '';

  @override
  Widget build(BuildContext context) {
    final cats = ['सभी', ...{for (final a in kApps) a.cat}];
    final list = kApps.where((a) => (cat == 'सभी' || a.cat == cat) && (q.isEmpty || a.name.contains(q) || a.desc.contains(q))).toList();
    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, sc) => Container(
        decoration: const BoxDecoration(
          color: B.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: B.line)),
        ),
        child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(18, 10, 18, 30), children: [
          Center(child: Container(width: 46, height: 5, decoration: BoxDecoration(color: const Color(0xFF4A3F2B), borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 14),
          const Text('सभी ऐप', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: B.gold2)),
          const Text('पसंद का ऐप जोड़ें — लाइसेंस से चालू', style: TextStyle(color: B.dim, fontSize: 14)),
          const SizedBox(height: 12),
          TextField(
            style: const TextStyle(color: B.txt),
            decoration: const InputDecoration(hintText: 'खोजें — जैसे QR, अनुवाद, बिल', prefixIcon: Icon(Icons.search, color: B.dim)),
            onChanged: (v) => setState(() => q = v.trim()),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in cats)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: cat == c,
                    onSelected: (_) => setState(() => cat = c),
                    selectedColor: B.gold,
                    backgroundColor: B.panel2,
                    labelStyle: TextStyle(color: cat == c ? B.onGold : B.txt, fontWeight: FontWeight.w600),
                    side: const BorderSide(color: B.line),
                    showCheckmark: false,
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.82),
            itemBuilder: (_, i) => _tile(list[i]),
          ),
        ]),
      ),
    );
  }

  Widget _tile(AppItem a) {
    final mine = Store.i.owned.contains(a.id);
    final live = Store.i.active.contains(a.id);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: B.ink, borderRadius: BorderRadius.circular(20), border: Border.all(color: B.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
            child: Icon(iconOf(a.id), color: B.gold2, size: 24),
          ),
          const Spacer(),
          if (a.ai)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(8)),
              child: const Text('AI', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: B.onGold)),
            ),
        ]),
        const SizedBox(height: 8),
        Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: B.txt)),
        const SizedBox(height: 2),
        Expanded(child: Text(a.desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: B.dim))),
        Row(children: [
          Text(a.price == 0 ? 'मुफ़्त' : '₹${a.price}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: B.gold2)),
          const Spacer(),
          if (mine)
            _pill('✓ चालू', B.ok, () => openMiniApp(context, a.id))
          else if (!live)
            _pill('जल्द', B.dim, null)
          else
            _pill('+ जोड़ें', B.gold, () async {
              await Store.i.add(a.id);
              widget.changed();
              setState(() {});
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${a.name} जुड़ गया (डेमो — असली ख़रीद लाइसेंस से होगी)')));
              }
            }),
        ]),
      ]),
    );
  }

  Widget _pill(String t, Color c, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withValues(alpha: 0.7))),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c)),
        ),
      );
}

// ───────────── प्रोफ़ाइल ─────────────
class ProfileTab extends StatelessWidget {
  final VoidCallback onChanged;
  const ProfileTab({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 24), children: [
      const Text('प्रोफ़ाइल', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: B.gold2)),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF2A2212), B.panel]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF6B5A2A)),
        ),
        child: Row(children: [
          const BoloLogo(size: 52),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('प्लान: ${Store.i.plan}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: B.txt)),
            Text('${Store.i.owned.length} ऐप चालू', style: const TextStyle(color: B.dim)),
          ]),
        ]),
      ),
      const SizedBox(height: 14),
      _row(context, Icons.cloud_upload_outlined, 'बैकअप और डेटा', 'Google Drive बैकअप, फ़ाइल बनाएँ, वापस लाएँ',
          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen()))),
      _row(context, Icons.key_outlined, 'लाइसेंस की डालें', 'रीसेलर से मिली की से ऐप चालू करें', () => _licenseDialog(context)),
      _row(context, Icons.picture_in_picture_alt_outlined, 'तैरती पट्टी', Store.i.patti ? 'चालू है' : 'बंद है',
          () => togglePatti(context, !Store.i.patti, onChanged)),
      _row(context, Icons.storefront_outlined, 'कमाओ (रीसेलर बनें)', 'जल्द आ रहा है', null),
      _row(context, Icons.language_rounded, 'भाषा', 'हिंदी', null),
      const SizedBox(height: 20),
      const Center(child: Text('बोलो 1.0 · Powered by Filipra Private Limited', style: TextStyle(color: B.dim, fontSize: 12.5))),
    ]);
  }

  Widget _row(BuildContext context, IconData ic, String t, String s, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: B.panel,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
              child: Row(children: [
                Icon(ic, color: B.gold2, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, style: const TextStyle(fontSize: 16, color: B.txt, fontWeight: FontWeight.w600)),
                    Text(s, style: const TextStyle(fontSize: 13, color: B.dim)),
                  ]),
                ),
                if (onTap != null) const Icon(Icons.chevron_right, color: B.dim),
              ]),
            ),
          ),
        ),
      );

  void _licenseDialog(BuildContext context) {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: const Text('लाइसेंस की', style: TextStyle(color: B.gold2)),
        content: TextField(
          controller: c,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(color: B.txt, letterSpacing: 1.2),
          decoration: const InputDecoration(hintText: 'BOLO-XXXX-XXXX-XXXX'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('रद्द', style: TextStyle(color: B.dim))),
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('मोबाइल OTP लॉगिन अगले वर्ज़न में आएगा, तब की चालू होगी')),
              );
            },
            child: const Text('चालू करें', style: TextStyle(color: B.gold2)),
          ),
        ],
      ),
    );
  }
}

// ───────────── जो ऐप अभी बन रहे हैं ─────────────
class SoonScreen extends StatelessWidget {
  final AppItem app;
  const SoonScreen({super.key, required this.app});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: Text(app.name, style: const TextStyle(color: B.gold2))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(iconOf(app.id), color: B.gold2, size: 72),
            const SizedBox(height: 14),
            Text(app.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: B.txt)),
            const SizedBox(height: 6),
            Text(app.desc, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: B.dim)),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
              child: const Text('ये ऐप बन रहा है — एक-एक करके चालू होंगे', style: TextStyle(color: B.gold2)),
            ),
          ]),
        ),
      ),
    );
  }
}
