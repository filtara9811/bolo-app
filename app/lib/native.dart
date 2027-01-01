import 'dart:typed_data';
import 'package:flutter/services.dart';

/// बोलो के native काम (ऐप + तैरती पट्टी दोनों में)
class Native {
  static const _c = MethodChannel('bolo/native');
  static final Map<String, Uint8List?> _icons = {};

  static Future<bool> openApp(String p) async {
    try {
      return await _c.invokeMethod<bool>('openApp', {'p': p}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>> installed(List<String> l) async {
    try {
      return (await _c.invokeListMethod<String>('installed', {'l': l})) ?? [];
    } catch (_) {
      return [];
    }
  }

  static Future<List<(String, String)>> apps() async {
    try {
      final r = await _c.invokeListMethod<Map>('apps') ?? [];
      return [for (final m in r) ('${m['p']}', '${m['n']}')];
    } catch (_) {
      return [];
    }
  }

  static Future<Uint8List?> icon(String p) async {
    if (_icons.containsKey(p)) return _icons[p];
    try {
      final b = await _c.invokeMethod<Uint8List>('icon', {'p': p});
      _icons[p] = b;
      return b;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> lockNotify(bool on, String title) async {
    try {
      return await _c.invokeMethod<bool>('lockNotify', {'on': on, 'title': title}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> notifOk() async {
    try {
      return await _c.invokeMethod<bool>('notifOk') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// याद: [{id, t, title, text, wa}]
  static Future<int> remSync(List<Map<String, Object>> l) async {
    try {
      return await _c.invokeMethod<int>('remSync', {'l': l}) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static void Function(String)? onPartial;
  static void Function(String)? onLaunch; // सूचना से "WhatsApp पर भेजें"
  static bool _h = false;
  static void _hook() {
    if (_h) return;
    _h = true;
    _c.setMethodCallHandler((c) async {
      if (c.method == 'partial') onPartial?.call('${c.arguments}');
      if (c.method == 'launch') onLaunch?.call('${c.arguments}');
    });
  }

  /// आवाज़ सुनें (पॉपअप में भी) → लिखा हुआ, या null
  static Future<String?> listen({void Function(String)? partial}) async {
    _hook();
    onPartial = partial;
    try {
      final m = await _c.invokeMethod<Map>('listen');
      onPartial = null;
      final t = '${m?['text'] ?? ''}'.trim();
      return t.isEmpty ? null : t;
    } catch (_) {
      onPartial = null;
      return null;
    }
  }

  static Future<void> stopListen() async {
    try {
      await _c.invokeMethod('stopListen');
    } catch (_) {}
  }

  /// लिंक खोलें (WhatsApp, डायल…) — पॉपअप से भी
  static Future<bool> view(String u, {String? action}) async {
    try {
      return await _c.invokeMethod<bool>('view', {'u': u, if (action != null) 'a': action}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map> keepAlive() async {
    try {
      return await _c.invokeMethod<Map>('keepAlive') ?? {};
    } catch (_) {
      return {};
    }
  }

  static Future<bool> openSetting(String w) async {
    try {
      return await _c.invokeMethod<bool>('openSetting', {'w': w}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> saveImage(Uint8List b, String name) async {
    try {
      return await _c.invokeMethod<bool>('saveImage', {'b': b, 'n': name}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static void hook() => _hook();

  /// पॉपअप से बोलो खोलकर याद भेजें
  static Future<void> openRem(String k) async {
    try {
      await _c.invokeMethod('openRem', {'k': k});
    } catch (_) {}
  }

  static Future<String?> takeLaunch() async {
    _hook();
    try {
      return await _c.invokeMethod<String>('takeLaunch');
    } catch (_) {
      return null;
    }
  }

  static Future<List<String>> waApps() async {
    try {
      return [for (final x in (await _c.invokeMethod<List>('waApps') ?? [])) '$x'];
    } catch (_) {
      return [];
    }
  }

  /// सीधे ग्राहक की WhatsApp चैट — फ़ाइलें + संदेश लगे हुए (भेजें आप दबाएँ)
  /// लौटाता है "ok:N" (N फ़ाइलें लगीं) या "err:कारण"
  static Future<String> shareWa(String phone, String text, List<String> paths, {String pkg = 'com.whatsapp'}) async {
    try {
      return await _c.invokeMethod<String>('shareWa', {'phone': phone, 'text': text, 'paths': paths, 'pkg': pkg}) ?? 'err:null';
    } catch (e) {
      return 'err:$e';
    }
  }

  static Future<void> tts(String t) async {
    try {
      await _c.invokeMethod('tts', {'t': t});
    } catch (_) {}
  }

  static Future<void> ttsStop() async {
    try {
      await _c.invokeMethod('ttsStop');
    } catch (_) {}
  }

  /// लिखे से आवाज़ की फ़ाइल (wav) → रास्ता, या null
  static Future<String?> ttsFile(String t, String path) async {
    try {
      return await _c.invokeMethod<String>('ttsFile', {'t': t, 'p': path});
    } catch (_) {
      return null;
    }
  }

  /// संपर्क चुनें → (नाम, नंबर)
  static Future<(String, String)?> pickContact() async {
    try {
      final m = await _c.invokeMethod<Map>('pickContact');
      if (m == null) return null;
      return ('${m['name'] ?? ''}', '${m['phone'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''));
    } catch (_) {
      return null;
    }
  }

  static Future<Object?> addTile() async {
    try {
      return await _c.invokeMethod('addTile');
    } catch (_) {
      return false;
    }
  }
}
