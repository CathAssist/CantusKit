import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const hold =
    '<note id="hold"><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration></note>';
const directive = '<direction-type><words>tempo</words></direction-type>';

Score readBar(String body, {String tail = ''}) => readMusicXml(
  '<score-partwise><part id="P"><measure number="1">'
  '<attributes><divisions>2</divisions></attributes>$body</measure>$tail</part></score-partwise>',
);

void main() {
  test(
    'nested sound offset overrides direction offset, including a held note',
    () {
      final score = readBar(
        '<direction>$directive<offset sound="yes">4</offset>'
        '<sound tempo="60"><offset>2</offset></sound></direction>$hold',
        tail:
            '<measure number="2"><note><rest/><duration>2</duration></note></measure>',
      );
      expect(score.measures.first.tempo, 120);
      expect(score.measures.first.tempoChanges.single, (tick: 2, bpm: 60.0));
      expect(score.measures.last.tempo, 60);
      final t = Timeline(score);
      expect(t.events.first.end, const Duration(milliseconds: 2500));
      expect(
        t.activeAt(const Duration(milliseconds: 2499)).single.note.id,
        'hold',
      );
      expect(
        t.activeAt(const Duration(milliseconds: 2500)).single.note.pitch,
        isNull,
      );
      expect(t.duration, const Duration(milliseconds: 3500));
    },
  );

  test(
    'visual-only offsets do not move playback, explicit and negative offsets do',
    () {
      Duration duration(String text) => Timeline(readBar(text)).duration;
      expect(
        duration(
          '<direction>$directive<offset>2</offset><sound tempo="60"/></direction>$hold',
        ),
        const Duration(seconds: 3),
      );
      expect(
        duration(
          '<direction>$directive<offset sound="yes">2</offset><sound tempo="60"/></direction>$hold',
        ),
        const Duration(milliseconds: 2500),
      );
      expect(
        duration('$hold<sound tempo="60"><offset>-4</offset></sound>'),
        const Duration(milliseconds: 2500),
      );
      expect(
        duration('$hold<sound tempo="60"/>'),
        const Duration(milliseconds: 1500),
      );
    },
  );

  test(
    'multiple tempo changes are sorted and applied across voices and repeats',
    () {
      final s = readBar(
        '$hold<backup><duration>6</duration></backup>'
        '<note><rest/><duration>2</duration></note><sound tempo="60"/>'
        '<note><rest/><duration>2</duration></note><sound tempo="240"/>'
        '<note><rest/><duration>2</duration></note><barline><repeat direction="backward"/></barline>',
      );
      final t = Timeline(s);
      expect(t.duration, const Duration(milliseconds: 3500));
      expect(t.beats.map((b) => b.start.inMilliseconds), [
        0,
        500,
        1500,
        1750,
        2250,
        3250,
      ]);
      expect(t.beats.map((b) => b.visit.pass), [1, 1, 1, 2, 2, 2]);
      for (final visit in t.visits) {
        for (final (ms, tick) in [
          (0, 0.0),
          (500, 2.0),
          (750, 2.5),
          (1625, 5.0),
        ]) {
          final at = visit.start + Duration(milliseconds: ms);
          expect(t.writtenPositionAt(at), (measure: 0, tick: tick));
        }
      }
      expect(t.writtenPositionAt(t.duration), isNull);
      expect(
        t.events
            .where((e) => e.note.id == 'hold')
            .map((e) => e.end.inMilliseconds),
        [1750, 3500],
      );
      expect(
        t
            .activeAt(const Duration(milliseconds: 500))
            .singleWhere((e) => e.note.pitch == null)
            .end
            .inMilliseconds,
        1500,
      );
    },
  );

  test(
    'a manually constructed score cannot truncate fractional beat units',
    () {
      final score = Score(3, 1, [
        Measure(
          9,
          120,
          [],
          staves: {
            (part: 'P', staff: '1'): StaffAttributes(time: TimeSignature(6, 8)),
          },
        ),
      ]);
      // At three ticks per quarter, 6/8 would click at 0, 3 and 6 instead of
      // 0 and 4.5. MusicXML imports automatically raise the resolution.
      expect(() => Timeline(score).beats.toList(), throwsArgumentError);
      expect(() => score.columnTicks(0), throwsArgumentError);
      expect(() => score.columns(0, 200), throwsArgumentError);
    },
  );

  test('tick-only layout enforces the same beat limit as coordinates', () {
    final score = Score(1, 1, [Measure(4097, 120, [])]);
    expect(() => score.columnTicks(0), throwsUnsupportedError);
    expect(() => score.columns(0, 1, minGap: 0), throwsUnsupportedError);
  });

  test('beats follow meter groups, gaps, tempo offsets and section order', () {
    final score = readMusicXml('''
      <score-partwise><part id="P">
        <measure><attributes><divisions>2</divisions>
          <time><beats>6</beats><beat-type>8</beat-type></time>
        </attributes>
        <sound tempo="60"><offset>1</offset></sound>
        <forward><duration>6</duration></forward></measure>
        <measure><attributes>
          <time><beats>2+3</beats><beat-type>8</beat-type></time>
        </attributes>
        <note><rest/><duration>5</duration></note></measure>
      </part></score-partwise>
    ''');
    final t = Timeline(
      score,
      plan: PerformancePlan(const [
        PerformanceSection(1, 2),
        PerformanceSection(0, 2),
      ]),
    );
    expect(t.beats.map((b) => (b.visit.measure, b.tick, b.downbeat)), [
      (1, 0, true),
      (1, 2, false),
      (0, 0, true),
      (0, 3, false),
      (1, 0, true),
      (1, 2, false),
    ]);
    expect(t.beats.map((b) => b.start.inMilliseconds), [
      0,
      1000,
      2500,
      3750,
      5250,
      6250,
    ]);
    for (final beat in t.beats) {
      expect(t.visitAt(beat.start), beat.visit);
      expect(t.writtenPositionAt(beat.start), (
        measure: beat.visit.measure,
        tick: beat.tick.toDouble(),
      ));
    }
  });

  test(
    'a whole beat of pickup is weak and a short final bar starts strong',
    () {
      final score = readMusicXml('''
      <score-partwise><part id="P">
        <measure number="0"><attributes><divisions>1</divisions>
          <time><beats>3</beats><beat-type>4</beat-type></time>
        </attributes><note><rest/><duration>1</duration></note></measure>
        <measure><note><rest/><duration>2</duration></note></measure>
      </part></score-partwise>
    ''');
      expect(Timeline(score).beats.map((b) => b.downbeat), [
        false,
        true,
        false,
      ]);
    },
  );

  test(
    'metronome beat units are converted to quarter BPM with sound taking priority',
    () {
      const mark =
          '<direction-type><metronome><beat-unit>quarter</beat-unit>'
          '<beat-unit-dot/><per-minute>60</per-minute></metronome></direction-type>';
      expect(
        readBar('<direction>$mark</direction>$hold').measures.single.tempo,
        90,
      );
      expect(
        readBar(
          '<direction>$mark<sound tempo="100"/></direction>$hold',
        ).measures.single.tempo,
        100,
      );
    },
  );

  test('sequential divisions changes preserve quarter lengths', () {
    const change = '<attributes><divisions>3</divisions></attributes>';
    final s = readBar('$hold$change<note><rest/><duration>3</duration></note>');
    expect(s.ticksPerQuarter, 6);
    expect(Timeline(s).duration, const Duration(seconds: 2));
    expect(
      () => readBar('$hold$change<backup><duration>3</duration></backup>'),
      throwsUnsupportedError,
    );
  });

  test('invalid timing is rejected, non-timing limitations are located', () {
    expect(
      () => readBar('<sound tempo="60"><offset>7</offset></sound>$hold'),
      throwsFormatException,
    );
    expect(
      () => readBar('<sound tempo="60"/><sound tempo="80"/>$hold'),
      throwsFormatException,
    );
    expect(() => readBar('<sound tempo="NaN"/>$hold'), throwsFormatException);
    expect(
      () => readBar(
        '$hold<attributes><key><fifths>1</fifths></key></attributes>',
      ),
      throwsUnsupportedError,
    );
    expect(
      () => readBar(
        '$hold<note><chord/><pitch><step>D</step><octave>4</octave></pitch><duration>7</duration></note>',
      ),
      throwsFormatException,
    );
    final s = readBar(
      hold.replaceFirst(
        '</note>',
        '<notations><ornaments><tremolo type="single">2</tremolo></ornaments></notations></note>',
      ),
    );
    expect(s.diagnostics.single, (part: 'P', measure: 0, feature: 'ornaments'));
  });
}
