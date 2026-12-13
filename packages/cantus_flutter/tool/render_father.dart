// Run with flutter test [--dart-define=STAFF=true] tool/render_father.dart
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';

import 'render_score.dart';

void main() {
  final score = readMusicXml(
    File('../../testdata/father/父亲啊父亲.musicxml').readAsStringSync(),
  );
  renderPreviews(
    score,
    staff: const bool.fromEnvironment('STAFF'),
    arrangements: const {'father': null},
    octaveShift: const int.fromEnvironment('OCTAVE_SHIFT', defaultValue: 1),
    plan: PerformancePlan.verses(score, ['1', '2']),
    // Second pass, same pitch as the first verse's 交.
    highlightAt: const Duration(milliseconds: 40625),
  );
}
