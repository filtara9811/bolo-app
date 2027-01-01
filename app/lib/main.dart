import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data.dart';
import 'home.dart';
import 'lock.dart';
import 'native.dart';
import 'wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'patti.dart';
import 'patti_ctl.dart';
import 'theme.dart';
import 'khata_data.dart';
import 'cloud_backup.dart';
import 'khata_more.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.i.load();
  final p = await SharedPreferences.getInstance();
  ThemeCtl.apply(p.getString('themeMode') ?? 'dark');
  final offer = await shouldOfferRestore();
  runApp(BoloApp(offer: offer));
  if (!offer) Cloud.autoIfDue();
  // सूचना से "WhatsApp पर भेजें" (फ़ाइलों वाली याद)
  Native.onLaunch = (k) => sendFromLaunch(navKey.currentContext, k);
  Native.hook();
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final k = await Native.takeLaunch();
    if (k != null && k.isNotEmpty) sendFromLaunch(navKey.currentContext, k);
  });
  _refreshLock();
  WidgetsBinding.instance.addPostFrameCallback((_) => saveScreen());
  Khata.load().then((k) => k.syncReminders()); // फ़ोन रीस्टार्ट के बाद भी याद फिर से तय
}

final navKey = GlobalKey<NavigatorState>();

class BoloApp extends StatelessWidget {
  final bool offer;
  const BoloApp({super.key, this.offer = false});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: ThemeCtl.mode,
      builder: (_, m, __) {
        SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: B.dark ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: B.ink,
          systemNavigationBarIconBrightness: B.dark ? Brightness.light : Brightness.dark,
        ));
        return MaterialApp(
          key: ValueKey('$m${B.dark}'),
          navigatorKey: navKey,
          title: 'बोलो',
          debugShowCheckedModeBanner: false,
          theme: boloTheme(),
          home: offer ? const _Gate() : HomeShell(),
        );
      },
    );
  }
}

/// पहली बार: पुराना हिसाब वापस लाने का मौका
class _Gate extends StatefulWidget {
  const _Gate();
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  bool done = false;
  @override
  Widget build(BuildContext context) => done ? HomeShell() : RestoreOffer(onDone: () => setState(() => done = true));
}

/// तैरती पट्टी का अलग इंजन (flutter_overlay_window इसे चलाता है)
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(PattiApp());
}

/// लॉक स्क्रीन QR (LockQrActivity इसे चलाती है)
@pragma('vm:entry-point')
void lockMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(LockQrApp());
}

/// लॉक स्क्रीन वाली सूचना ताज़ा रखें (दुकान का नाम बदले तो भी)
Future<void> _refreshLock() async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getBool('lockQr') ?? false) {
      final w = await Wallet.load();
      await Native.lockNotify(true, w.cur?.name.isNotEmpty == true ? w.cur!.name : 'बोलो');
    }
  } catch (_) {}
}
