/// A fresh user gesture can retry playback without reloading the score.
class PlaybackBlocked implements Exception {
  const PlaybackBlocked();
}

/// One local WAV. Only the first voice is observed as the score clock.
abstract interface class PreviewTrack {
  Future<void> load(Uri uri);
  Stream<Object> get errors;
  Stream<void> get ended;
  Stream<Duration> get positions;
  bool get playing;
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration at);
  Future<void> setVolume(double gain);
  Future<void> setSpeed(double rate);
  Future<void> dispose();
}
