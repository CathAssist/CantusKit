import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

void main() {
  final source = File(
    '../../testdata/victory/我已经战胜了世界中文版合唱谱.musicxml',
  ).readAsStringSync();
  final document = readMusicXmlDocument(source);
  final score = document.score;
  final timeline = Timeline(score);

  test('Sibelius preserves two voices per part, chords and rests', () {
    expect(score.title, '坚定信心吧，我已经战胜了世界');
    expect(score.voices, [
      for (final part in ['P1', 'P2'])
        for (final voice in ['1', '2']) (part: part, staff: '1', voice: voice),
    ]);
    expect(score.ticksPerQuarter, 256);
    expect(score.measures, hasLength(122));
    expect(timeline.visits, hasLength(122));
    expect(timeline.events, hasLength(1357));
    expect(timeline.events.where((e) => e.note.pitch == null), hasLength(169));
    final byId = {for (final e in timeline.events) e.note.id: e};
    expect(byId, hasLength(1357));
    expect(
      readMusicXml(document.xml).notation.keys,
      orderedEquals(score.notation.keys),
    );
    var chords = 0;
    for (final e in timeline.events) {
      final root = score.notation[e.note.id]!.chordRootId;
      if (root == null) continue;
      chords++;
      // Sibelius omits <voice> on all additional chord tones.
      final anchor = byId[root]!;
      expect((e.start, e.note.voice), (anchor.start, anchor.note.voice));
    }
    expect(chords, 251);
    expect(score.diagnostics.map((d) => d.feature).toSet(), {
      'staff-details',
      'wedge',
    });
    expect(
      score.notation.values.expand((d) => d.marks),
      List.filled(4, (kind: NoteMarkKind.fermata, below: false)),
    );
  });

  test('bar 99 changes key and tempo, bar 118 changes meter', () {
    for (final (i, bar) in score.measures.indexed) {
      expect(bar.number, '${i + 1}');
      expect(bar.tempo, i < 98 ? 120 : 70);
      expect(bar.length, i < 117 ? 1024 : 768);
      for (final v in score.voices) {
        final staff = bar.staffFor(v);
        expect(staff.key, (fifths: i < 98 ? 0 : -3, mode: 'major'));
        final clef = staff.clef!, meter = staff.time!;
        expect((clef.sign, clef.line), v.part == 'P1' ? ('G', 2) : ('F', 4));
        expect((meter.beats, meter.beatType), i < 117 ? (4, 4) : (6, 8));
      }
    }
    expect(timeline.visits[98].start, const Duration(seconds: 196));
    expect(timeline.duration, const Duration(seconds: 274));
    // No opening metronome or numeric "Meno mosso" in the source.
    final calibrated = Timeline(readMusicXml(source, defaultTempo: 100));
    expect(calibrated.visits[98].start, const Duration(milliseconds: 235200));
    expect(calibrated.duration, const Duration(milliseconds: 313200));
  });

  test('named lyric lines, staggered entries and tied syllables', () {
    List<Occurrence> words(int bar) => timeline
        .eventsInMeasure(bar - 1)
        .where((e) => e.lyricSourceId == e.note.id)
        .toList();
    expect(timeline.lyricLineOf(words(2).single), 'chorus');
    expect(timeline.lyricLineOf(words(4).single), 'part1verse1');
    for (final (bar, part, voice) in [
      (46, 'P1', '1'),
      (47, 'P1', '2'),
      (48, 'P2', '2'),
      (49, 'P1', '1'),
      (113, 'P1', '1'),
      (114, 'P2', '2'),
      (115, 'P1', '2'),
      (116, 'P2', '1'),
    ]) {
      final row = words(bar);
      expect(row.map((e) => e.lyric).join(), '愿如此承行。', reason: 'bar $bar');
      expect(
        row.map((e) => e.note.voice),
        everyElement((part: part, staff: '1', voice: voice)),
      );
      expect(row.map((e) => e.note.start), [384, 512, 640, 768, 896]);
    }
    final held = timeline
        .activeAt(timeline.visits[117].start)
        .where((e) => e.lyric.isNotEmpty);
    expect(held.map((e) => e.lyric), ['承', '承']);
    expect(
      held.map((e) => e.lyricSourceId),
      words(117).where((e) => e.lyric == '承').map((e) => e.note.id),
    );
    final end = words(119).single;
    for (final visit in timeline.visits.sublist(118, 121)) {
      final word = timeline
          .activeAt(visit.start)
          .singleWhere((e) => e.lyric.isNotEmpty);
      expect((word.lyric, word.lyricSourceId), ('行。', end.note.id));
    }
    expect(
      timeline
          .activeAt(timeline.visits.last.start)
          .every((e) => e.note.pitch == null),
      isTrue,
    );
  });

  test('both printed rows in bar 86 can be selected by their source names', () {
    final lines = score.measures[85].notes.where((n) => n.lyrics.length == 2);
    expect(lines, hasLength(3));
    for (final line in ['part1verse1', 'part1verse2']) {
      final selected = Timeline(
        score,
        plan: PerformancePlan([
          const PerformanceSection(0, 85),
          PerformanceSection(85, 86, verse: line),
          const PerformanceSection(86, 122),
        ]),
      );
      final row = selected
          .eventsInMeasure(85)
          .where((e) => e.lyricSourceId == e.note.id);
      // Only part1verse2 prints 胜. It is the first lyric line encountered
      // for this voice, so the shared ending also supplies it to part1verse1.
      expect(row.map((e) => e.lyric).join(), '我已战胜');
      expect(row.map(selected.lyricLineOf), [line, line, line, 'part1verse2']);
      expect(selected.duration, timeline.duration);
      expect(selected.eventsInMeasure(86).first.lyric, '世');
    }
  });
}
