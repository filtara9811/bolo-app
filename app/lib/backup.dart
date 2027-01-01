import 'dart:convert';
import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';
import 'wallet.dart';

/// जो चीज़ें बैकअप में नहीं जातीं (फ़ोन-ख़ास / जाँच वाली)
const _skip = {'ovY', 'ovOpen', 'nlOn', 'nlBeat', 'payPkgs', 'payDebug', 'lastBackup'};

class Backup {
  /// पूरा डेटा एक फ़ाइल में (UPI के निशान वाली फ़ोटो भी)
  static Future<File> make() async {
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
    final files = <String, String>{};
    final w = await Wallet.load();
    for (final u in w.upis) {
      if (u.img.isNotEmpty) {
        final f = File(u.img);
        if (await f.exists()) files[f.uri.pathSegments.last] = base64Encode(await f.readAsBytes());
      }
    }
    // कार्ड होल्डर (जानकारी — फ़ोटो नहीं)
    try {
      final hf = File('${(await getApplicationDocumentsDirectory()).path}/holder.json');
      if (await hf.exists()) files['holder.json'] = base64Encode(await hf.readAsBytes());
    } catch (_) {}
    final now = DateTime.now();
    final out = jsonEncode({'app': 'bolo', 'v': 1, 'at': now.millisecondsSinceEpoch, 'prefs': data, 'files': files});
    final dir = await getTemporaryDirectory();
    final name = 'bolo-backup-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.json';
    final f = File('${dir.path}/$name');
    await f.writeAsString(out);
    await p.setInt('lastBackup', now.millisecondsSinceEpoch);
    return f;
  }

  /// फ़ाइल से सब वापस। लौटाता है: ठीक रहा या नहीं
  static Future<bool> restore(String path) async {
    final m = jsonDecode(await File(path).readAsString()) as Map;
    if (m['app'] != 'bolo') return false;
    final p = await SharedPreferences.getInstance();
    final docs = await getApplicationDocumentsDirectory();
    final files = (m['files'] as Map? ?? {});
    final moved = <String, String>{};
    for (final e in files.entries) {
      final f = File('${docs.path}/${e.key}');
      await f.writeAsBytes(base64Decode('${e.value}'));
      moved[e.key] = f.path;
    }
    final prefs = m['prefs'] as Map;
    for (final e in prefs.entries) {
      final k = '${e.key}';
      final t = e.value['t'];
      var v = e.value['v'];
      if (k == 'upiList' && v is String) {
        // फ़ोटो का नया रास्ता
        moved.forEach((name, path) => v = (v as String).replaceAllMapped(RegExp('"img":"[^"]*$name"'), (_) => '"img":"$path"'));
      }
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
    return true;
  }
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  int last = 0;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() => last = p.getInt('lastBackup') ?? 0));
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _make() async {
    setState(() => busy = true);
    try {
      final f = await Backup.make();
      setState(() => last = DateTime.now().millisecondsSinceEpoch);
      await Share.shareXFiles([XFile(f.path)], text: 'बोलो का बैकअप — इसे Drive में सेव करें');
    } catch (_) {
      _snack('बैकअप फ़ाइल नहीं बन पाई');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _restore() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = r?.files.single.path;
    if (path == null || !mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: B.panel,
        title: Text('बैकअप से वापस लाएँ?', style: TextStyle(color: B.gold2)),
        content: Text('अभी फ़ोन में जो खाता, UPI ID और History है, वो इस फ़ाइल वाले से बदल जाएगा।', style: TextStyle(color: B.txt, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('नहीं')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: B.gold, foregroundColor: B.onGold),
            child: Text('हाँ, वापस लाएँ'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      final ok = await Backup.restore(path);
      _snack(ok ? '✓ सब वापस आ गया। ऐप एक बार बंद करके खोलें।' : 'ये बोलो की बैकअप फ़ाइल नहीं है');
    } catch (_) {
      _snack('फ़ाइल पढ़ी नहीं जा सकी');
    }
  }

  Future<void> _phoneBackup() async {
    try {
      await AndroidIntent(action: 'android.settings.SETTINGS').launch();
    } catch (_) {}
  }

  Widget _card(IconData i, String t, String s, List<Widget> extra) => Container(
        margin: EdgeInsets.only(bottom: 12),
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(i, color: B.gold2),
            SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(color: B.gold2, fontSize: 15.5, fontWeight: FontWeight.w700))),
          ]),
          SizedBox(height: 6),
          Text(s, style: TextStyle(color: B.dim, fontSize: 13, height: 1.45)),
          ...extra,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final lt = DateTime.fromMillisecondsSinceEpoch(last);
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: Text('बैकअप और डेटा', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
      body: ListView(padding: EdgeInsets.all(16), children: [
        _card(Icons.cloud_done_outlined, 'Google Drive पर अपने आप बैकअप',
            'फ़ोन का अपना बैकअप (आपके Google खाते में) — खाता, UPI ID, History सब। ऐप हटाकर दोबारा डालें तो सब अपने आप वापस आ जाता है। फ़ोन ये लगभग रोज़ एक बार, चार्ज होते समय और Wi-Fi पर लेता है।', [
          SizedBox(height: 10),
          Row(children: [
            Icon(Icons.check_circle_outline_rounded, color: B.ok, size: 18),
            SizedBox(width: 6),
            Text('चालू · कोई लॉगिन नहीं चाहिए', style: TextStyle(color: B.ok)),
          ]),
          SizedBox(height: 10),
          OutlinedButton(
            onPressed: _phoneBackup,
            style: OutlinedButton.styleFrom(foregroundColor: B.gold, side: BorderSide(color: B.goldDeep), minimumSize: Size.fromHeight(44)),
            child: Text('फ़ोन की सेटिंग खोलें (Google → बैकअप)'),
          ),
        ]),
        _card(Icons.upload_file_outlined, 'अभी बैकअप फ़ाइल बनाएँ',
            'एक फ़ाइल बनेगी — "Drive" चुनकर सेव करें, या WhatsApp पर ख़ुद को भेजें। नया फ़ोन लें तो भी काम आएगी। ज़रूरी हिसाब के बाद ये दबा देना सबसे पक्का है।', [
          SizedBox(height: 12),
          GoldButton(busy ? 'बन रही है…' : 'बैकअप फ़ाइल बनाएँ', onTap: busy ? () {} : _make),
          SizedBox(height: 8),
          Text(last == 0 ? 'अभी तक कोई बैकअप फ़ाइल नहीं बनी' : 'आख़िरी बैकअप फ़ाइल: ${dayName(lt)}, ${hhmm(lt)}', style: TextStyle(color: B.dim, fontSize: 12.5)),
        ]),
        _card(Icons.settings_backup_restore_rounded, 'बैकअप से वापस लाएँ', 'Drive या फ़ोन से बोलो की बैकअप फ़ाइल चुनें — पूरा खाता और UPI ID वापस।', [
          SizedBox(height: 10),
          OutlinedButton(
            onPressed: _restore,
            style: OutlinedButton.styleFrom(foregroundColor: B.gold, side: BorderSide(color: B.goldDeep), minimumSize: Size.fromHeight(44)),
            child: Text('फ़ाइल चुनें'),
          ),
        ]),
        Text('सारा डेटा सिर्फ़ आपके फ़ोन और आपके Drive में रहता है · बोलो के सर्वर पर कुछ नहीं जाता',
            textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 12)),
      ]),
    );
  }
}
