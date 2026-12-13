import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/dream/梦开始的地方';

void main() {
  final score = readMusicXml(File('$_prefix.musicxml').readAsStringSync());
  final control = CantusController(score);

  test('one piano attack per MIDI note, including the tie in bars 24–25', () {
    final midi = ReferenceMidi(File('$_prefix.mid'));
    // The XML omits dynamics. Match the piano velocity in the reference.
    final renderer = CantusRenderer(control, defaultVelocity: 71);
    expect(renderer.frameCount, 63360 * renderer.sampleRate ~/ 1000);
    expect(renderer.audibleNotes, hasLength(108));
    final framesPerTick =
        renderer.sampleRate * midi.microsPerQuarter / (1000000 * midi.ppq);
    int tick(int frame) => (frame / framesPerTick).round();
    expect(
      renderer.audibleNotes.map(
        (n) => (
          start: tick(n.startFrame),
          end: tick(n.endFrame),
          pitch: n.midi,
          velocity: n.velocity,
          program: n.program - 1,
        ),
      ),
      orderedEquals(midi.tracks.single),
    );
  });

  for (final (rate, speed) in [(48000, 1.0), (44100, 1.25)]) {
    test(
      'audio clock tracks written notes, ties and rests at $rate Hz, $speed×',
      () {
        final renderer = CantusRenderer(
          control,
          sampleRate: rate,
          speed: speed,
        );
        int frameAt(Duration t) =>
            (t.inMicroseconds * rate / (1000000 * speed)).round();
        expect(renderer.frameCount, frameAt(control.timeline.duration));
        for (final e in control.timeline.events) {
          final start = frameAt(e.start);
          final end = frameAt(e.end);
          expect(renderer.positionAt(start), e.start);
          for (final frame in [start, end - 1]) {
            final at = control.at(renderer.positionAt(frame));
            expect(
              at.visible.single.note.id,
              e.note.id,
              reason: 'frame $frame',
            );
            if (e.note.pitch == null) {
              expect(at.audible, isEmpty);
              expect(at.lyrics, isEmpty);
            } else {
              expect(at.audible.single.note.id, e.note.id);
              expect(at.lyrics.single.lyricSourceId, e.lyricSourceId);
              expect(at.lyrics.single.lyric, isNotEmpty);
            }
          }
        }
        expect(
          control.at(renderer.positionAt(renderer.frameCount)).lyrics,
          isEmpty,
        );
      },
    );
  }
}
