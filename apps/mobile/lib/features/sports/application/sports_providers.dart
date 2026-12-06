// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/locale/locale_providers.dart';
import '../../../core/network/loaded.dart';
import '../../../core/site/campus_site.dart';
import '../data/sports_models.dart';
import '../data/sports_repository.dart';

/// The course list. Comes exclusively from the Campus API.
final FutureProvider<Loaded<SportsCatalog>> sportsCatalogProvider =
    FutureProvider<Loaded<SportsCatalog>>((Ref ref) async {
      final String locale = ref.watch(localeCodeProvider);
      return ref.watch(sportsRepositoryProvider).fetchCatalog(locale: locale);
    });

/// The site chip of the course list. `null` is "All", the preselection.
class SportsSiteFilterController extends Notifier<CampusSite?> {
  @override
  CampusSite? build() => null;

  void select(CampusSite? site) => state = site;
}

final NotifierProvider<SportsSiteFilterController, CampusSite?>
sportsSiteFilterProvider =
    NotifierProvider<SportsSiteFilterController, CampusSite?>(
      SportsSiteFilterController.new,
    );
