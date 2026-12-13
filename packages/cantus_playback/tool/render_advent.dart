import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';

Future<void> main(List<String> args) async {
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  final control = CantusController(score);
  final out = Directory(args.isEmpty ? 'build/previews' : args.single)
    ..createSync(recursive: true);
  for (final solo in [true, false]) {
    control.setSolo(score.voices.first, solo);
    // Leave an extra 6 dB of headroom when all four parts play together.
    final renderer = CantusRenderer(
      control,
      defaultVelocity: 71,
      masterGain: solo ? 1 : .5,
    );
    final name = solo ? 'advent-melody' : 'advent-choir';
    final file = File('${out.path}/$name.wav');
    final clock = Stopwatch()..start();
    await renderWave(renderer).pipe(file.openWrite());
    print(
      '$name: ${renderer.audibleNotes.length} attacks, '
      '${renderer.frameCount} frames at ${renderer.sampleRate} Hz, '
      'rendered in ${clock.elapsedMilliseconds} ms',
    );
  }
}
