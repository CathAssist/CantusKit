import 'package:cantus_playback/cantus_playback.dart';

/// Browser policies may require a new user gesture before starting audio.
class PlaybackBlocked implements Exception {
  const PlaybackBlocked();
}

/// A session outlives individual play, pause and seek operations.
abstract interface class PreviewOutput {
  AudioOutputFactory? get factory;
  Future<void> activate();
  Future<void> suspend();
  Future<void> close();
}
