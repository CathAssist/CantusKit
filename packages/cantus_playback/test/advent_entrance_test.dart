import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/advent-entrance/将临期进堂咏';

void main() {
  final score = readMusicXml(File('$_prefix和声.musicxml').readAsStringSync());
  final voices = score.voices.toList();

  test('the output clock switches lyrics on the scheduled frame', () {
    final control = CantusController(
      score,
      plan: PerformancePlan.verses(score, ['1', '2', '3']),
    );
    final boundaries = {
      for (final e in control.timeline.events) ...[e.start, e.end],
    };
    for (final (rate, speed) in [(48000, 1.0), (44100, 1.25), (48000, .75)]) {
      final r = CantusRenderer(control, sampleRate: rate, speed: speed);
      for (final time in boundaries) {
        final frame = r.frameAt(time);
        final at = r.positionAt(frame);
        expect(control.at(at).lyrics, control.at(time).lyrics);
        expect(at, time, reason: '$rate Hz, speed $speed, frame $frame');
        if (frame > 0) expect(r.positionAt(frame - 1), lessThan(time));
      }
    }
  });

  for (final solo in [true, false]) {
    final variant = solo ? '单声部' : '和声';
    final control = CantusController(score)..setSolo(voices.first, solo);
    // The source lacks dynamics. Both reference exports use velocity 71.
    final renderer = CantusRenderer(
      control,
      defaultVelocity: 71,
      masterGain: solo ? 1 : .5,
    );

    test('$variant matches the MIDI at the final PCM grid on every track', () {
      final midi = ReferenceMidi(File('$_prefix$variant.mid'));
      expect(midi.tracks, hasLength(solo ? 1 : 4));
      expect(renderer.audibleNotes, hasLength(solo ? 29 : 154));
      expect(renderer.frameCount, (40 * 60 * renderer.sampleRate / 70).round());
      final micros = midi.microsPerQuarter;
      int tick(int frame) =>
          (frame * 1000000 * midi.ppq / (renderer.sampleRate * micros)).round();
      for (final (i, track) in midi.tracks.indexed) {
        final notes = renderer.audibleNotes.where(
          (note) => note.voice == voices[i],
        );
        expect(
          notes.map(
            (n) => (
              start: tick(n.startFrame),
              end: tick(n.endFrame),
              pitch: n.midi,
              velocity: n.velocity,
              program: n.program - 1,
            ),
          ),
          orderedEquals(track),
          reason: '$variant track ${i + 1}',
        );
        expect(track.last.end, 39 * midi.ppq);
        expect(tick(renderer.frameCount), track.last.end + midi.ppq);
      }
    });

    test(
      '$variant WAVE preserves all PCM blocks, head silence and final decay',
      () async {
        final bytes = BytesBuilder(copy: false);
        await for (final block in renderWave(renderer)) {
          bytes.add(block);
        }
        final wav = bytes.takeBytes();
        final data = ByteData.sublistView(wav);
        int u32(int at) => data.getUint32(at, Endian.little);
        expect(String.fromCharCodes(wav.take(4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 16)), 'WAVEfmt ');
        expect(u32(4), wav.length - 8);
        expect(data.getUint16(20, Endian.little), 1);
        expect(data.getUint16(22, Endian.little), 2);
        expect(u32(24), 48000);
        expect(data.getUint16(34, Endian.little), 16);
        expect(u32(40), renderer.frameCount * 4);
        expect(wav.length, 44 + u32(40));
        final first = renderer.audibleNotes.first.startFrame;
        expect(first, (3 * 60 * 48000 / 70).round());
        expect(wav.skip(44).take(first * 4).any((b) => b != 0), isFalse);
        expect(wav.skip(44 + first * 4).take(400).any((b) => b != 0), isTrue);
        final reader = renderer.open();
        int maxDelta = 0, peak = 0;
        while (reader.remaining > 0) {
          final start = reader.frame;
          // Simulate different device callback boundaries from the WAV writer.
          final samples = reader.read(math.min(1087, reader.remaining));
          for (int i = 0; i < samples.length; i++) {
            final pcm = data.getInt16(44 + start * 4 + i * 2, Endian.little);
            peak = math.max(peak, pcm.abs());
            maxDelta = math.max(
              maxDelta,
              (pcm - (samples[i] * 32767).round()).abs(),
            );
          }
        }
        expect(maxDelta, lessThanOrEqualTo(1));
        expect(peak, inInclusiveRange(5000, 32766));
        expect(data.getInt16(wav.length - 2, Endian.little), 0);
      },
    );
  }

  test('seek into final tie resumes sustain, including the correct lyric', () {
    final control = CantusController(score)
      ..setSolo(voices.first, true)
      ..followVoice = voices.first;
    final renderer = CantusRenderer(control, ambience: 0);
    final last = renderer.audibleNotes.last;
    final at = renderer.frameAt(const Duration(seconds: 32));
    expect(last.source.attack.measure, 8);
    expect(last.endFrame, greaterThan(at));
    final word = control.at(renderer.positionAt(at)).lyrics.single;
    expect(word.measure, 9);
    expect(word.lyric, '临');
    expect(word.lyricSourceId, last.source.attack.note.id);
    final all = renderer
        .open(startFrame: last.startFrame)
        .read(at + 1024 - last.startFrame);
    final tail = renderer.open(startFrame: at).read(1024);
    expect(tail.any((f) => f.abs() > .001), isTrue);
    final skip = (at - last.startFrame) * 2;
    for (int i = 0; i < tail.length; i++) {
      expect(tail[i], closeTo(all[skip + i], .00001));
    }
  });
}
