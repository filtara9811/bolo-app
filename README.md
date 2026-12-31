# बोलो

हर ऐप के ऊपर तैरती पट्टी, और छोटे काम के ऐप — Powered by Filipra Private Limited

- `app/` — Flutter ऐप (Android)
  - `lib/main.dart` — ऐप + पट्टी का अलग इंजन (`overlayMain`)
  - `lib/patti.dart` — तैरती पट्टी: टैप = बोलो पैनल (QR, मेरे ऐप), दबाकर रखें = रानी
  - `lib/home.dart` — होम (मेरे ऐप का गोला), ऐप दुकान, प्रोफ़ाइल
  - `lib/qr.dart` — ऐप 1: UPI QR (रकम फ़िक्स)
  - `lib/data.dart` — 50 ऐप की लिस्ट; एडमिन पैनल में चालू ऐप सर्वर (`bolo_apps`) से
- `.github/workflows/build.yml` — हर push पर नई APK (Releases → `bolo.apk`)
- सर्वर: साझा Supabase प्रोजेक्ट, सिर्फ़ `bolo_` टेबल

## APK कहाँ मिलेगी
हमेशा एक ही लिंक: https://github.com/filtara9811/bolo-app/releases/download/bolo-latest/bolo.apk

`signing/test-debug.keystore` सिर्फ़ टेस्ट APK के लिए है (हर बिल्ड एक ही की से, ताकि पुरानी के ऊपर इंस्टॉल हो)।
Play Store की असली की कभी रिपो में नहीं — सिर्फ़ GitHub Secrets में।
