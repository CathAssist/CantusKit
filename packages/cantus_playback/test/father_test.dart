import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/father/父亲啊父亲';

void main() {
  final score = readMusicXml(File('$_prefix.musicxml').readAsStringSync());
  // The reference export supplies a uniform velocity. The XML has no dynamics.
  final control = CantusController(
    score,
    plan: PerformancePlan.verses(score, ['1', '2']),
  );
  final renderer = CantusRenderer(control, defaultVelocity: 71);
  const verseFrames = 1746000;

  test('both passes match the reference MIDI with no extra chord attacks', () {
    final midi = ReferenceMidi(File('$_prefix.mid'));
    final track = midi.tracks.single;
    expect(track, hasLength(62));
    expect(renderer.audibleNotes, hasLength(124));
    expect(renderer.frameCount, 2 * verseFrames);
    int tick(int frame) =>
        (frame *
                1000000 *
                midi.ppq /
                (renderer.sampleRate * midi.microsPerQuarter))
            .round();
    for (final pass in [1, 2]) {
      final offset = (pass - 1) * verseFrames;
      final notes = renderer.audibleNotes.where(
        (n) => n.source.attack.pass == pass,
      );
      expect(
        notes.map(
          (n) => (
            start: tick(n.startFrame - offset),
            end: tick(n.endFrame - offset),
            pitch: n.midi,
            velocity: n.velocity,
            program: n.program - 1,
          ),
        ),
        orderedEquals(track),
      );
      expect(tick(verseFrames), track.last.end + midi.ppq);
    }
  });

  test('audio clock follows both lyric rows and the shared ending', () {
    for (final note in renderer.audibleNotes) {
      final e = note.source.attack;
      for (final frame in [note.startFrame, note.endFrame - 1]) {
        final word = control.at(renderer.positionAt(frame)).lyrics.single;
        expect(word.lyricSourceId, e.note.id);
        expect(
          control.timeline.lyricLineOf(word),
          frame >= verseFrames && frame < 60 * renderer.sampleRate ? '2' : '1',
        );
      }
    }
    for (final frame in [verseFrames - 1, 2 * verseFrames - 1]) {
      expect(control.at(renderer.positionAt(frame)).lyrics, isEmpty);
    }
  });
}
