import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

import '../../../testdata/support/reference_midi.dart';

const _prefix = '../../testdata/dream/梦开始的地方';

void main() {
  final doc = readMusicXmlDocument(
    File('$_prefix.musicxml').readAsStringSync(),
  );
  final score = doc.score;
  final timeline = Timeline(score);

  test('imports the two credits and the single melody in C major', () {
    const credits = [
      (name: '林育如', type: 'lyricist'),
      (name: '张宗德', type: 'composer'),
    ];
    expect(score.title, '梦开始的地方');
    expect(score.creators, credits);
    expect(readMusicXml(doc.xml).creators, credits);
    expect(score.diagnostics, isEmpty);
    final voice = score.voices.single;
    expect(score.lyricLines[voice], {'1'});
    expect(score.ticksPerQuarter, 480);
    expect(score.measures, hasLength(33));
    for (final bar in score.measures) {
      expect((bar.length, bar.tempo), (1920, 125));
      final staff = bar.staffFor(voice);
      expect(staff.key, (fifths: 0, mode: 'major'));
      expect((staff.time!.beats, staff.time!.beatType), (4, 4));
    }
    expect(timeline.events, hasLength(121));
    expect(timeline.events.where((e) => e.note.pitch == null), hasLength(12));
    expect(timeline.duration, const Duration(milliseconds: 63360));
  });

  test('all 108 attacks and releases match the MIDI beat positions', () {
    final midi = ReferenceMidi(File('$_prefix.mid'));
    final track = midi.tracks.single;
    expect(track, hasLength(108));
    // MIDI uses 479999 us per quarter. Compare beats at the exact XML tempo.
    final quarterUs = 60000000 / score.measures.first.tempo;
    expect(midi.microsPerQuarter, closeTo(quarterUs, 1));
    double tick(Duration t) => t.inMicroseconds * midi.ppq / quarterUs;
    expect(
      timeline.soundingNotes.map(
        (n) => (n.midi, tick(n.attack.start), tick(n.end)),
      ),
      orderedEquals(track.map((n) => (n.pitch, n.start, n.end))),
    );
  });

  test('徨 crosses the barline as two written notes and one sounding E4', () {
    final first = timeline.events.lastWhere((e) => e.measure == 23);
    final second = timeline.events.firstWhere((e) => e.measure == 24);
    expect(first.note.id, isNot(second.note.id));
    expect(first.end, second.start);
    expect(second.note.lyrics, isEmpty);
    for (final (e, type) in [(first, 'start'), (second, 'stop')]) {
      final notation = score.notation[e.note.id]!;
      expect(notation.ties.single.type, type);
      expect(notation.tied.single.type, type);
      expect(
        (e.lyric, e.lyricSourceId, timeline.lyricLineOf(e)),
        ('徨', first.note.id, '1'),
      );
    }
    final held = timeline.soundingNotes.singleWhere((n) => n.attack == first);
    expect(held.midi, 64);
    expect(held.end, second.end);
    expect(
      (
        first.start.inMilliseconds,
        second.start.inMilliseconds,
        held.end.inMilliseconds,
      ),
      (45840, 46080, 47520),
    );
    final rest = timeline.activeAt(held.end).single;
    expect(rest.note.pitch, isNull);
    expect(rest.lyricSourceId, isNull);
    expect(rest.end.inMilliseconds, 47760);
    expect(timeline.activeAt(rest.end).single.lyric, '在');
  });
}
