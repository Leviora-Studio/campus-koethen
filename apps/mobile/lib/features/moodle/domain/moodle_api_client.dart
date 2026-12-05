// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'moodle_account.dart';
import 'moodle_announcement.dart';
import 'moodle_assignment.dart';
import 'moodle_content.dart';
import 'moodle_course.dart';
import 'moodle_deadline.dart';
import 'moodle_forum.dart';

/// Port for the explicitly supported Moodle Web Services.
///
/// Every method talks directly and only to `moodle.hs-anhalt.de`. There are no
/// generic "call any function" escape hatch. A forum reply is the only write.
/// All calls take the token as an argument;
/// the concrete client sends it in the POST body, never in a query string, and
/// never to any other host.
abstract interface class MoodleApiClient {
  Future<int> replyToForumPost({
    required String token,
    required int postId,
    required int discussionId,
    required String subject,
    required String message,
  });
  Future<List<MoodleForumDiscussion>> getForumDiscussions({
    required String token,
    required int forumId,
    required int page,
  });
  Future<List<MoodleForumPost>> getForumPosts({
    required String token,
    required int courseId,
    required int forumId,
    required int discussionId,
  });

  /// `POST /login/token.php` — exchanges credentials for a token. The password
  /// is used for this single call and then discarded by the caller.
  Future<String> requestToken({
    required String username,
    required String password,
  });

  /// `core_webservice_get_site_info` — verifies a token and yields the user id.
  Future<MoodleSiteInfo> getSiteInfo(String token);

  /// `core_course_get_enrolled_courses_by_timeline_classification` — courses
  /// Moodle classifies as in progress for the current user.
  Future<List<MoodleCourse>> getCourses({required String token});

  /// `core_course_get_contents` — sections and modules of one course.
  Future<List<MoodleSection>> getCourseContents({
    required String token,
    required int courseId,
  });

  /// Reads the HTML of one identified page via mod_page_get_pages_by_courses.
  Future<String> getCoursePage({
    required String token,
    required int courseId,
    required int moduleId,
    required int instanceId,
  });

  /// `mod_assign_get_assignments` — assignments for the given courses.
  Future<List<MoodleAssignment>> getAssignments({
    required String token,
    required List<int> courseIds,
  });

  /// `mod_assign_get_submission_status` — read-only status for one assignment.
  Future<MoodleSubmissionStatus> getSubmissionStatus({
    required String token,
    required int assignmentId,
  });

  /// News-forum announcements for one course (forums → discussions).
  Future<List<MoodleAnnouncement>> getAnnouncements({
    required String token,
    required int courseId,
  });

  /// `core_calendar_get_action_events_by_timesort` — upcoming dated events.
  Future<List<MoodleDeadline>> getUpcomingDeadlines({
    required String token,
    DateTime? from,
    int limit = 50,
  });
}
