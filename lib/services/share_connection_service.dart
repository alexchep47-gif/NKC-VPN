import 'dart:io';

import 'package:flutter/services.dart';

class ShareConnectionService {
  ShareConnectionService._();
  static final ShareConnectionService instance = ShareConnectionService._();

  static const MethodChannel _channel = MethodChannel('nkc.vpn/permissions');

  Future<bool> openHotspotSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openHotspotSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
