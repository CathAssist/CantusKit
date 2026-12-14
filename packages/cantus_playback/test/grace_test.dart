import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/grace_scores.dart';

void main() {
  for (final entry in graceScores.entries) {
    test(
      '${entry.key} grace attacks survive seeking, tempo and transposition',
      () {
        final score = readMusicXml(
          File('../../testdata/grace/${entry.key}.musicxml').readAsStringSync(),
        );
        final control = CantusController(score);
        final normal = CantusRenderer(control, sampleRate: 22050);
        for (final r in [
          normal,
          normal.withSettings(speed: 1.5, transpose: 2),
        ]) {
          final attacks = r.audibleNotes.where(
            (n) => n.source.attack.note.length == 0,
          );
          expect(r.notes, hasLength(entry.value.attacks));
          expect(attacks, hasLength(entry.value.played));
          expect(
            r.frameCount,
            r.frameAt(Duration(microseconds: entry.value.micros)),
          );
          for (final n in attacks) {
            final e = n.source.attack;
            expect(
              n.midi,
              score.measures[e.measure].soundingMidi(e.note)! + r.transpose,
            );
            expect(r.positionAt(n.startFrame), e.start);
            expect(control.at(r.positionAt(n.startFrame)).audible, contains(e));
            expect(
              control.at(r.positionAt(n.endFrame)).audible,
              isNot(contains(e)),
            );
            expect(n.endFrame, greaterThan(n.startFrame));
          }
          final first = attacks.first;
          control.setSolo(first.voice, true);
          final samples = r
              .open(startFrame: first.startFrame)
              .read(first.endFrame - first.startFrame);
          expect(samples.every((s) => s.isFinite), isTrue);
          expect(samples.any((s) => s.abs() > .0001), isTrue);
          control.setSolo(first.voice, false);
        }
      },
    );
  }
}
