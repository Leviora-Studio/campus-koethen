// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer
//
// Parser unit tests. All fixtures are synthetic and use fictional courses
// ("Beispielkurs Informatik", "Musterseminar", "Übungsblatt 1"). No real
// Moodle data, no real credentials, no network call.

import 'dart:convert';

import 'package:campus_koethen/features/moodle/data/moodle_parsers.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_announcement.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_assignment.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_content.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_course.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_deadline.dart';
import 'package:campus_koethen/features/moodle/domain/moodle_failure.dart';
import 'package:flutter_test/flutter_test.dart';

Object? decode(String s) => jsonDecode(s);

void main() {
  test('supports a discussion with more than ten thousand posts', () {
    final posts = List.generate(
      10001,
      (index) => {
        'id': index + 1,
        'discussionid': 12,
        'subject': 'Demo',
        'message': '<p>Demo</p>',
        'messageformat': 1,
        'author': {'fullname': 'Demo'},
        'attachments': [],
      },
    );
    expect(
      parseForumPosts(
        {'forumid': 6, 'courseid': 7, 'posts': posts},
        courseId: 7,
        forumId: 6,
        discussionId: 12,
      ),
      hasLength(10001),
    );
  });

  test(
    'renders plain-text forum replies as text rather than executable HTML',
    () {
      final posts = parseForumPosts(
        {
          'forumid': 6,
          'courseid': 7,
          'posts': [
            {
              'id': 13,
              'discussionid': 12,
              'subject': 'Demo',
              'message': '<b>Text</b>\nZeile',
              'messageformat': 2,
              'author': {'fullname': 'Demo'},
              'attachments': [],
            },
          ],
        },
        courseId: 7,
        forumId: 6,
        discussionId: 12,
      );
      expect(posts.single.html, '&lt;b&gt;Text&lt;/b&gt;<br>Zeile');
    },
  );
  test(
    'recognizes book chapters only from matching Moodle export metadata',
    () {
      final sections = parseSections([
        {
          'name': 'Demo',
          'modules': [
            {
              'id': 42,
              'name': 'Buch',
              'modname': 'book',
              'contents': [
                {
                  'type': 'file',
                  'filename': 'index.html',
                  'filepath': '/13/',
                  'content': 'Demo Kapitel',
                  'fileurl': 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/13/index.html',
                },
                {
                  'type': 'file',
                  'filename': 'index.html',
                  'filepath': '/14/',
                  'content': 'Falsch',
                  'fileurl': 'https://example.org/webservice/pluginfile.php/99/mod_book/chapter/14/index.html',
                },
              ],
            },
          ],
        },
      ]);
      expect(sections.single.modules.single.files.first.bookChapterId, 13);
      expect(
        sections.single.modules.single.files.first.bookChapterTitle,
        'Demo Kapitel',
      );
      expect(sections.single.modules.single.files.last.bookChapterId, isNull);
    },
  );
  test('a book file whose address does not decode is listed without a '
      'chapter', () {
    final sections = parseSections([
      {
        'name': 'Demo',
        'modules': [
          {
            'id': 42,
            'name': 'Buch',
            'modname': 'book',
            'contents': [
              {
                'type': 'file',
                'filename': 'index.html',
                'filepath': '/13/',
                'content': 'Demo Kapitel',
                'fileurl': 'https://moodle.hs-anhalt.de/webservice/pluginfile.php/99/mod_book/chapter/%FF/index.html',
              },
            ],
          },
        ],
      },
    ]);
    expect(sections.single.modules.single.files.single.bookChapterId, isNull);
  });
  group('forum response validation', () {
    test(
      'validates attachment metadata and constructs a Moodle-only download',
      () {
        final file = parseForumAttachment({
          'contextid': 42,
          'component': 'mod_forum',
          'filearea': 'attachment',
          'itemid': 13,
          'filepath': '/',
          'filename': 'Demo Datei.pdf',
          'filesize': 123,
          'isdir': false,
          'url': 'https://example.org/ignored',
        }, postId: 13);
        expect(file.fileName, 'Demo Datei.pdf');
        expect(
          file.fileUrl,
          'https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_forum/attachment/13/Demo%20Datei.pdf',
        );
        expect(file.fileSize, 123);
        expect(
          () => parseForumAttachment({
            'contextid': 42,
            'component': 'mod_forum',
            'filearea': 'attachment',
            'itemid': 14,
            'filepath': '/',
            'filename': 'Demo.pdf',
            'filesize': 123,
            'isdir': false,
          }, postId: 13),
          throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
        );
      },
    );
    test('reads a permitted post and detects its attachments', () {
      final posts = parseForumPosts(
        {
          'forumid': 6,
          'courseid': 7,
          'warnings': [],
          'posts': [
            {
              'id': 13,
              'discussionid': 12,
              'subject': 'Demo',
              'message': '<p>Demo text</p>',
              'messageformat': 1,
              'timecreated': 1,
              'author': {'fullname': 'Demo'},
              'capabilities': {'reply': true},
              'attachments': [
                {
                  'contextid': 42,
                  'component': 'mod_forum',
                  'filearea': 'attachment',
                  'itemid': 13,
                  'filepath': '/',
                  'filename': 'Demo.pdf',
                  'filesize': 123,
                  'isdir': false,
                },
              ],
            },
          ],
        },
        courseId: 7,
        forumId: 6,
        discussionId: 12,
      );
      expect(posts.single.html, '<p>Demo text</p>');
      expect(posts.single.author, 'Demo');
      expect(posts.single.hasAttachments, isTrue);
      expect(posts.single.canReply, isTrue);
    });

    test('does not silently treat a warning as a complete response', () {
      expect(
        () => parseForumDiscussions({
          'discussions': [],
          'warnings': [{}],
        }),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
    test('uses discussion id rather than first post id', () {
      final result = parseForumDiscussions({
        'discussions': [
          {'id': 99, 'discussion': 12, 'subject': 'Demo', 'numreplies': 2},
        ],
      });
      expect(result.single.id, 12);
      expect(result.single.title, 'Demo');
    });

    test('rejects missing discussion id and mismatched post origin', () {
      expect(
        () => parseForumDiscussions({
          'discussions': [
            {'id': 99},
          ],
        }),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
      expect(
        () => parseForumPosts(
          {'forumid': 5, 'courseid': 7, 'posts': []},
          courseId: 7,
          forumId: 6,
          discussionId: 12,
        ),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('rejects unsupported message formats and foreign discussions', () {
      final post = {
        'id': 13,
        'discussionid': 12,
        'subject': 'Demo',
        'message': '<p>Demo</p>',
        'messageformat': 3,
        'timecreated': 1,
        'author': {'fullname': 'Demo'},
        'attachments': [],
      };
      expect(
        () => parseForumPosts(
          {
            'forumid': 6,
            'courseid': 7,
            'posts': [post],
          },
          courseId: 7,
          forumId: 6,
          discussionId: 12,
        ),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
      post['messageformat'] = 1;
      post['discussionid'] = 999;
      expect(
        () => parseForumPosts(
          {
            'forumid': 6,
            'courseid': 7,
            'posts': [post],
          },
          courseId: 7,
          forumId: 6,
          discussionId: 12,
        ),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });
  group('parseForumPosts message formats', () {
    Map<String, Object?> response(int format) => {
      'forumid': 6,
      'courseid': 7,
      'posts': [
        {
          'id': 13,
          'discussionid': 12,
          'subject': 'Demo',
          'message': '<b>x</b>\ny',
          'messageformat': format,
          'timecreated': 1,
          'author': {'fullname': 'Demo'},
          'attachments': [],
        },
      ],
    };

    for (final format in [0, 2, 4]) {
      test('shows format $format as literal text, not markup', () {
        final posts = parseForumPosts(
          response(format),
          courseId: 7,
          forumId: 6,
          discussionId: 12,
        );
        expect(posts.single.html, '&lt;b&gt;x&lt;/b&gt;<br>y');
      });
    }

    test('keeps HTML format as markup', () {
      final posts = parseForumPosts(
        response(1),
        courseId: 7,
        forumId: 6,
        discussionId: 12,
      );
      expect(posts.single.html, '<b>x</b>\ny');
    });
  });
  group('parseToken', () {
    test('returns the token on success', () {
      expect(
        parseToken(decode('{"token":"abcdef0123456789"}')),
        'abcdef0123456789',
      );
    });

    test('maps invalidlogin to invalidCredentials', () {
      expect(
        () => parseToken(
          decode('{"error":"Invalid login","errorcode":"invalidlogin"}'),
        ),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidCredentials)),
      );
    });

    test('throws invalidResponse when no token field', () {
      expect(
        () => parseToken(decode('{"foo":"bar"}')),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });

  group('moodleExceptionOf', () {
    test('detects an invalid-token exception', () {
      final MoodleFailure? f = moodleExceptionOf(
        decode(
          '{"exception":"moodle_exception","errorcode":"invalidtoken","message":"x"}',
        ),
      );
      expect(f, const MoodleFailure(MoodleFailureKind.tokenRejected));
    });

    test('detects an access/permission exception', () {
      final MoodleFailure? f = moodleExceptionOf(
        decode(
          '{"exception":"webservice_access_exception","errorcode":"accessexception","message":"x"}',
        ),
      );
      expect(f, const MoodleFailure(MoodleFailureKind.permissionDenied));
    });

    test('returns null for a normal payload', () {
      expect(moodleExceptionOf(decode('{"userid":1}')), isNull);
    });

    test('keeps an expired token classified as expired', () {
      expect(
        moodleExceptionOf(
          decode(
            '{"exception":"moodle_exception","errorcode":"expiredtoken","message":"x"}',
          ),
        ),
        const MoodleFailure(MoodleFailureKind.tokenExpired),
      );
    });

    test('a rejected request parameter is not a rejected sign-in', () {
      expect(
        moodleExceptionOf(
          decode(
            '{"exception":"invalid_parameter_exception","errorcode":"invalidparameter","message":"x"}',
          ),
        ),
        const MoodleFailure(MoodleFailureKind.invalidResponse),
      );
    });

    test('an unknown exception is unknown, not a rejected sign-in', () {
      // For example a course that was deleted in the meantime.
      expect(
        moodleExceptionOf(
          decode(
            '{"exception":"dml_missing_record_exception","errorcode":"invalidrecord","message":"x"}',
          ),
        ),
        const MoodleFailure(MoodleFailureKind.unknown),
      );
    });

    test('an exception without an error code is unknown', () {
      expect(
        moodleExceptionOf(decode('{"exception":"moodle_exception"}')),
        const MoodleFailure(MoodleFailureKind.unknown),
      );
    });

    test('a suspended or deleted Moodle account rejects the sign-in', () {
      for (final String code in <String>[
        'wsaccessusersuspended',
        'wsaccessuserdeleted',
        'wsaccessusernologin',
      ]) {
        expect(
          moodleExceptionOf(
            decode(
              '{"exception":"moodle_exception","errorcode":"$code","message":"x"}',
            ),
          ),
          const MoodleFailure(MoodleFailureKind.tokenRejected),
          reason: code,
        );
      }
    });
  });

  group('parseSiteInfo', () {
    test('reads user id and names', () {
      final info = parseSiteInfo(
        decode(
          '{"userid":4242,"username":"s123456","fullname":"Vorname Nachname","sitename":"Moodle Demo"}',
        ),
      );
      expect(info.userId, 4242);
      expect(info.username, 's123456');
      expect(info.siteName, 'Moodle Demo');
    });
  });

  group('Moodle names arrive HTML-escaped', () {
    // Moodle's web services escape names for HTML (`&` → `&amp;`). Shown
    // as they come, a course reads "Informatik &amp; Sprachen".
    test('course, section, module, assignment and deadline names', () {
      final MoodleCourse course = parseCourses(
        decode(
          '{"courses":[{"id":1,"fullname":"Demo &amp; Beispiel",'
          '"shortname":"D&amp;B"}]}',
        ),
      ).single;
      expect(course.fullName, 'Demo & Beispiel');
      expect(course.shortName, 'D&B');

      final MoodleSection section = parseSections(
        decode(
          '[{"name":"Teil 1 &amp; 2","modules":'
          '[{"id":1,"name":"Blatt &quot;A&quot;","modname":"resource"}]}]',
        ),
      ).single;
      expect(section.name, 'Teil 1 & 2');
      expect(section.modules.single.name, 'Blatt "A"');

      final MoodleAssignment assignment = parseAssignments(
        decode(
          '{"courses":[{"id":1,"assignments":[{"id":2,"cmid":3,"course":1,'
          '"name":"Abgabe &lt;1&gt;","intro":""}]}]}',
        ),
      ).single;
      expect(assignment.name, 'Abgabe <1>');

      final MoodleDeadline deadline = parseDeadlines(
        decode(
          '{"events":[{"id":4,"name":"Demo &amp; Test ist f\u00e4llig",'
          '"timesort":1704672000,"timestart":1704672000,"modulename":"assign",'
          '"eventtype":"due","course":{"id":1,"fullname":"Demo &amp; Beispiel"}}]}',
        ),
      ).single;
      expect(deadline.title, 'Demo & Test ist fällig');
      expect(deadline.courseName, 'Demo & Beispiel');
    });

    test('a section named only by its number counts as unnamed', () {
      final List<MoodleSection> sections = parseSections(
        decode(
          '[{"section":0,"name":"0","modules":[]},'
          '{"section":2,"name":"Teil 2","modules":[]},'
          '{"section":3,"name":"3","modules":[]}]',
        ),
      );
      expect(sections.map((MoodleSection s) => s.name), <String>[
        '',
        'Teil 2',
        '',
      ]);
      expect(sections.map((MoodleSection s) => s.number), <int?>[0, 2, 3]);
    });

    test('announcement subject and author', () {
      final MoodleAnnouncement a = parseDiscussions(
        decode(
          '{"discussions":[{"id":1,"discussion":1,"subject":"Q&amp;A",'
          '"message":"","userfullname":"Demo &amp; Co",'
          '"created":1704067200,"timemodified":1704067200}]}',
        ),
        courseId: 1,
      ).single;
      expect(a.subject, 'Q&A');
      expect(a.authorName, 'Demo & Co');
    });
  });

  test('a date no DateTime can hold is no date, not a crash', () {
    final List<MoodleCourse> courses = parseCourses(
      decode(
        '{"courses":[{"id":7,"fullname":"Beispielkurs Informatik",'
        '"shortname":"BKI","startdate":9000000000000000,'
        '"enddate":1704067200}],"nextoffset":1}',
      ),
    );

    expect(courses.single.startDate, isNull);
    expect(courses.single.endDate, isNotNull);
  });

  group('parseCourses', () {
    const String fixture = '''
{"courses":[
  {"id":101,"shortname":"INF-BEISPIEL","fullname":"Beispielkurs Informatik",
   "summary":"<p>Ein <b>Demo</b>-Kurs.</p><script>alert(1)</script>",
   "startdate":1704067200,"enddate":0,"progress":42,"hidden":0},
  {"id":102,"fullname":"Musterseminar","shortname":"","summary":"","progress":null,"hidden":1}
],"nextoffset":2}''';

    test('parses courses and strips HTML/scripts from the summary', () {
      final List<MoodleCourse> courses = parseCourses(decode(fixture));
      expect(courses, hasLength(2));
      expect(courses.first.id, 101);
      expect(courses.first.fullName, 'Beispielkurs Informatik');
      expect(courses.first.summary, 'Ein Demo-Kurs.');
      expect(courses.first.summary, isNot(contains('alert')));
      expect(courses.first.progress, 42);
      expect(courses.first.startDate, isNotNull);
      expect(courses.first.endDate, isNull); // enddate 0 -> null
    });

    test('handles a missing progress and hidden flag', () {
      final List<MoodleCourse> courses = parseCourses(decode(fixture));
      expect(courses[1].progress, isNull);
      expect(courses[1].hidden, isTrue);
    });

    test('throws invalidResponse without a timeline course list', () {
      expect(
        () => parseCourses(decode('{"notCourses":[]}')),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });

  group('parseSections', () {
    const String fixture = '''
[
 {"name":"Allgemeines","summary":"<p>Intro</p>","visible":1,"modules":[
   {"id":5001,"name":"Übungsblatt 1","modname":"resource","description":"<p>PDF</p>","visible":1,
    "contents":[{"type":"file","filename":"uebung1.pdf",
      "fileurl":"https://moodle.hs-anhalt.de/webservice/pluginfile.php/1/mod_resource/content/1/uebung1.pdf",
      "mimetype":"application/pdf","filesize":12345,"timemodified":1704153600}]},
   {"id":5002,"name":"Externer Link","modname":"url",
    "contents":[{"type":"url","fileurl":"https://example.org/extern"}]},
   {"id":5003,"name":"Aufgabe","modname":"assign","instance":9001},
   {"id":5004,"name":"Etwas Neues","modname":"h5pactivity"}
 ]}
]''';

    test('parses sections, module types and files', () {
      final List<MoodleSection> sections = parseSections(decode(fixture));
      expect(sections, hasLength(1));
      final MoodleSection s = sections.first;
      expect(s.name, 'Allgemeines');
      expect(s.summary, 'Intro');
      expect(s.modules, hasLength(4));

      final MoodleModule resource = s.modules[0];
      expect(resource.type, MoodleModuleType.resource);
      expect(resource.files, hasLength(1));
      expect(resource.files.first.fileName, 'uebung1.pdf');
      expect(resource.files.first.mimeType, 'application/pdf');
      expect(resource.files.first.fileSize, 12345);
    });

    test('keeps the external url for url modules', () {
      final MoodleModule url = parseSections(decode(fixture)).first.modules[1];
      expect(url.type, MoodleModuleType.url);
      expect(url.url, 'https://example.org/extern');
    });

    test('exposes the assignment instance id', () {
      final MoodleModule assign = parseSections(decode(fixture))
          .first
          .modules[2];
      expect(assign.type, MoodleModuleType.assign);
      expect(assign.instanceId, 9001);
    });

    test('degrades an unknown module type to unknown, not dropped', () {
      final MoodleModule unknown = parseSections(decode(fixture))
          .first
          .modules[3];
      expect(unknown.type, MoodleModuleType.unknown);
      expect(unknown.rawType, 'h5pactivity');
      expect(unknown.name, 'Etwas Neues');
    });
  });

  group('parseCoursePage', () {
    final response = <String, Object?>{
      'pages': <Object?>[
        <String, Object?>{
          'id': 23,
          'coursemodule': 42,
          'course': 7,
          'content': '<p>Beispiel <strong>Inhalt</strong></p>',
          'contentformat': 1,
        },
      ],
      'warnings': <Object?>[],
    };
    test('selects the exact course, module and instance', () {
      expect(
        parseCoursePage(response, courseId: 7, moduleId: 42, instanceId: 23),
        '<p>Beispiel <strong>Inhalt</strong></p>',
      );
      expect(
        () => parseCoursePage(
          response,
          courseId: 7,
          moduleId: 43,
          instanceId: 23,
        ),
        throwsA(isA<MoodleFailure>()),
      );
    });
    test('rejects malformed pages and unsupported formats', () {
      for (final Object? payload in <Object?>[
        <String, Object?>{},
        <String, Object?>{
          'pages': <Object?>[
            <String, Object?>{'id': 23},
          ],
        },
        <String, Object?>{
          'pages': <Object?>[
            <String, Object?>{
              'id': 23,
              'coursemodule': 42,
              'course': 7,
              'content': 'Beispiel',
              'contentformat': 2,
            },
          ],
        },
      ]) {
        expect(
          () => parseCoursePage(
            payload,
            courseId: 7,
            moduleId: 42,
            instanceId: 23,
          ),
          throwsA(isA<MoodleFailure>()),
        );
      }
    });
  });

  group('parseAssignments', () {
    const String fixture = '''
{"courses":[{"id":101,"assignments":[
  {"id":9001,"cmid":5003,"course":101,"name":"Übungsblatt 1 Abgabe",
   "intro":"<p>Bitte abgeben</p>","duedate":1704672000,"cutoffdate":0}
]}]}''';

    test('parses assignments with due dates', () {
      final List<MoodleAssignment> a = parseAssignments(decode(fixture));
      expect(a, hasLength(1));
      expect(a.first.id, 9001);
      expect(a.first.courseId, 101);
      expect(a.first.name, 'Übungsblatt 1 Abgabe');
      expect(a.first.intro, 'Bitte abgeben');
      expect(a.first.dueDate, isNotNull);
      expect(a.first.cutOffDate, isNull);
    });

    test('keeps the description, attached files and the no-hand-in flag', () {
      final List<MoodleAssignment> a = parseAssignments(
        decode('''
{"courses":[{"id":101,"assignments":[
  {"id":9002,"cmid":5004,"course":101,"name":"Skript","nosubmissions":1,
   "intro":"<p>Siehe <b>Datei</b></p>","duedate":0,
   "introattachments":[
     {"filename":"Skript.pdf","filepath":"/","filesize":2048,
      "fileurl":"https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_assign/introattachment/0/Skript.pdf",
      "timemodified":1704672000,"mimetype":"application/pdf"},
     {"filename":"fremd.pdf","fileurl":"https://example.org/webservice/pluginfile.php/1/x/fremd.pdf"},
     {"filename":"../boese.pdf","fileurl":"https://moodle.hs-anhalt.de/webservice/pluginfile.php/42/mod_assign/introattachment/0/x.pdf"},
     {"filename":"ohne-url.pdf"}
   ]},
  {"id":9003,"cmid":5005,"course":101,"name":"Abgabe","nosubmissions":0,"intro":""}
]}]}'''),
      );

      expect(a[0].requiresSubmission, isFalse);
      expect(a[0].introHtml, '<p>Siehe <b>Datei</b></p>');
      expect(a[0].attachments, hasLength(1));
      expect(a[0].attachments.single.fileName, 'Skript.pdf');
      expect(a[0].attachments.single.mimeType, 'application/pdf');
      expect(a[0].attachments.single.fileSize, 2048);
      expect(a[1].requiresSubmission, isTrue);
      expect(a[1].introHtml, isNull);
      expect(a[1].attachments, isEmpty);
    });

    // AGENTS §4: a structurally wrong answer must never read as "no
    // assignments", or the next write replaces the cached list with nothing.
    test('throws invalidResponse when the course list is missing', () {
      expect(
        () => parseAssignments(decode('{"warnings":[]}')),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('throws invalidResponse when the course list is not a list', () {
      expect(
        () => parseAssignments(decode('{"courses":{"id":101}}')),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('a valid empty course list is still an empty result', () {
      expect(parseAssignments(decode('{"courses":[],"warnings":[]}')), isEmpty);
    });
  });

  group('parseSubmissionStatus', () {
    test('reads a submitted, graded status', () {
      final MoodleSubmissionStatus s = parseSubmissionStatus(
        decode(
          '''
{"lastattempt":{"submission":{"status":"submitted","timemodified":1704600000}},
 "gradingsummary":null,
 "feedback":{"grade":{"grade":"17.00000"},"gradefordisplay":"17,00 / 20,00"}}''',
        ),
      );
      expect(s.state, MoodleSubmissionState.submitted);
      expect(s.submittedAt, isNotNull);
      expect(s.graded, isTrue);
      expect(s.gradeText, '17,00 / 20,00');
    });

    test('reads a not-started status', () {
      final MoodleSubmissionStatus s = parseSubmissionStatus(
        decode('{"lastattempt":{"submission":{"status":"new"}}}'),
      );
      expect(s.state, MoodleSubmissionState.none);
      expect(s.graded, isFalse);
    });
  });

  group('parseDeadlines', () {
    const String fixture = '''
{"events":[
  {"id":7001,"name":"Übungsblatt 1 ist fällig","timesort":1704672000,"timestart":1704672000,
   "modulename":"assign","eventtype":"due",
   "course":{"id":101,"fullname":"Beispielkurs Informatik"},
   "url":"https://moodle.hs-anhalt.de/mod/assign/view.php?id=5003"}
]}''';

    test('parses events into deadlines with absolute instants', () {
      final List<MoodleDeadline> d = parseDeadlines(decode(fixture));
      expect(d, hasLength(1));
      expect(d.first.id, 7001);
      expect(d.first.title, 'Übungsblatt 1 ist fällig');
      expect(d.first.courseId, 101);
      expect(d.first.courseName, 'Beispielkurs Informatik');
      expect(d.first.moduleName, 'assign');
      // 1704672000 s = 2024-01-08T00:00:00Z
      expect(d.first.dueAt.toUtc(), DateTime.utc(2024, 1, 8, 0, 0, 0));
    });

    test('a valid empty event list is an empty result', () {
      expect(parseDeadlines(decode('{"events":[]}')), isEmpty);
    });

    test('a missing or mistyped event list is an invalid response', () {
      for (final body in ['{}', '{"events":"x"}', '"x"', 'null']) {
        expect(
          () => parseDeadlines(decode(body)),
          throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
          reason: body,
        );
      }
    });
  });

  group('parseDiscussions', () {
    test('parses announcements and strips HTML', () {
      final List<MoodleAnnouncement> a = parseDiscussions(
        decode('''
{"discussions":[
  {"id":8001,"discussion":8001,"subject":"Willkommen","message":"<p>Hallo <i>Welt</i></p>",
   "userfullname":"Dozent Demo","created":1704067200,"timemodified":1704067200}
]}'''),
        courseId: 101,
      );
      expect(a, hasLength(1));
      expect(a.first.subject, 'Willkommen');
      expect(a.first.message, 'Hallo Welt');
      expect(a.first.authorName, 'Dozent Demo');
      expect(a.first.courseId, 101);
    });

    test('a valid empty discussion list is still an empty result', () {
      expect(
        parseDiscussions(
          decode('{"discussions":[],"warnings":[]}'),
          courseId: 101,
        ),
        isEmpty,
      );
    });

    test('throws invalidResponse when the discussion list is missing', () {
      expect(
        () => parseDiscussions(decode('{"warnings":[]}'), courseId: 101),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('throws invalidResponse when the discussion list is not a list', () {
      expect(
        () => parseDiscussions(decode('{"discussions":"x"}'), courseId: 101),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('throws invalidResponse for an absent body', () {
      expect(
        () => parseDiscussions(null, courseId: 101),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });

  group('parseNewsForumIds', () {
    test('returns only news-forum ids', () {
      final List<int> ids = parseNewsForumIds(
        decode('''
[{"id":3001,"course":101,"type":"news","name":"Ankündigungen"},
 {"id":3002,"course":101,"type":"general","name":"Allgemeines Forum"}]'''),
      );
      expect(ids, <int>[3001]);
    });

    test('a valid empty forum list is still an empty result', () {
      expect(parseNewsForumIds(decode('[]')), isEmpty);
    });

    test('throws invalidResponse when the forum list is not a list', () {
      expect(
        () => parseNewsForumIds(decode('{"forums":[]}')),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });

    test('throws invalidResponse for an absent body', () {
      expect(
        () => parseNewsForumIds(null),
        throwsA(const MoodleFailure(MoodleFailureKind.invalidResponse)),
      );
    });
  });
}
