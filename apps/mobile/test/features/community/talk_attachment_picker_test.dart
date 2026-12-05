// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/data/talk_attachment_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime at = DateTime(2026, 12, 5, 19, 26, 41);

  test('photos get a camera-style name instead of the picker file name', () {
    expect(
      chatMediaName('image_picker_9B282A1C-77E1.jpg', at: at, index: 0),
      'IMG_20261205_192641.jpg',
    );
  });

  test('several photos are numbered from the second one', () {
    expect(
      chatMediaName('image_picker_A.JPEG', at: at, index: 1),
      'IMG_20261205_192641_2.jpeg',
    );
  });

  test('videos are named VID and keep their extension', () {
    expect(
      chatMediaName('trim.8F2C.MOV', at: at, index: 0),
      'VID_20261205_192641.mov',
    );
    expect(
      chatMediaName('image_picker_B.mp4', at: at, index: 2),
      'VID_20261205_192641_3.mp4',
    );
  });

  test('a name without extension stays without one', () {
    expect(chatMediaName('picked', at: at, index: 0), 'IMG_20261205_192641');
  });
}
