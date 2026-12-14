// Run with flutter test [--dart-define=STAFF=true] tool/render_victory.dart
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';

import 'render_score.dart';

void main() {
  final score = readMusicXml(
    File('../../testdata/victory/我已经战胜了世界中文版合唱谱.musicxml').readAsStringSync(),
  );
  renderPreviews(
    score,
    staff: const bool.fromEnvironment('STAFF'),
    arrangements: const {'victory': null},
    screenBars: const [1, 5, 13, 29, 44, 48, 59, 86, 99, 117, 118, 121],
  );
}
