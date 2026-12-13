import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _base = '../../testdata/advent-entrance/将临期进堂咏';

void main() {
  final source = File('$_base和声.musicxml').readAsStringSync();
  final doc = readMusicXmlDocument(source);
  final score = doc.score;
  final timeline = Timeline(score);
  final voices = score.voices.toList();

  test('the original and normalized scores preserve both creator roles', () {
    const credits = [
      (name: '孙静潜', type: 'lyricist'),
      (name: '李振邦', type: 'composer'),
    ];
    expect(score.creators, credits);
    expect(readMusicXml(doc.xml).creators, credits);
  });

  test('the four parts retain all three printed verses and stable IDs', () {
    expect(score.parts.values.map((p) => p.name), ['S', 'A', 'T', 'B']);
    expect(voices, hasLength(4));
    expect(score.measures, hasLength(10));
    expect(
      score.diagnostics.any((d) => d.feature == 'duplicate-lyric-number'),
      isTrue,
    );
    final normalized = readMusicXml(doc.xml);
    expect(normalized.notation.keys, score.notation.keys);
    expect(
      normalized.diagnostics.where(
        (d) => d.feature == 'duplicate-lyric-number',
      ),
      isEmpty,
    );
    for (final voice in voices) {
      expect(score.lyricLines[voice], {'1', '2', '3'});
      final notes = score.measures
          .expand((m) => m.notes)
          .where((n) => n.voice == voice && n.lyrics.isNotEmpty)
          .toList();
      expect(notes, hasLength(27));
      expect(notes[2].lyrics.values.map((l) => l.text), ['来', '信', '歌']);
      expect(notes.last.lyrics.values.map((l) => l.text), ['临', '援', '诞']);
    }
  });

  test('the shared grid includes staggered entrances only when visible', () {
    // In measure 2 the bass adds two eighth notes and the tenor enters
    // on the second half of beat 3. The lead only subdivides beat 4.
    final lead = score.columns(1, 320, voices: {voices.first});
    final all = score.columns(1, 320);
    expect(lead.keys, [0, 480, 960, 1440, 1680, 1920]);
    expect(all.keys, [0, 240, 480, 720, 960, 1200, 1440, 1680, 1920]);
    expect(all.values, orderedEquals(List.generate(9, (i) => i * 40)));
    expect(lead[1920], all[1920]);
  });

  test(
    'single melody and four-part views share one route and handle delayed entry',
    () {
      final c = CantusController(
        score,
        plan: PerformancePlan.verses(score, ['3', '1', '2']),
      );
      final lead = voices.first;
      for (final v in voices.skip(1)) {
        c.setVisible(v, false);
      }
      c.followVoice = lead;
      c.setSolo(lead, true);
      expect(c.at(Duration.zero).audible, isEmpty);
      expect(
        c.at(const Duration(microseconds: 2999999)).lyrics.single.lyric,
        '我',
      );
      final at = c.at(const Duration(seconds: 3));
      expect(at.visible.single.note.voice, lead);
      expect(at.lyrics.single.lyric, '们');
      expect(at.audible.single.note.voice, lead);
      c.followVoice = voices.last;
      expect(c.at(const Duration(seconds: 3)).lyrics, isEmpty);
      expect(c.at(const Duration(milliseconds: 3500)).lyrics.single.lyric, '我');
      expect(
        c.timeline.events
            .where(
              (e) =>
                  e.measure == 1 && e.note.voice == lead && e.note.start == 0,
            )
            .map((e) => e.lyric),
        ['歌', '来', '信'],
      );
      expect(c.timeline.duration.inMicroseconds, (120 * 60000000 / 70).round());
    },
  );

  test('the last tie sustains the word and leaves the written rest intact', () {
    final lead = timeline.events
        .where((e) => e.note.voice == voices.first)
        .toList();
    final last = lead[lead.length - 2];
    expect(last.measure, 9);
    expect(last.lyric, '临');
    expect(last.lyricSourceId, lead[lead.length - 3].note.id);
    expect(timeline.lyricLineOf(last), '1');
    expect(lead.last.note.pitch, isNull);
    expect(lead.last.end, timeline.duration);
    expect(last.end.inMicroseconds, (39 * 60000000 / 70).round());
    expect(timeline.duration.inMicroseconds, (40 * 60000000 / 70).round());
  });

  for (final variant in ['单声部', '和声']) {
    test('$variant MIDI matches every pitched attack and release', () {
      final midi = ReferenceMidi(File('$_base$variant.mid'));
      expect(midi.tracks, hasLength(variant == '单声部' ? 1 : 4));
      expect(
        midi.microsPerQuarter,
        closeTo(60000000 / score.measures.first.tempo, 1),
      );
      int tick(Duration time) =>
          (time.inMicroseconds * midi.ppq / midi.microsPerQuarter).round();
      for (final (i, track) in midi.tracks.indexed) {
        final notes = timeline.soundingNotes.where(
          (s) => s.attack.note.voice == voices[i],
        );
        expect(
          notes.map(
            (s) =>
                (start: tick(s.attack.start), end: tick(s.end), pitch: s.midi),
          ),
          orderedEquals(
            track.map((n) => (start: n.start, end: n.end, pitch: n.pitch)),
          ),
          reason: 'track ${i + 1} ${voices[i]}',
        );
      }
    });
  }
}
