// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/grades/application/grade_account_controller.dart';
import 'package:campus_koethen/features/grades/domain/grade_portal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the legacy HIS-QIS portal is unavailable and never selected at setup',
    () {
      expect(GradePortal.hisQisLegacy.isTemporarilyUnavailable, isTrue);
      expect(kGradePortalTryOrder, const <GradePortal>[GradePortal.hisInOne]);
    },
  );
}
