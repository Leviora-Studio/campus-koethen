// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Talk attendee permission bits (Talk docs, "Constants").
abstract final class TalkPermissions {
  static const int custom = 1;
  static const int startCall = 2;
  static const int joinCall = 4;
  static const int ignoreLobby = 8;
  static const int publishAudio = 16;
  static const int publishVideo = 32;
  static const int publishScreen = 64;
  static const int chat = 128;

  /// Separate from [chat] only with the `react-permission` capability.
  static const int react = 256;

  /// Defaults of every group created in the app: write, react, join a call
  /// with the microphone. Starting calls, skipping the lobby, camera and
  /// screen sharing stay with the moderators. Talk's own permission editor
  /// always adds [joinCall], so the same choice there shows the same state.
  static int communityDefault({required bool reactPermission}) =>
      custom | joinCall | publishAudio | chat | (reactPermission ? react : 0);
}
