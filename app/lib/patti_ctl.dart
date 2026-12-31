import 'dart:ui' as ui;
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// पट्टी के माप (dp में)। resizeOverlay dp लेता है, showOverlay px (इसलिए density से गुणा)।
const kAppId = 'com.filipra.bolo';
const kActivity = 'com.filipra.bolo.MainActivity';
const kSmallW = 56, kSmallH = 72; // किनारे की पट्टी (नारंगी पट्टी जितनी)
const kPanelW = 262; // पॉपअप, पट्टी के बगल में
const kOpenW = kPanelW + kSmallW, kOpenH = 500; // टैप = पॉपअप + पट्टी
const kRaniW = kPanelW + kSmallW, kRaniH = 470; // दबाकर रखें = रानी + पट्टी

class Patti {
  static Future<bool> ok() async {
    try {
      return await FlutterOverlayWindow.isPermissionGranted();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ask() async {
    try {
      return await FlutterOverlayWindow.requestPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> show() async {
    try {
      if (!await ok()) return;
      if (await FlutterOverlayWindow.isActive()) return;
      final p = await SharedPreferences.getInstance();
      final views = ui.PlatformDispatcher.instance.views;
      final dpr = views.isNotEmpty ? views.first.devicePixelRatio : (p.getDouble('dpr') ?? 2.75);
      await p.setDouble('dpr', dpr);
      await FlutterOverlayWindow.showOverlay(
        width: (kSmallW * dpr).round(),
        height: (kSmallH * dpr).round(),
        alignment: OverlayAlignment.centerRight,
        enableDrag: true,
        positionGravity: PositionGravity.none,
        flag: OverlayFlag.defaultFlag,
        startPosition: OverlayPosition(0, p.getDouble('ovY') ?? 0),
        overlayTitle: 'बोलो',
        overlayContent: 'पट्टी चालू है — टैप करें बोलो खोलने के लिए',
      );
    } catch (_) {}
  }

  static Future<void> hide() async {
    try {
      if (await FlutterOverlayWindow.isActive()) await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }
}
