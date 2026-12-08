// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/background/background_refresh.dart';

bool get _usesNativeDelivery =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<void> setTalkNotificationDelivery(bool enabled) =>
    _updateNativeDelivery('setTalkNotificationDelivery', enabled);

Future<void> drainTalkNotificationDelivery() =>
    _updateNativeDelivery('drainTalkNotificationDelivery');

Future<void> _updateNativeDelivery(String method, [bool? enabled]) async {
  if (!_usesNativeDelivery) return;
  try {
    await backgroundRefreshChannel.invokeMethod<void>(method, enabled);
  } on MissingPluginException {
    // Widget tests have no native runner.
  } on PlatformException {
    // Local account deletion must still run if the platform is unavailable.
  }
}

/// A headless run claims its session before reading the credential. The native
/// runner uses the same session at the final handoff to the OS.
Future<bool> beginTalkNotificationDelivery() async =>
    await backgroundRefreshChannel.invokeMethod<bool>(
      'beginTalkNotificationDelivery',
    ) ??
    false;

Future<bool> isTalkNotificationDeliveryCurrent() async =>
    await backgroundRefreshChannel.invokeMethod<bool>(
      'isTalkNotificationDeliveryCurrent',
    ) ??
    false;
