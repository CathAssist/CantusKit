// Compile with dart compile exe tool/benchmark.dart, then run from this package.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';

void main() {
  for (final (name, path) in [
    ('morning', '../cantus_core/example/morning.musicxml'),
    ('advent', '../../testdata/advent-entrance/将临期进堂咏和声.musicxml'),
  ]) {
    final score = readMusicXml(File(path).readAsStringSync());
    final control = CantusController(
      score,
      plan: PerformancePlan.verses(score, ['1', '2']),
    );
    final first = <int>[], replay = <int>[], seek = <int>[];
    var checksum = 0.0;
    for (var trial = 0; trial < 5; trial++) {
      final renderer = CantusRenderer(control);
      for (final result in [first, replay]) {
        final watch = Stopwatch()..start();
        final reader = renderer.open();
        while (reader.remaining > 0) {
          final block = reader.read(math.min(reader.remaining, 720));
          checksum += block.first.abs() + block.last.abs();
        }
        result.add(watch.elapsedMicroseconds);
      }
      final watch = Stopwatch()..start();
      for (var i = 0; i < 100; i++) {
        final frame = renderer.frameCount * i ~/ 100;
        checksum += renderer.open(startFrame: frame).read(720).first.abs();
      }
      seek.add(watch.elapsedMicroseconds);
    }
    if (!checksum.isFinite || checksum <= 0) throw StateError('Invalid audio');
    print(
      jsonEncode({
        'score': name,
        'duration_us': control.timeline.duration.inMicroseconds,
        'first_us': first..sort(),
        'replay_us': replay..sort(),
        'seek_us': seek..sort(),
        'checksum': checksum,
        'peak_rss': ProcessInfo.maxRss,
      }),
    );
  }
}
