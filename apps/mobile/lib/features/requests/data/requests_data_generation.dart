// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Moves on with every local wipe of the requests feature.
///
/// The wiped stores seal themselves, so work that began before the wipe
/// cannot write into them again; everything after the wipe reads and writes
/// through the fresh stores built for the new generation
/// (`requestStoreProvider`, `attachmentStoreProvider`).
final NotifierProvider<RequestsDataGeneration, int>
requestsDataGenerationProvider = NotifierProvider<RequestsDataGeneration, int>(
  RequestsDataGeneration.new,
);

class RequestsDataGeneration extends Notifier<int> {
  @override
  int build() => 0;

  void advance() => state++;
}
