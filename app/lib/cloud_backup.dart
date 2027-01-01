import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as gd;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup.dart';
import 'theme.dart';

/// दुकानदार के अपने Google Drive के छिपे फ़ोल्डर में बैकअप
/// (सिर्फ़ बोलो इसे खोल सकता है · Filipra के पास कुछ नहीं आता)
class Cloud {
  static final gs = GoogleSignIn(scopes: [gd.DriveApi.driveAppdataScope]);
  static GoogleSignInAccount? acc;
  static String err = '';
  static final busy = ValueNotifier<bool>(false);
  static const _skip = {'ovY', 'ovOpen', 'nlOn', 'nlBeat', 'payPkgs', 'payDebug', 'lastBackup', 'cloudLast', 'cloudSize', 'restoreAsked'};

  static Future<GoogleSignInAccount?> signIn({bool silent = false}) async {
    err = '';
    try {
      acc = await gs.signInSilently();
      if (acc == null && !silent) acc = await gs.signIn();
    } catch (e) {
      err = '$e';
      acc = null;
    }
    if (acc != null) {
      final p = await SharedPreferences.getInstance();
      await p.setString('cloudEmail', acc!.email);
    }
    return acc;
  }

  static Future<void> signOut() async {
    try {
      await gs.disconnect();
    } catch (_) {
      try {
        await gs.signOut();
      } catch (_) {}
    }
    acc = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('cloudEmail');
  }

  static Future<gd.DriveApi?> _api({bool silent = true}) async {
    if (acc == null) await signIn(silent: silent);
    if (acc == null) return null;
    final c = await gs.authenticatedClient();
    return c == null ? null : gd.DriveApi(c);
  }

  /// अभी कितना डेटा है — दिखाने के लिए
  static Future<Map<String, String>> summary() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    var cust = 0, entries = 0, cards = 0, photos = 0;
    try {
      final l = jsonDecode(p.getString('khata') ?? '[]') as List;
      cust = l.length;
      for (final c in l) {
        entries += ((c as Map)['e'] as List? ?? []).length;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    try {
      final hf = File('${docs.path}/holder.json');
      if (await hf.exists()) cards = (jsonDecode(await hf.readAsString()) as List).length;
    } catch (_) {}
    try {
      photos = docs.listSync().whereType<File>().where((f) => _isPic(f.path)).length;
    } catch (_) {}
    return {'cust': '$cust', 'entries': '$entries', 'cards': '$cards', 'photos': '$photos'};
  }

  static bool _isPic(String p) => RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(p);

  static Future<Map<String, dynamic>> _prefs() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final data = <String, dynamic>{};
    for (final k in p.getKeys()) {
      if (_skip.contains(k)) continue;
      final v = p.get(k);
      if (v is String) {
        data[k] = {'t': 's', 'v': v};
      } else if (v is bool) {
        data[k] = {'t': 'b', 'v': v};
      } else if (v is int) {
        data[k] = {'t': 'i', 'v': v};
      } else if (v is double) {
        data[k] = {'t': 'd', 'v': v};
      } else if (v is List) {
        data[k] = {'t': 'l', 'v': v.map((e) => '$e').toList()};
      }
    }
    return data;
  }

  /// बैकअप अभी — लौटाता है: गलती का संदेश, या null (सब ठीक)
  static Future<String?> backup({bool? photos, bool interactive = true}) async {
    if (busy.value) return 'पहले से चल रहा है';
    busy.value = true;
    try {
      final p = await SharedPreferences.getInstance();
      final withPics = photos ?? (p.getBool('cloudPics') ?? true);
      final api = await _api(silent: !interactive);
      if (api == null) return err.isNotEmpty ? 'Google से जुड़ नहीं पाए: $err' : 'Google अकाउंट चुनें';
      final docs = await getApplicationDocumentsDirectory();
      final files = docs.listSync().whereType<File>().where((f) => !f.path.endsWith('.tmp') && (withPics || !_isPic(f.path))).map((f) => f.path).toList();
      final prefs = jsonEncode({'app': 'bolo', 'v': 2, 'at': DateTime.now().millisecondsSinceEpoch, 'docs': docs.path, 'prefs': await _prefs()});
      final bytes = await compute(_zip, [prefs, ...files]);
      final sum = await summary();
      final now = DateTime.now();
      String two(int x) => x.toString().padLeft(2, '0');
      final f = gd.File()
        ..name = 'bolo_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}.zip'
        ..parents = ['appDataFolder']
        ..appProperties = {...sum, 'pics': withPics ? '1' : '0'};
      await api.files.create(f, uploadMedia: gd.Media(Stream.value(bytes), bytes.length), uploadOptions: gd.ResumableUploadOptions());
      // 7 से पुराने हटाएँ
      final all = await list(api: api);
      for (final old in all.skip(7)) {
        try {
          await api.files.delete(old.id!);
        } catch (_) {}
      }
      await p.setInt('cloudLast', now.millisecondsSinceEpoch);
      await p.setInt('cloudSize', bytes.length);
      return null;
    } catch (e) {
      return 'बैकअप नहीं हुआ: $e';
    } finally {
      busy.value = false;
    }
  }

  static Future<List<gd.File>> list({gd.DriveApi? api, bool interactive = false}) async {
    api ??= await _api(silent: !interactive);
    if (api == null) return [];
    final r = await api.files.list(spaces: 'appDataFolder', orderBy: 'createdTime desc', $fields: 'files(id,name,size,createdTime,appProperties)', pageSize: 50);
    return r.files ?? [];
  }

  /// बैकअप से सब वापस
  static Future<String?> restore(String id) async {
    busy.value = true;
    try {
      final api = await _api();
      if (api == null) return 'Google से जुड़ नहीं पाए';
      final m = await api.files.get(id, downloadOptions: gd.DownloadOptions.fullMedia) as gd.Media;
      final bb = BytesBuilder(copy: false);
      await for (final ch in m.stream) {
        bb.add(ch);
      }
      final docs = await getApplicationDocumentsDirectory();
      final prefsJson = await compute(_unzip, [bb.takeBytes(), docs.path]);
      if (prefsJson == null) return 'बैकअप फ़ाइल ठीक नहीं';
      final mm = jsonDecode(prefsJson) as Map;
      final oldDocs = '${mm['docs'] ?? ''}';
      final p = await SharedPreferences.getInstance();
      for (final e in (mm['prefs'] as Map).entries) {
        final k = '${e.key}';
        final t = e.value['t'];
        var v = e.value['v'];
        // फ़ोटो के रास्ते नए फ़ोन के हिसाब से
        if (v is String && oldDocs.isNotEmpty && oldDocs != docs.path) v = v.replaceAll(oldDocs, docs.path);
        switch (t) {
          case 's':
            await p.setString(k, v as String);
          case 'b':
            await p.setBool(k, v as bool);
          case 'i':
            await p.setInt(k, (v as num).toInt());
          case 'd':
            await p.setDouble(k, (v as num).toDouble());
          case 'l':
            await p.setStringList(k, [for (final x in v as List) '$x']);
        }
      }
      // कार्ड होल्डर की फ़ाइल में भी रास्ते ठीक करें
      if (oldDocs.isNotEmpty && oldDocs != docs.path) {
        final hf = File('${docs.path}/holder.json');
        if (await hf.exists()) await hf.writeAsString((await hf.readAsString()).replaceAll(oldDocs, docs.path));
      }
      await p.setBool('restoreAsked', true);
      return null;
    } catch (e) {
      return 'वापस नहीं आया: $e';
    } finally {
      busy.value = false;
    }
  }

  /// ऐप खुलते समय: 20 घंटे से ज़्यादा हो गए तो चुपचाप बैकअप
  static Future<void> autoIfDue() async {
    try {
      final p = await SharedPreferences.getInstance();
      if ((p.getString('cloudEmail') ?? '').isEmpty) return;
      if (!(p.getBool('cloudAuto') ?? true)) return;
      final last = p.getInt('cloudLast') ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - last < 20 * 3600 * 1000) return;
      if (p.getBool('cloudWifi') ?? false) {
        final c = await Connectivity().checkConnectivity();
        if (!c.contains(ConnectivityResult.wifi) && !c.contains(ConnectivityResult.ethernet)) return;
      }
      await Future.delayed(const Duration(seconds: 8)); // ऐप पहले आराम से खुल जाए
      await backup(interactive: false);
    } catch (_) {}
  }
}

Uint8List _zip(List a) {
  final ar = Archive();
  final pj = utf8.encode(a[0] as String);
  ar.addFile(ArchiveFile('bolo_prefs.json', pj.length, pj));
  for (final path in a.skip(1)) {
    try {
      final f = File(path as String);
      final b = f.readAsBytesSync();
      ar.addFile(ArchiveFile(f.uri.pathSegments.last, b.length, b));
    } catch (_) {}
  }
  return Uint8List.fromList(ZipEncoder().encode(ar)!);
}

String? _unzip(List a) {
  final ar = ZipDecoder().decodeBytes(a[0] as Uint8List);
  String? prefs;
  for (final f in ar.files) {
    if (!f.isFile) continue;
    final data = f.content as List<int>;
    if (f.name == 'bolo_prefs.json') {
      prefs = utf8.decode(data);
    } else if (!f.name.contains('/') && !f.name.contains('..')) {
      File('${a[1]}/${f.name}').writeAsBytesSync(data);
    }
  }
  return prefs;
}

String _when(int ms) {
  if (ms == 0) return 'अभी तक नहीं';
  const mn = ['जन', 'फ़र', 'मार्च', 'अप्रै', 'मई', 'जून', 'जुला', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'];
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final n = DateTime.now();
  final d = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final part = t.hour < 12 ? (t.hour < 5 ? 'रात' : 'सुबह') : (t.hour < 17 ? 'दोपहर' : (t.hour < 20 ? 'शाम' : 'रात'));
  final time = '$h:${t.minute.toString().padLeft(2, '0')} $part';
  return d == 0 ? 'आज, $time' : (d == 1 ? 'कल, $time' : '${t.day} ${mn[t.month - 1]}, $time');
}

String _mb(int b) => b <= 0 ? '' : '${(b / 1048576).toStringAsFixed(b > 10485760 ? 0 : 1)} MB';

// ═════════════ बैकअप पेज ═════════════
class CloudScreen extends StatefulWidget {
  const CloudScreen({super.key});
  @override
  State<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends State<CloudScreen> {
  String email = '';
  int last = 0, size = 0;
  bool auto = true, wifi = false, pics = true;
  List<gd.File> olds = [];
  bool loading = false;
  Map<String, String> sum = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final s = await Cloud.summary();
    setState(() {
      email = p.getString('cloudEmail') ?? '';
      last = p.getInt('cloudLast') ?? 0;
      size = p.getInt('cloudSize') ?? 0;
      auto = p.getBool('cloudAuto') ?? true;
      wifi = p.getBool('cloudWifi') ?? false;
      pics = p.getBool('cloudPics') ?? true;
      sum = s;
    });
    if (email.isNotEmpty) {
      setState(() => loading = true);
      final l = await Cloud.list();
      if (mounted) {
        setState(() {
          olds = l;
          loading = false;
        });
      }
    }
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _connect() async {
    final a = await Cloud.signIn();
    if (a == null) {
      _snack(Cloud.err.isEmpty ? 'Google अकाउंट नहीं चुना' : 'जुड़ नहीं पाए — ${Cloud.err.length > 90 ? Cloud.err.substring(0, 90) : Cloud.err}');
      return;
    }
    await _load();
    if (olds.isNotEmpty && mounted) {
      final go = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: B.panel,
          title: Text('पुराना बैकअप मिला', style: TextStyle(color: B.gold2)),
          content: Text('${_when(DateTime.tryParse('${olds.first.createdTime}')?.millisecondsSinceEpoch ?? 0)} का बैकअप है। वापस लाएँ?', style: TextStyle(color: B.txt)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('नहीं')),
            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('हाँ, वापस लाएँ')),
          ],
        ),
      );
      if (go == true) await _restore(olds.first);
    } else {
      await _backup();
    }
  }

  Future<void> _backup() async {
    final e = await Cloud.backup();
    if (!mounted) return;
    _snack(e ?? '✓ बैकअप हो गया');
    _load();
  }

  Future<void> _restore(gd.File f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('ये बैकअप वापस लाएँ?', style: TextStyle(color: B.txt)),
        content: Text('अभी फ़ोन में जो हिसाब है, उसकी जगह बैकअप वाला आ जाएगा।', style: TextStyle(color: B.dim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('नहीं')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('हाँ')),
        ],
      ),
    );
    if (ok != true) return;
    final e = await Cloud.restore(f.id!);
    if (!mounted) return;
    if (e != null) {
      _snack(e);
      return;
    }
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('✓ सब वापस आ गया', style: TextStyle(color: B.gold2)),
        content: Text('बोलो को एक बार बंद करके फिर खोलें, ताकि सब नया दिखे।', style: TextStyle(color: B.txt)),
        actions: [TextButton(onPressed: () => SystemNavigatorPop.pop(), child: const Text('ठीक है — ऐप बंद करें'))],
      ),
    );
  }

  Future<void> _set(String k, bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(k, v);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final ok = email.isNotEmpty;
    Widget sw(IconData i, String t, String sub, bool v, String k) => SwitchListTile(
          value: v,
          onChanged: ok ? (x) => _set(k, x) : null,
          activeColor: const Color(0xFF2F9E5F),
          secondary: Icon(i, color: B.gold2),
          title: Text(t, style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
          subtitle: Text(sub, style: TextStyle(color: B.dim, fontSize: 12)),
        );
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: Text('बैकअप', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
      body: ValueListenableBuilder<bool>(
        valueListenable: Cloud.busy,
        builder: (_, busy, __) => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: ok ? const [Color(0xFF1F6B3D), Color(0xFF2F9E5F)] : const [Color(0xFF8A5A12), Color(0xFFC99A3C)]),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 20, offset: const Offset(0, 10))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ok ? (last > 0 ? 'सब सुरक्षित है ✓' : 'जुड़ गया — पहला बैकअप लें') : 'अभी Google बैकअप चालू नहीं', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 2),
              Text(ok ? 'आख़िरी बैकअप: ${_when(last)}' : 'फ़ोन खोने या ऐप हटाने पर सब वापस पाने के लिए जुड़ें',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, height: 1.3)),
              const SizedBox(height: 6),
              Text(ok ? '☁️ $email का Google Drive${size > 0 ? ' · ${_mb(size)}' : ''}' : '${sum['cust'] ?? 0} ग्राहक · ${sum['entries'] ?? 0} एंट्री · ${sum['cards'] ?? 0} कार्ड · ${sum['photos'] ?? 0} फ़ोटो',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: busy ? null : (ok ? _backup : _connect),
                  style: FilledButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.2), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(ok ? '↻ अभी बैकअप लें' : 'Google अकाउंट से जुड़ें', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
            child: Column(children: [
              sw(Icons.schedule_rounded, 'रोज़ अपने आप', 'दिन में पहली बार ऐप खुलने पर, चुपचाप', auto, 'cloudAuto'),
              sw(Icons.wifi_rounded, 'सिर्फ़ Wi-Fi पर', 'बंद = मोबाइल डेटा से भी', wifi, 'cloudWifi'),
              sw(Icons.photo_library_outlined, 'फ़ोटो भी', '${sum['photos'] ?? 0} फ़ोटो (कार्ड, खाता, माल)', pics, 'cloudPics'),
            ]),
          ),
          if (ok) ...[
            const SizedBox(height: 16),
            Row(children: [
              Text('पुराने बैकअप (7 तक)', style: TextStyle(color: B.dim, fontWeight: FontWeight.w800, fontSize: 12.5)),
              const Spacer(),
              if (loading) SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: B.gold)),
            ]),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: B.line)),
              child: Column(children: [
                if (olds.isEmpty && !loading) Padding(padding: const EdgeInsets.all(16), child: Text('अभी कोई बैकअप नहीं', style: TextStyle(color: B.dim))),
                for (final f in olds)
                  ListTile(
                    dense: true,
                    title: Text(_when(f.createdTime?.millisecondsSinceEpoch ?? 0), style: TextStyle(color: B.txt, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${f.appProperties?['cust'] ?? '?'} ग्राहक · ${f.appProperties?['cards'] ?? '?'} कार्ड · ${_mb(int.tryParse(f.size ?? '') ?? 0)}',
                      style: TextStyle(color: B.dim, fontSize: 11.5),
                    ),
                    trailing: TextButton(onPressed: busy ? null : () => _restore(f), child: Text('वापस लाएँ', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () async {
                await Cloud.signOut();
                _load();
              },
              icon: Icon(Icons.logout_rounded, color: B.dim, size: 18),
              label: Text('दूसरा Google अकाउंट चुनें', style: TextStyle(color: B.dim)),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
            child: Row(children: [
              Icon(Icons.save_alt_rounded, color: B.gold2),
              const SizedBox(width: 10),
              Expanded(child: Text('बिना इंटरनेट: बैकअप फ़ाइल बनाकर खुद कहीं रख लें', style: TextStyle(color: B.txt, fontSize: 12.5))),
              TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupScreen())), child: Text('फ़ाइल', style: TextStyle(color: B.gold2))),
            ]),
          ),
          const SizedBox(height: 10),
          Text('बैकअप आपके अपने Google Drive के छिपे फ़ोल्डर में जाता है। उसे सिर्फ़ बोलो खोल सकता है — Filipra या कोई और नहीं।', style: TextStyle(color: B.dim, fontSize: 11.5, height: 1.5)),
        ]),
      ),
    );
  }
}

class SystemNavigatorPop {
  static void pop() => exit(0);
}

// ═════════════ ऐप दोबारा डालने पर: पुराना हिसाब वापस लाएँ? ═════════════
class RestoreOffer extends StatefulWidget {
  final VoidCallback onDone;
  const RestoreOffer({super.key, required this.onDone});
  @override
  State<RestoreOffer> createState() => _RestoreOfferState();
}

class _RestoreOfferState extends State<RestoreOffer> {
  gd.File? found;
  String email = '';
  String msg = '';
  bool working = false;

  Future<void> _pick({bool other = false}) async {
    setState(() {
      working = true;
      msg = '';
    });
    if (other) await Cloud.signOut();
    final a = await Cloud.signIn();
    if (a == null) {
      setState(() {
        working = false;
        msg = Cloud.err.isEmpty ? '' : 'Google से जुड़ नहीं पाए';
      });
      return;
    }
    final l = await Cloud.list(interactive: true);
    setState(() {
      email = a.email;
      found = l.isEmpty ? null : l.first;
      working = false;
      msg = l.isEmpty ? 'इस अकाउंट में बोलो का कोई बैकअप नहीं मिला' : '';
    });
  }

  Future<void> _skip() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('restoreAsked', true);
    widget.onDone();
  }

  Future<void> _restore() async {
    setState(() => working = true);
    final e = await Cloud.restore(found!.id!);
    if (!mounted) return;
    setState(() => working = false);
    if (e != null) {
      setState(() => msg = e);
      return;
    }
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('✓ सब वापस आ गया', style: TextStyle(color: B.gold2)),
        content: Text('बोलो को एक बार बंद करके फिर खोलें।', style: TextStyle(color: B.txt)),
        actions: [TextButton(onPressed: () => SystemNavigatorPop.pop(), child: const Text('ठीक है'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ap = found?.appProperties ?? {};
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 40, 22, 20),
          child: Column(children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(26), boxShadow: [BoxShadow(color: B.gold.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 12))]),
              child: const Icon(Icons.cloud_download_outlined, size: 40, color: Color(0xFF2A1E05)),
            ),
            const SizedBox(height: 20),
            Text('पुराना हिसाब वापस लाएँ?', style: TextStyle(color: B.gold2, fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text('पहले बोलो इस्तेमाल किया था? उसी Google अकाउंट से जुड़ें — सारा खाता, कार्ड और QR वापस आ जाएगा।',
                textAlign: TextAlign.center, style: TextStyle(color: B.dim, height: 1.6)),
            const SizedBox(height: 26),
            if (email.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    CircleAvatar(backgroundColor: const Color(0xFF4A78BF), child: Text(email[0].toUpperCase(), style: const TextStyle(color: Colors.white))),
                    const SizedBox(width: 12),
                    Expanded(child: Text(email, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700))),
                  ]),
                  if (found != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFF2F9E5F).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                      child: Text(
                        '✓ बैकअप मिला · ${_when(found!.createdTime?.millisecondsSinceEpoch ?? 0)}\n${ap['cust'] ?? '?'} ग्राहक · ${ap['entries'] ?? '?'} एंट्री · ${ap['cards'] ?? '?'} कार्ड · ${ap['photos'] ?? '?'} फ़ोटो',
                        style: const TextStyle(color: Color(0xFF2F9E5F), fontWeight: FontWeight.w600, height: 1.5),
                      ),
                    ),
                  ],
                ]),
              ),
            if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFE5A23B)))),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: working ? null : (found != null ? _restore : () => _pick()),
                style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: working
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: B.onGold))
                    : Text(found != null ? '✓ सब वापस लाएँ' : 'Google अकाउंट चुनें', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
            ),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (email.isNotEmpty) TextButton(onPressed: working ? null : () => _pick(other: true), child: Text('दूसरा अकाउंट', style: TextStyle(color: B.gold2))),
              TextButton(onPressed: working ? null : _skip, child: Text('नया शुरू करें', style: TextStyle(color: B.dim))),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// ऐप नया है? (कोई हिसाब / UPI / कार्ड नहीं और पहले नहीं पूछा)
Future<bool> shouldOfferRestore() async {
  final p = await SharedPreferences.getInstance();
  if (p.getBool('restoreAsked') ?? false) return false;
  final empty = (p.getString('khata') ?? '[]').length < 5 && (p.getString('upiList') ?? '[]').length < 5;
  final docs = await getApplicationDocumentsDirectory();
  final noCards = !File('${docs.path}/holder.json').existsSync();
  if (!(empty && noCards)) {
    await p.setBool('restoreAsked', true);
    return false;
  }
  return true;
}
