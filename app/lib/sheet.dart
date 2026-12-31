import 'package:flutter/material.dart';
import 'theme.dart';

/// नियम: खाते की पहली स्क्रीन के बाद हर स्क्रीन नीचे से शीट में खुलेगी, कोने में ✕
Future<T?> openSheet<T>(BuildContext context, Widget child, {double h = 0.94}) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: h,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: Container(
            color: B.ink,
            child: Column(children: [
              Container(
                width: double.infinity,
                color: B.ink,
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                alignment: Alignment.center,
                child: Container(width: 42, height: 4.5, decoration: BoxDecoration(color: B.line, borderRadius: BorderRadius.circular(3))),
              ),
              Expanded(child: child),
            ]),
          ),
        ),
      ),
    );

/// कोने का ✕ बटन — दबाते ही शीट नीचे चली जाए
Widget closeX(BuildContext context, {VoidCallback? onTap}) => Padding(
      padding: const EdgeInsets.only(right: 8, left: 2),
      child: InkWell(
        onTap: onTap ?? () => Navigator.maybePop(context),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: B.panel2, shape: BoxShape.circle, border: Border.all(color: B.line)),
          child: Icon(Icons.close_rounded, size: 20, color: B.txt),
        ),
      ),
    );
