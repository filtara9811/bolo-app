import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// खाते की भाषा: हिंदी / English
class Lang {
  static final en = ValueNotifier<bool>(false);
  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    en.value = p.getBool('khataEn') ?? false;
  }

  static Future<void> set(bool v) async {
    en.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('khataEn', v);
  }
}

/// हिंदी या English — जो चुना हो
String L(String hi, String en) => Lang.en.value ? en : hi;
