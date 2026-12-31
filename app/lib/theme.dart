import 'package:flutter/material.dart';

/// बोलो का ब्लैक-गोल्ड रंग
class B {
  static const ink = Color(0xFF0B0A08);
  static const panel = Color(0xFF16130E);
  static const panel2 = Color(0xFF1F1A12);
  static const line = Color(0xFF3A3020);
  static const gold = Color(0xFFD6B25E);
  static const gold2 = Color(0xFFF0D999);
  static const goldDeep = Color(0xFFB8862B);
  static const dim = Color(0xFF9A8A66);
  static const ok = Color(0xFF3FBF7F);
  static const due = Color(0xFFE5534B);
  static const txt = Color(0xFFF3EAD6);
  static const onGold = Color(0xFF2A1E05);
  static const cream = Color(0xFFFBF6EA);

  static const goldGrad = LinearGradient(colors: [gold, gold2]);
}

ThemeData boloTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: B.ink,
    colorScheme: base.colorScheme.copyWith(primary: B.gold, secondary: B.gold2, surface: B.panel),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: B.panel2,
      contentTextStyle: TextStyle(color: B.txt, fontSize: 15),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: B.panel2,
      labelStyle: const TextStyle(color: B.dim),
      hintStyle: const TextStyle(color: B.dim),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: B.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: B.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: B.gold, width: 1.5)),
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
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          child: Center(
            child: Text(text,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: dark ? B.gold2 : B.onGold)),
          ),
        ),
      ),
    );
  }
}
