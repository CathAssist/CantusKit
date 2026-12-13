import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/alleluia/姜震-福音前欢呼·阿肋路亚（C）';

void main() {
  final score = readMusicXml(File('$_prefix.musicxml').readAsStringSync());
  final voices = score.voices.toList();

  test('the lyric extensions preserve all 102 MIDI attacks on the PCM grid', () {
    final midi = ReferenceMidi(File('$_prefix.mid'));
    // No dynamics in the XML. The reference piano uses velocity 71 throughout.
    final renderer = CantusRenderer(
      CantusController(score),
      defaultVelocity: 71,
    );
    expect(renderer.frameCount, 36 * renderer.sampleRate);
    expect(renderer.audibleNotes, hasLength(102));
    expect(midi.tracks, hasLength(4));
    // Each reference tick spans exactly 375 frames at 48 kHz.
    final framesPerTick =
        renderer.sampleRate * midi.microsPerQuarter / (1000000 * midi.ppq);
    expect(framesPerTick, 375);
    for (final (i, track) in midi.tracks.indexed) {
      final notes = renderer.audibleNotes.where((n) => n.voice == voices[i]);
      expect(
        notes.map(
          (n) => (n.startFrame, n.endFrame, n.midi, n.velocity, n.program - 1),
        ),
        orderedEquals(
          track.map(
            (n) => (
              n.start * framesPerTick,
              n.end * framesPerTick,
              n.pitch,
              n.velocity,
              n.program,
            ),
          ),
        ),
        reason: voices[i].part,
      );
    }
  });

  test(
    'the audio clock carries the lyric through every attack until release',
    () {
      final lead = voices.first;
      final control = CantusController(score)..followVoice = lead;
      for (final (rate, speed) in [(48000, 1.0), (44100, 1.25)]) {
        final renderer = CantusRenderer(
          control,
          sampleRate: rate,
          speed: speed,
        );
        final melody = renderer.notes.where((n) => n.voice == lead);
        expect(melody, hasLength(34));
        String? printedId;
        for (final n in melody) {
          final source = n.source.attack.note;
          if (source.lyrics['1']?.text.isNotEmpty ?? false) {
            printedId = source.id;
          }
          for (final frame in [n.startFrame, n.endFrame - 1]) {
            final at = control.at(renderer.positionAt(frame));
            expect(at.lyrics, hasLength(1), reason: '$rate Hz, frame $frame');
            final word = at.lyrics.single;
            expect(word.note.id, source.id);
            expect(word.lyricSourceId, printedId);
            expect(control.timeline.lyricLineOf(word), '1');
          }
        }
        expect(
          control.at(renderer.positionAt(renderer.frameCount)).lyrics,
          isEmpty,
        );
      }
    },
  );
}
