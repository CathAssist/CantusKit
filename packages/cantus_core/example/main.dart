import 'dart:io';

import 'package:cantus_core/cantus_core.dart';

void main() {
  final choir = readMusicXml(File('example/choir.musicxml').readAsStringSync());
  final timeline = Timeline(choir);
  for (final ms in [320, 5320]) {
    final current = timeline.activeAt(Duration(milliseconds: ms));
    for (final event in current.where((event) => event.lyric.isNotEmpty)) {
      print('${ms}ms | pass ${event.pass} | ${event.note.id} | ${event.lyric}');
    }
  }

  // Select two verses in reverse order. Show one part, follow a different
  // part's lyrics and include only the organ in the simulated mix.
  final score = readMusicXml(
    File('example/morning.musicxml').readAsStringSync(),
  );
  final plan = PerformancePlan.verses(score, ['2', '1']);
  final control = CantusController(score, plan: plan);
  final organ = score.voices.singleWhere((v) => v.part == 'POrg');
  control.followVoice = score.voices.singleWhere((v) => v.part == 'PS');
  control.setSolo(organ, true);
  control.setVolume(organ, 0.7);
  for (final v in score.voices) {
    control.setVisible(v, v.part == 'PB');
  }
  for (final visit in control.timeline.visits.where((v) => v.measure == 0)) {
    final current = control.at(visit.start);
    print(
      'verse ${visit.verse} | display ${current.visible.single.note.voice.part} | '
      'mix ${current.audible.first.note.voice.part} | ${current.lyrics.single.lyric}',
    );
  }
}
