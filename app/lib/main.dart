import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data.dart';
import 'home.dart';
import 'lock.dart';
import 'native.dart';
import 'wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'patti.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF100E0A),
  ));
  await Store.i.load();
  runApp(const BoloApp());
  _refreshLock();
}

class BoloApp extends StatelessWidget {
  const BoloApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'बोलो',
      debugShowCheckedModeBanner: false,
      theme: boloTheme(),
      home: const HomeShell(),
    );
  }
}

/// तैरती पट्टी का अलग इंजन (flutter_overlay_window इसे चलाता है)
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PattiApp());
}

/// लॉक स्क्रीन QR (LockQrActivity इसे चलाती है)
@pragma('vm:entry-point')
void lockMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LockQrApp());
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
