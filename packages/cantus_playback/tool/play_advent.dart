// Run on a supported host. --check exercises the real output clock silently.
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';

Future<void> main(List<String> args) async {
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  final check = args.contains('--check'), solo = args.contains('--solo');
  final control = CantusController(score)..setSolo(score.voices.first, solo);
  final player = CantusPlayer(
    CantusRenderer(
      control,
      defaultVelocity: 71,
      masterGain: check
          ? 0
          : solo
          ? 1
          : .5,
    ),
  );
  final timer = Stopwatch()..start();
  Future<Duration> waitFor(Duration target) => player.positions
      .firstWhere((p) => p >= target)
      .timeout(const Duration(seconds: 45));
  try {
    if (check) player.seek(const Duration(milliseconds: 2500));
    await player.prepare();
    if (check) print('Output prepared in ${timer.elapsedMilliseconds} ms');
    timer.reset();
    player.play();
    if (check) {
      final first = await waitFor(const Duration(milliseconds: 2501));
      print(
        'First observed device progress after ${timer.elapsedMilliseconds} ms'
        ' at $first (includes startup and polling)',
      );
      await waitFor(const Duration(milliseconds: 3500));
      player.pause();
      final paused = player.position;
      final lyrics = player.snapshot.lyrics.map((e) => e.lyric).join();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (player.position != paused || lyrics != '来来来我') {
        throw StateError('Pause or lyric mismatch at $paused: $lyrics');
      }
      print('Paused at $paused, $lyrics');
      player.configure(speed: 2, transpose: 2);
      player.seek(const Duration(seconds: 30));
      player.play();
      await waitFor(const Duration(milliseconds: 30500));
      player.seek(const Duration(seconds: 32));
    }
    await waitFor(player.duration);
    if (player.state != PlaybackState.completed) {
      throw StateError('Playback did not complete');
    }
    print('Completed at ${player.position}, underruns: ${player.underruns}');
    if (check && player.underruns != 0) throw StateError('Audio starvation');
  } finally {
    player.dispose();
  }
}
