import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'data.dart';
import 'home.dart';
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
