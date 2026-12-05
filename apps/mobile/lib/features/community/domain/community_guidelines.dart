// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import '../../../core/content/content_block.dart';

/// The guidelines version published in Strapi (`docs/community-groups.md`
/// § 7.4). When none is published the app shows its built-in ARB text.
@immutable
class CommunityGuidelines {
  const CommunityGuidelines({required this.title, required this.body});

  final String title;
  final List<ContentBlock> body;
}
