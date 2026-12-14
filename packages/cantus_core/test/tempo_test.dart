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
        '<notations><ornaments><trill-mark/></ornaments></notations></note>',
      ),
    );
    expect(s.diagnostics.single, (part: 'P', measure: 0, feature: 'ornaments'));
  });
}
