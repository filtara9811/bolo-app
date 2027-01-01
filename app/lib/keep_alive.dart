import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'native.dart';
import 'patti_ctl.dart';
import 'theme.dart';
import 'wallet.dart';

/// "बोलो को चालू रखें" — फ़ोन की सेटिंग जो याद / पैसे की आवाज़ / पट्टी को रोक देती हैं
class KeepAliveScreen extends StatefulWidget {
  const KeepAliveScreen({super.key});
  @override
  State<KeepAliveScreen> createState() => _KeepAliveScreenState();
}

class _KeepAliveScreenState extends State<KeepAliveScreen> with WidgetsBindingObserver {
  bool battery = false, exact = false, notif = false, listen = false, overlay = false, mic = false;
  String brand = '';
  bool ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final m = await Native.keepAlive();
    final w = await Wallet.load();
    final ov = await Patti.ok();
    final st = SpeechToText();
    final hasMic = await st.hasPermission;
    final nOk = await Native.notifOk();
    if (!mounted) return;
    setState(() {
      battery = m['battery'] == true;
      exact = m['exact'] == true;
      brand = '${m['brand'] ?? ''}';
      listen = w.listenOn;
      overlay = ov;
      mic = hasMic;
      notif = nOk;
      ready = true;
    });
  }

  String get _brandTip => switch (brand) {
        'xiaomi' || 'redmi' || 'poco' => 'Xiaomi/Redmi: "Autostart" चालू करें, फिर बैटरी में "No restrictions" चुनें।',
        'vivo' || 'iqoo' => 'Vivo: "Background power consumption" में बोलो को "Allow" करें और Autostart चालू करें।',
        'oppo' || 'realme' || 'oneplus' => 'Oppo/Realme: "Auto launch" चालू करें और बैटरी में "Allow background activity"।',
        'samsung' => 'Samsung: बैटरी में बोलो को "Unrestricted" करें, और "Sleeping apps" से हटाएँ।',
        _ => 'अपने फ़ोन की सेटिंग में बोलो के लिए "Autostart" या "Background" की अनुमति दें।',
      };

  @override
  Widget build(BuildContext context) {
    final items = [
      ('माइक', 'बोलकर लिखना — पॉपअप में भी', mic, Icons.mic_none_rounded, () async {
        await SpeechToText().initialize();
        _check();
      }),
      ('बैटरी की पाबंदी हटाएँ', 'फ़ोन बोलो को बंद न करे', battery, Icons.battery_charging_full_rounded, () => Native.openSetting('battery')),
      ('समय पर याद', 'याद ठीक उसी मिनट पर आए', exact, Icons.alarm_on_rounded, () => Native.openSetting('exact')),
      ('पैसे आने की आवाज़', 'UPI सूचना पढ़ने की अनुमति', listen, Icons.record_voice_over_outlined, () async {
        try {
          await const AndroidIntent(action: 'android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS').launch();
        } catch (_) {}
      }),
      ('तैरती पट्टी', 'हर ऐप के ऊपर दिखने की अनुमति', overlay, Icons.picture_in_picture_alt_outlined, () async {
        await Patti.ask();
        _check();
      }),
      ('सूचना दिखाना', 'याद और भुगतान की सूचना', notif, Icons.notifications_active_outlined, () async {
        try {
          await const AndroidIntent(action: 'android.settings.APP_NOTIFICATION_SETTINGS', arguments: {'android.provider.extra.APP_PACKAGE': 'com.filipra.bolo'}).launch();
        } catch (_) {
          await Native.openSetting('app');
        }
      }),
    ];
    final done = items.where((i) => i.$3).length;
    return Scaffold(
      appBar: AppBar(backgroundColor: B.ink, title: Text('बोलो को चालू रखें', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700))),
      body: !ready
          ? const SizedBox()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: B.goldDeep)),
                child: Row(children: [
                  SizedBox(
                    width: 54,
                    height: 54,
                    child: Stack(alignment: Alignment.center, children: [
                      CircularProgressIndicator(value: done / items.length, strokeWidth: 5, color: B.gold, backgroundColor: B.line),
                      Text('$done/${items.length}', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      done == items.length ? 'सब ठीक है ✓\nबोलो हर समय चालू रहेगा।' : 'कुछ सेटिंग बाकी हैं।\nहर लाइन पर टैप करें, अनुमति दें, फिर वापस आएँ।',
                      style: TextStyle(color: B.txt, height: 1.5),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              for (final i in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: i.$3 ? B.line : B.goldDeep)),
                  child: ListTile(
                    onTap: i.$5,
                    leading: Icon(i.$4, color: i.$3 ? B.ok : B.gold2),
                    title: Text(i.$1, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700)),
                    subtitle: Text(i.$2, style: TextStyle(color: B.dim, fontSize: 12)),
                    trailing: i.$3
                        ? Icon(Icons.check_circle_rounded, color: B.ok)
                        : Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(gradient: B.goldGrad, borderRadius: BorderRadius.circular(10)),
                            child: Text('चालू करें', style: TextStyle(color: B.onGold, fontWeight: FontWeight.w800, fontSize: 12)),
                          ),
                  ),
                ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: B.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: B.line)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.phone_android_rounded, color: B.gold2, size: 20),
                    const SizedBox(width: 8),
                    Text('आपके फ़ोन के लिए (${brand.isEmpty ? 'Android' : brand})', style: TextStyle(color: B.gold2, fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 8),
                  Text(_brandTip, style: TextStyle(color: B.txt, height: 1.5)),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Native.openSetting('autostart'),
                      style: OutlinedButton.styleFrom(foregroundColor: B.gold2, side: BorderSide(color: B.goldDeep), padding: const EdgeInsets.symmetric(vertical: 12)),
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Autostart / बैकग्राउंड सेटिंग खोलें'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('"Recent apps" में बोलो पर 🔒 ताला भी लगा दें — तब फ़ोन उसे साफ़ नहीं करेगा।', style: TextStyle(color: B.dim, fontSize: 12, height: 1.4)),
                ]),
              ),
            ]),
    );
  }
}
