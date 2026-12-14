import 'package:just_audio/just_audio.dart';

import 'preview_track.dart';

class LocalTrack implements PreviewTrack {
  final _player = AudioPlayer();

  @override
  Future<void> load(Uri uri) async {
    await _player.setAudioSource(AudioSource.uri(uri));
  }

  @override
  Stream<Object> get errors => _player.errorStream;
  @override
  Stream<void> get ended => _player.processingStateStream.where(
    (state) => state == ProcessingState.completed,
  );
  @override
  Stream<Duration> get positions => _player.createPositionStream(
    minPeriod: const Duration(milliseconds: 25),
    maxPeriod: const Duration(milliseconds: 25),
  );
  @override
  bool get playing => _player.playing;
  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration at) => _player.seek(at);
  @override
  Future<void> setVolume(double gain) => _player.setVolume(gain);
  @override
  Future<void> setSpeed(double rate) => _player.setSpeed(rate);
  @override
  Future<void> dispose() => _player.dispose();
}
