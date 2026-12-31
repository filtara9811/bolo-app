import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

/// हिसाब लॉक — 4 अंक का कोड (प्रोफ़ाइल से चालू/बंद)
class Pin {
  static Future<bool> isOn() async {
    final p = await SharedPreferences.getInstance();
    return (p.getBool('pinOn') ?? false) && (p.getString('pinCode') ?? '').length == 4;
  }

  /// नया कोड बनाएँ (दो बार डालकर पक्का)। सफल हुआ तो true
  static Future<bool> create(BuildContext context) async {
    final a = await _pad(context, 'नया 4 अंक का कोड बनाएँ', 'इसे याद रखें — हिसाब बदलने या हटाने में लगेगा');
    if (a == null || !context.mounted) return false;
    final b = await _pad(context, 'वही कोड दोबारा डालें', 'पक्का करने के लिए');
    if (b == null) return false;
    if (a != b) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('दोनों कोड अलग थे — दोबारा बनाएँ')));
      return false;
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('pinCode', a);
    await p.setBool('pinOn', true);
    return true;
  }

  static Future<void> turnOff(BuildContext context) async {
    if (!await ask(context, why: 'हिसाब लॉक बंद करने के लिए')) return;
    final p = await SharedPreferences.getInstance();
    await p.setBool('pinOn', false);
  }

  /// कोड पूछें — लॉक बंद हो तो सीधे true
  static Future<bool> ask(BuildContext context, {String why = 'हिसाब बदलने के लिए'}) async {
    if (!await isOn()) return true;
    final p = await SharedPreferences.getInstance();
    final code = p.getString('pinCode') ?? '';
    for (int i = 0; i < 3; i++) {
      if (!context.mounted) return false;
      final v = await _pad(context, i == 0 ? '4 अंक का कोड डालें' : 'ग़लत कोड — दोबारा डालें', why);
      if (v == null) return false;
      if (v == code) return true;
    }
    return false;
  }

  static Future<String?> _pad(BuildContext context, String title, String sub) {
    var buf = '';
    return showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        Widget key(String k) => Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    set(() {
                      if (k == '⌫') {
                        if (buf.isNotEmpty) buf = buf.substring(0, buf.length - 1);
                      } else if (buf.length < 4) {
                        buf += k;
                      }
                    });
                    if (buf.length == 4) Future.delayed(const Duration(milliseconds: 150), () => Navigator.pop(c, buf));
                  },
                  child: Container(
                    height: 50,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: B.panel2, borderRadius: BorderRadius.circular(12)),
                    child: k == '⌫'
                        ? Icon(Icons.backspace_outlined, color: B.txt, size: 20)
                        : Text(k, style: TextStyle(color: B.txt, fontSize: 20, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            );
        return AlertDialog(
          backgroundColor: B.panel,
          contentPadding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
          content: SizedBox(
            width: 280,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.lock_outline_rounded, color: B.gold2, size: 30),
              const SizedBox(height: 6),
              Text(title, textAlign: TextAlign.center, style: TextStyle(color: B.txt, fontWeight: FontWeight.w700, fontSize: 16)),
              Text(sub, textAlign: TextAlign.center, style: TextStyle(color: B.dim, fontSize: 12)),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (int i = 0; i < 4; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    width: 42,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: i < buf.length ? B.gold : B.line, width: 1.5),
                    ),
                    child: Text(i < buf.length ? '•' : '', style: TextStyle(color: B.gold2, fontSize: 26)),
                  ),
              ]),
              const SizedBox(height: 14),
              Row(children: [key('1'), key('2'), key('3')]),
              Row(children: [key('4'), key('5'), key('6')]),
              Row(children: [key('7'), key('8'), key('9')]),
              Row(children: [const Expanded(child: SizedBox()), key('0'), key('⌫')]),
              TextButton(onPressed: () => Navigator.pop(c), child: Text('रद्द करें', style: TextStyle(color: B.dim))),
            ]),
          ),
        );
      }),
    );
  }
}
