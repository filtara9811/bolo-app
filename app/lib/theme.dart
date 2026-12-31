import 'package:flutter/material.dart';

/// बोलो के रंग — डार्क (काला-सुनहरा) और लाइट (क्रीम-सुनहरा)
class B {
  static bool dark = true;
  static Color _c(int d, int l) => Color(dark ? d : l);
  static Color get ink => _c(0xFF0B0A08, 0xFFFBF6EA);
  static Color get panel => _c(0xFF16130E, 0xFFFFFFFF);
  static Color get panel2 => _c(0xFF1F1A12, 0xFFF3ECDC);
  static Color get line => _c(0xFF3A3020, 0xFFE5DAC2);
  static Color get gold => _c(0xFFD6B25E, 0xFFB8862B);
  static Color get gold2 => _c(0xFFF0D999, 0xFF8A6A22);
  static Color get goldDeep => _c(0xFFB8862B, 0xFFB8862B);
  static Color get dim => _c(0xFF9A8A66, 0xFF8A7B5C);
  static Color get ok => _c(0xFF3FBF7F, 0xFF2F8A4F);
  static Color get due => _c(0xFFE5534B, 0xFFC0392B);
  static Color get txt => _c(0xFFF3EAD6, 0xFF1D1609);
  static const onGold = Color(0xFF2A1E05);
  static const cream = Color(0xFFFBF6EA);

  static const goldGrad = LinearGradient(colors: [Color(0xFFD6B25E), Color(0xFFF0D999)]);
}

/// मोड: dark | light | system
class ThemeCtl {
  static final mode = ValueNotifier<String>('dark');
  static void apply(String m, [Brightness? sys]) {
    final b = sys ?? WidgetsBinding.instance.platformDispatcher.platformBrightness;
    B.dark = m == 'system' ? b == Brightness.dark : m != 'light';
    mode.value = m;
  }
}

ThemeData boloTheme() {
  final base = ThemeData(brightness: B.dark ? Brightness.dark : Brightness.light, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: B.ink,
    colorScheme: base.colorScheme.copyWith(primary: B.gold, secondary: B.gold2, surface: B.panel, onSurface: B.txt),
    appBarTheme: AppBarTheme(backgroundColor: B.ink, foregroundColor: B.gold2, iconTheme: IconThemeData(color: B.gold2)),
    dialogTheme: DialogThemeData(backgroundColor: B.panel),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: B.panel),
    popupMenuTheme: PopupMenuThemeData(color: B.panel2),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: B.panel2,
      contentTextStyle: TextStyle(color: B.txt, fontSize: 15),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: B.panel2,
      labelStyle: TextStyle(color: B.dim),
      hintStyle: TextStyle(color: B.dim),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: B.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: B.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: B.gold, width: 1.5)),
    ),
  );
}

/// दो बिंदु वाला लोगो
class BoloLogo extends StatelessWidget {
  final double size;
  const BoloLogo({super.key, this.size = 40});
  @override
  Widget build(BuildContext context) {
    final d = size * 0.34;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: B.panel2,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: B.line),
      ),
      child: Stack(children: [
        Positioned(left: size * 0.2, top: (size - d) / 2, child: _dot(d, B.goldDeep)),
        Positioned(left: size * 0.2 + d * 0.62, top: (size - d) / 2, child: _dot(d, B.gold2.withValues(alpha: 0.92))),
      ]),
    );
  }

  Widget _dot(double d, Color c) => Container(width: d, height: d, decoration: BoxDecoration(color: c, shape: BoxShape.circle));
}

/// सुनहरा मुख्य बटन
class GoldButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool dark;
  const GoldButton(this.text, {super.key, this.onTap, this.dark = false});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            gradient: dark ? null : B.goldGrad,
            color: dark ? B.panel2 : null,
            borderRadius: BorderRadius.circular(16),
            border: dark ? Border.all(color: B.line) : null,
          ),
          padding: EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          child: Center(
            child: Text(text,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: dark ? B.gold2 : B.onGold)),
          ),
        ),
      ),
    );
  }
}
