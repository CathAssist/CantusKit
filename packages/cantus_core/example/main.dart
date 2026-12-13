import 'dart:io';

import 'package:cantus_core/cantus_core.dart';

void main() {
  final score = readMusicXml(File('example/choir.musicxml').readAsStringSync());
  final timeline = Timeline(score);
  for (final ms in [320, 5320]) {
    final current = timeline.activeAt(Duration(milliseconds: ms));
    for (final event in current.where((event) => event.lyric.isNotEmpty)) {
      print('${ms}ms | pass ${event.pass} | ${event.note.id} | ${event.lyric}');
    }
  }
}
