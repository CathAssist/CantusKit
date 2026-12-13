// Run with flutter test --dart-define=OUT=build/previews tool/render_advent.dart
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';

import 'render_score.dart';

void main() {
  const staff = bool.fromEnvironment('STAFF');
  const separate = !staff && bool.fromEnvironment('PER_VOICE');
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  renderPreviews(
    score,
    staff: staff,
    arrangements: {
      if (!separate) 'melody': {score.voices.first},
      (separate ? 'choir-separate' : 'choir'): null,
    },
    lyricMode: separate ? JianpuLyricMode.perVoice : JianpuLyricMode.shared,
  );
}
