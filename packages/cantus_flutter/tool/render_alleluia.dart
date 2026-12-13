// Run with flutter test [--dart-define=STAFF=true] tool/render_alleluia.dart
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';

import 'render_score.dart';

void main() {
  final score = readMusicXml(
    File(
      '../../testdata/alleluia/姜震-福音前欢呼·阿肋路亚（C）.musicxml',
    ).readAsStringSync(),
  );
  renderPreviews(
    score,
    staff: const bool.fromEnvironment('STAFF'),
    arrangements: {
      'alleluia': null,
      'alleluia-melody': {score.voices.first},
    },
    lyricMode: JianpuLyricMode.perVoice,
  );
}
