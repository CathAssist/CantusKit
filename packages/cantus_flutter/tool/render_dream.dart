// Run with flutter test [--dart-define=STAFF=true] tool/render_dream.dart
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';

import 'render_score.dart';

void main() {
  final score = readMusicXml(
    File('../../testdata/dream/梦开始的地方.musicxml').readAsStringSync(),
  );
  renderPreviews(
    score,
    staff: const bool.fromEnvironment('STAFF'),
    arrangements: const {'dream': null},
    highlightAt: const Duration(milliseconds: 2700),
  );
}
