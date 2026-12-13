import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/alleluia/姜震-福音前欢呼·阿肋路亚（C）';

void main() {
  final doc = readMusicXmlDocument(
    File('$_prefix.musicxml').readAsStringSync(),
  );
  final score = doc.score;
  final voices = score.voices.toList();
  final timeline = Timeline(score);
  final lead = timeline.events.where((e) => e.note.voice == voices.first);

  test('imports the composer name and four parts in 6/8', () {
    const credits = [(name: '姜震', type: 'composer')];
    expect(score.title, '福音前欢呼阿肋路亚');
    expect(score.creators, credits);
    expect(readMusicXml(doc.xml).creators, credits);
    expect(score.diagnostics, isEmpty);
    expect(voices.map((v) => v.part), ['P1', 'P2', 'P3', 'P4']);
    expect(score.measures, hasLength(8));
    expect(score.ticksPerQuarter, 480);
    for (final bar in score.measures) {
      expect((bar.length, bar.tempo), (1440, 40));
      for (final voice in voices) {
        final staff = bar.staffFor(voice);
        expect(staff.key, (fifths: -1, mode: 'major'));
        expect((staff.time!.beats, staff.time!.beatType), (6, 8));
        expect(staff.time!.groups, [3, 3]);
      }
    }
  });

  test('all four tracks retain the MIDI pitches, attacks and releases', () {
    final midi = ReferenceMidi(File('$_prefix.mid'));
    expect(midi.tracks.map((t) => t.length), [34, 30, 19, 19]);
    expect(timeline.duration, const Duration(seconds: 36));
    expect(timeline.soundingNotes, hasLength(102));
    Duration time(int tick) => Duration(
      microseconds: (tick * midi.microsPerQuarter / midi.ppq).round(),
    );
    for (final (i, track) in midi.tracks.indexed) {
      final notes = timeline.soundingNotes.where(
        (n) => n.attack.note.voice == voices[i],
      );
      expect(
        notes.map((n) => (n.midi, n.attack.start, n.end)),
        orderedEquals(track.map((n) => (n.pitch, time(n.start), time(n.end)))),
        reason: voices[i].part,
      );
    }
  });

  // The first extension spans a slur. The second spans two separate F4 attacks.
  for (final (bar, word, start, change, end) in [
    (7, '路', 29250, 30750, 31500),
    (8, '亚', 31500, 33750, 36000),
  ]) {
    test('bar $bar keeps $word highlighted across both notes', () {
      final notes = lead.where((e) => e.measure == bar - 1).toList();
      final first = notes[notes.length - 2], second = notes.last;
      expect(
        (
          first.start.inMilliseconds,
          second.start.inMilliseconds,
          second.end.inMilliseconds,
        ),
        (start, change, end),
      );
      expect(first.end, second.start);
      expect(first.note.lyrics['1']?.extend, 'start');
      expect(second.note.lyrics['1']?.extend, 'stop');
      expect(second.note.lyrics['1']?.text, isEmpty);
      if (bar == 7) {
        expect(score.notation[first.note.id]!.slurs.single.type, 'start');
        expect(score.notation[second.note.id]!.slurs.single.type, 'stop');
      }
      expect(first.note.id, isNot(second.note.id));
      for (final e in [first, second]) {
        expect(e.lyric, word);
        expect(e.lyricSourceId, first.note.id);
        expect(timeline.lyricLineOf(e), '1');
      }
    });
  }
}
