// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../../features/community/data/talk_notification_runtime.dart';
import 'background_refresh.dart';

/// Every task of the generic background refresh, in run order.
///
/// Adding a task here is a product decision (ADR-0001 addendum): each one
/// checks its own opt-in and credentials and stays silent otherwise.
const List<BackgroundRefreshTask> backgroundRefreshTasks =
    <BackgroundRefreshTask>[
      BackgroundRefreshTask(
        id: 'talk.notifications',
        run: runTalkNotificationTask,
      ),
    ];
