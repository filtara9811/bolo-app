import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart' show IconData, Icons;

/// एक छोटा ऐप
class AppItem {
  final String id, name, icon, cat;
  final int price;
  final bool ai;
  final String desc;
  const AppItem(this.id, this.name, this.icon, this.cat, this.price, this.ai, this.desc);
}

/// सर्वर (साझा Supabase प्रोजेक्ट, सिर्फ़ bolo_ टेबल)
const kSupaUrl = 'https://goyvhgpfxjpxkytpeigr.supabase.co';
const kSupaAnon =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImdveXZoZ3BmeGpweGt5dHBlaWdyIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTI2MDU4NzMsImV4cCI6MjEwODE4MTg3M30.5IYnhNkUtzjr8IvPoKezo-qnU1cLbXLbND9Kh6wOcmg';

/// जिन ऐप का पूरा काम अभी बना है
const kReady = {'qr', 'udhar', 'vcard', 'bill'};

/// बोलो v1 के 10 ऐप (एडमिन पैनल से बदलेंगे)
const kStarter = ['qr', 'read', 'speak', 'snip', 'bill', 'udhar', 'remind', 'med', 'emi', 'naap'];

const kApps = <AppItem>[
  AppItem('qr', 'UPI QR', '🔳', 'दुकानदार', 0, false, 'UPI ID और रकम डालो, तुरंत QR'),
  AppItem('read', 'पढ़कर सुनाओ', '🔊', 'रोज़मर्रा', 19, false, 'स्क्रीन का टेक्स्ट बोलकर सुनाए'),
  AppItem('speak', 'बोलकर लिखो', '🎙️', 'रोज़मर्रा', 29, false, 'बोलो और किसी भी ऐप में लिखा जाए'),
  AppItem('tr', 'बोलो-अनुवाद', '🔁', 'AI', 39, true, 'हिंदी बोलो, अंग्रेज़ी में भेजो'),
  AppItem('sum', 'स्क्रीन का सार', '📝', 'AI', 29, true, 'लंबा टेक्स्ट 3 लाइन में, हिंदी में'),
  AppItem('reply2', '2 जवाब लिखो', '✍️', 'AI', 39, true, 'बोलो क्या कहना है, हिंदी और English जवाब'),
  AppItem('easy', 'आसान भाषा', '🧠', 'AI', 19, true, 'कठिन नोटिस आसान हिंदी में'),
  AppItem('vnote', 'वॉइस नोट → लिखा', '🎧', 'AI', 29, true, 'वॉइस नोट पढ़कर लिख दे'),
  AppItem('ocr', 'फ़ोटो से टेक्स्ट', '🔍', 'AI', 19, true, 'फ़ोटो का टेक्स्ट कॉपी करो'),
  AppItem('polite', 'विनम्र जवाब', '🙏', 'AI', 29, true, 'गुस्से वाले मैसेज का नरम जवाब'),
  AppItem('mail', 'बोलकर ईमेल', '📧', 'AI', 29, true, 'बोलो, पूरा ईमेल तैयार'),
  AppItem('link', 'लिंक का सार', '🔗', 'AI', 19, true, 'किसी भी ख़बर का हिंदी सार'),
  AppItem('snip', 'मेरे जवाब', '📌', 'दुकानदार', 19, false, 'रेट, पता, UPI — एक टैप में'),
  AppItem('assets', 'मेरा सामान', '📦', 'दुकानदार', 29, false, 'प्रोडक्ट फ़ोटो एक टैप में भेजो'),
  AppItem('bill', 'बिल बनाओ', '🧾', 'दुकानदार', 29, true, 'बोलकर बिल · उधार अपने आप खाते में'),
  AppItem('parchi', 'पर्ची → ऑर्डर', '📋', 'AI', 39, true, 'हाथ की पर्ची से ऑर्डर लिस्ट'),
  AppItem('poster', 'प्रोडक्ट पोस्टर', '🖼️', 'AI', 29, true, 'फ़ोटो से दाम वाला पोस्टर'),
  AppItem('udhar', 'उधार खाता', '📒', 'दुकानदार', 19, false, 'किसका कितना बाकी'),
  AppItem('remind', 'पेमेंट रिमाइंडर', '⏰', 'दुकानदार', 19, false, 'बकाया वालों को विनम्र मैसेज'),
  AppItem('gst', 'GST / मार्जिन', '🧮', 'दुकानदार', 0, false, 'हिसाब एक स्क्रीन पर'),
  AppItem('stock', 'बोलकर स्टॉक', '📦', 'AI', 29, true, 'बोलो, स्टॉक लिस्ट बने'),
  AppItem('rate', 'रेट कार्ड', '💰', 'दुकानदार', 19, false, 'सुंदर रेट लिस्ट फ़ोटो'),
  AppItem('vcard', 'कार्ड होल्डर', '🪪', 'दुकानदार', 19, true, 'फ़ोटो से विज़िटिंग कार्ड, बिल बुक, बोर्ड पढ़ें'),
  AppItem('wachat', 'बिना सेव चैट', '💬', 'WhatsApp', 0, false, 'नंबर डालो, सीधी चैट'),
  AppItem('walink', 'WhatsApp लिंक', '🔗', 'WhatsApp', 0, false, 'दुकान का चैट लिंक और QR'),
  AppItem('gsum', 'ग्रुप चैट सार', '👥', 'AI', 29, true, 'ग्रुप की ज़रूरी बातें'),
  AppItem('wish', 'नाम वाली बधाई', '🎉', 'AI', 19, true, 'त्योहार की बधाई नाम के साथ'),
  AppItem('notice', 'नोटिस मेकर', '📢', 'WhatsApp', 19, false, 'सोसाइटी/ग्रुप नोटिस'),
  AppItem('tmpl', 'मैसेज टेम्पलेट', '🗂️', 'WhatsApp', 19, false, 'तैयार मैसेज, नाम भरकर'),
  AppItem('shot', 'स्क्रीनशॉट', '📸', 'टूल', 0, false, 'हिस्सा चुनकर स्क्रीनशॉट'),
  AppItem('rec', 'स्क्रीन रिकॉर्ड', '⏺️', 'टूल', 19, false, 'रिकॉर्ड करके सीधा भेजो'),
  AppItem('home', 'होमवर्क समझाओ', '📚', 'पढ़ाई', 29, true, 'सवाल की फ़ोटो, आसान हल'),
  AppItem('med', 'दवाई रिमाइंडर', '💊', 'रोज़मर्रा', 0, false, 'दवा का समय याद'),
  AppItem('kharch', 'घर खर्च', '🏠', 'AI', 19, true, 'बोलकर खर्च लिखो'),
  AppItem('emi', 'बिल / EMI याद', '📅', 'रोज़मर्रा', 0, false, 'किराया, बिजली, EMI'),
  AppItem('scan', 'डॉक्यूमेंट स्कैन', '📄', 'टूल', 19, false, 'फ़ोटो से साफ़ PDF'),
  AppItem('pass', 'पासपोर्ट फ़ोटो', '🧑', 'टूल', 19, false, 'फ़ॉर्म के साइज़ की फ़ोटो'),
  AppItem('form', 'फ़ॉर्म सहायक', '🗒️', 'AI', 29, true, 'फ़ॉर्म में क्या भरना है'),
  AppItem('naap', 'नाप कन्वर्टर', '📏', 'रोज़मर्रा', 0, false, 'गज, बीघा, फ़ुट'),
  AppItem('doodh', 'दूध / टिफ़िन', '🥛', 'रोज़मर्रा', 19, false, 'रोज़ टिक, महीने का बिल'),
  AppItem('reel', 'रील स्क्रिप्ट', '🎬', 'AI', 29, true, '30 सेकंड की रील की लाइनें'),
  AppItem('cap', 'कैप्शन-हैशटैग', '#️⃣', 'AI', 19, true, 'Instagram कैप्शन'),
  AppItem('subs', 'सबटाइटल', '💬', 'AI', 39, true, 'वीडियो पर हिंदी सबटाइटल'),
  AppItem('nameai', 'नाम-स्लोगन', '✨', 'AI', 19, true, 'दुकान के नाम के सुझाव'),
  AppItem('bio', 'बायोडाटा', '👔', 'AI', 29, true, 'बोलो, बायोडाटा PDF'),
  AppItem('invite', 'निमंत्रण कार्ड', '💌', 'सोशल', 19, false, 'शादी, जन्मदिन के कार्ड'),
  AppItem('meet', 'मीटिंग नोट्स', '🗣️', 'AI', 39, true, 'रिकॉर्ड से नोट्स और काम'),
  AppItem('pdf', 'PDF से पूछो', '📚', 'AI', 39, true, 'PDF से हिंदी में सवाल'),
  AppItem('todo', 'बोलकर टू-डू', '✅', 'AI', 19, true, 'बोलो, रिमाइंडर बने'),
  AppItem('share', 'तुरंत शेयर', '📤', 'टूल', 0, false, 'फ़ाइल एक टैप में भेजो'),];

AppItem? appById(String id) {
  for (final a in kApps) {
    if (a.id == id) return a;
  }
  return null;
}

class Store {
  static final i = Store._();
  Store._();

  Set<String> owned = {};
  Set<String> active = kStarter.toSet();
  bool patti = false;
  String plan = 'FREE';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    owned = (p.getStringList('owned') ?? kStarter).toSet();
    // नया तैयार ऐप — एक बार अपने आप जोड़ें
    if (!(p.getBool('got_vcard') ?? false)) {
      owned.add('vcard');
      await p.setStringList('owned', owned.toList());
      await p.setBool('got_vcard', true);
    }
    if (!active.contains('vcard')) active.add('vcard');
    patti = p.getBool('patti') ?? false;
    final a = p.getStringList('active');
    if (a != null && a.isNotEmpty) active = {...a, 'vcard'};
  }

  Future<void> add(String id) async {
    owned.add(id);
    final p = await SharedPreferences.getInstance();
    await p.setStringList('owned', owned.toList());
    await _syncPatti(p);
  }

  Future<void> setPatti(bool v) async {
    patti = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('patti', v);
  }

  /// पट्टी (अलग इंजन) इन्हें पढ़ती है
  Future<void> _syncPatti(SharedPreferences p) async {
    await p.setStringList('owned', owned.toList());
  }

  /// एडमिन पैनल में जो ऐप चालू हैं, वो सर्वर से
  Future<void> fetchActive() async {
    try {
      final r = await http.get(
        Uri.parse('$kSupaUrl/rest/v1/bolo_apps?select=id&is_active=eq.true'),
        headers: {'apikey': kSupaAnon, 'Authorization': 'Bearer $kSupaAnon'},
      ).timeout(Duration(seconds: 6));
      if (r.statusCode != 200) return;
      final L = (jsonDecode(r.body) as List).map((e) => '${e['id']}').toSet();
      if (L.isEmpty) return;
      active = {...L, ...kReady};
      final p = await SharedPreferences.getInstance();
      await p.setStringList('active', L.toList());
    } catch (_) {}
  }
}

/// हर ऐप का सादा प्रोफ़ेशनल आइकन (इमोजी की जगह)
const Map<String, IconData> _icons = {
  'qr': Icons.qr_code_2_rounded,
  'read': Icons.volume_up_outlined,
  'speak': Icons.mic_none_rounded,
  'tr': Icons.translate_rounded,
  'sum': Icons.short_text_rounded,
  'reply2': Icons.forum_outlined,
  'easy': Icons.lightbulb_outline_rounded,
  'vnote': Icons.headphones_outlined,
  'ocr': Icons.document_scanner_outlined,
  'polite': Icons.handshake_outlined,
  'mail': Icons.mail_outline_rounded,
  'link': Icons.link_rounded,
  'snip': Icons.push_pin_outlined,
  'assets': Icons.inventory_2_outlined,
  'bill': Icons.receipt_long_outlined,
  'parchi': Icons.list_alt_rounded,
  'poster': Icons.image_outlined,
  'udhar': Icons.menu_book_outlined,
  'remind': Icons.alarm_rounded,
  'gst': Icons.calculate_outlined,
  'stock': Icons.warehouse_outlined,
  'rate': Icons.sell_outlined,
  'vcard': Icons.badge_outlined,
  'wachat': Icons.chat_outlined,
  'walink': Icons.add_link_rounded,
  'gsum': Icons.groups_outlined,
  'wish': Icons.celebration_outlined,
  'notice': Icons.campaign_outlined,
  'tmpl': Icons.text_snippet_outlined,
  'shot': Icons.screenshot_outlined,
  'rec': Icons.radio_button_checked_rounded,
  'home': Icons.school_outlined,
  'med': Icons.medication_outlined,
  'kharch': Icons.account_balance_wallet_outlined,
  'emi': Icons.event_outlined,
  'scan': Icons.picture_as_pdf_outlined,
  'pass': Icons.portrait_outlined,
  'form': Icons.assignment_outlined,
  'naap': Icons.straighten_rounded,
  'doodh': Icons.local_drink_outlined,
  'reel': Icons.movie_creation_outlined,
  'cap': Icons.tag_rounded,
  'subs': Icons.subtitles_outlined,
  'nameai': Icons.auto_awesome_outlined,
  'bio': Icons.work_outline_rounded,
  'invite': Icons.card_giftcard_outlined,
  'meet': Icons.record_voice_over_outlined,
  'pdf': Icons.quiz_outlined,
  'todo': Icons.task_alt_rounded,
  'share': Icons.ios_share_rounded,
};
IconData iconOf(String id) => _icons[id] ?? Icons.apps_rounded;
