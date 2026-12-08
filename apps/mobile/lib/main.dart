// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_bootstrap.dart';
import 'app/campus_app.dart';
import 'core/background/background_refresh.dart';
import 'core/background/background_refresh_tasks.dart';
import 'core/documents/temporary_copies.dart';
import 'core/logging/no_logs.dart';
import 'features/mail/data/mail_notification_runtime.dart';

/// Entry point.
///
/// The API base URL comes exclusively from
/// `--dart-define=API_BASE_URL=…` (see `core/network/api_config.dart`).
Future<void> main() => runWithoutLogs(_main);

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _disableRuntimeLogging();
  // A document shared, a file picked or a voice message recorded last time
  // left a plaintext copy; it is not kept.
  unawaited(clearTemporaryPlaintextCopies(voiceRecordings: true));
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString(
      'assets/licenses/flutter_zxing-native.txt',
    );
    yield LicenseEntryWithLineBreaks(const [
      'ZXing-C++',
      'libzint',
      'libzueci',
      'stb_image',
    ], license);
  });

  runApp(
    ProviderScope(
      overrides: await createAppOverrides(),
      child: const CampusApp(),
    ),
  );
}

@pragma('vm:entry-point')
Future<void> mailNotificationEntryPoint() => runWithoutLogs(() {
  WidgetsFlutterBinding.ensureInitialized();
  _disableRuntimeLogging();
  return runMailNotificationCheck();
});

@pragma('vm:entry-point')
Future<void> backgroundRefreshEntryPoint() => runWithoutLogs(() {
  WidgetsFlutterBinding.ensureInitialized();
  _disableRuntimeLogging();
  return runBackgroundRefresh(backgroundRefreshTasks);
});

void _disableRuntimeLogging() {
  debugPrint = (String? _, {int? wrapWidth}) {};
  FlutterError.onError = (FlutterErrorDetails _) {};
  PlatformDispatcher.instance.onError = (Object _, StackTrace _) => true;
  silencePackageLogs();
}
