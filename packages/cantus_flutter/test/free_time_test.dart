import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';

const _longVerse = '清晨的风吹过山谷，带来远方的回声';
const _syllable = '''<note><pitch><step>D</step><octave>4</octave></pitch>
  <duration>1</duration><type>quarter</type><lyric><text>啦</text></lyric></note>''';
const _recitation =
    '''<score-partwise><part id="P"><measure>
  <attributes><divisions>1</divisions><time><senza-misura/></time></attributes>
  <note id="hold"><pitch><step>C</step><octave>4</octave></pitch>
    <duration>8</duration><type>breve</type>
    <lyric number="1"><text>湖边的微风</text></lyric>
    <lyric number="2"><text>$_longVerse</text></lyric>
  </note>
  <note id="cadence"><pitch><step>D</step><octave>4</octave></pitch>
    <duration>1</duration><type>quarter</type>
    <lyric number="1"><text>轻</text></lyric>
    <lyric number="2"><text>响</text></lyric>
  </note>
  <note id="end"><pitch><step>C</step><octave>4</octave></pitch>
    <duration>2</duration><type>half</type>
    <lyric number="1"><text>拂。</text></lyric>
    <lyric number="2"><text>起。</text></lyric>
  </note>
</measure></part></score-partwise>''';

class _LyricsCanvas implements ScoreCanvas {
  final lines = <Rect>[];
  @override
  void drawText(TextPainter painter, Offset origin) {
    if (painter.text!.toPlainText() != _longVerse) return;
    for (final line in painter.computeLineMetrics()) {
      lines.add(
        Rect.fromLTWH(
          origin.dx + line.left,
          origin.dy + line.baseline - line.ascent,
          line.width,
          line.height,
        ),
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/support/free_time.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(score);
  for (final width in [320.0, 820.0]) {
    test('recitation lyrics and note targets stay aligned at $width', () {
      final staff = StaffLayout(score, width: width);
      final numbers = JianpuLayout(score, width: width);
      final breves = staff.systems
          .expand((s) => s.hits)
          .where((h) => h.symbol?.type == 'breve');
      expect(breves.map((h) => h.note.id), ['phrase', 'pause']);
      expect(breves.every((h) => h.symbol!.stemUp == null), isTrue);
      expect(breves.last.symbol!.step, isNull);
      final held = numbers.systems
          .expand((s) => s.hits)
          .where((h) => h.note.id == 'phrase' && h.symbol != null);
      expect(held, hasLength(8));
      expect(held.skip(1).every((h) => h.symbol!.digit == '–'), isTrue);

      for (final systems in <List<ScoreSystem<ScoreHit>>>[
        staff.systems,
        numbers.systems,
      ]) {
        final phrases = <ScoreHit>[];
        for (final system in systems) {
          for (final h in system.hits) {
            if (h.note.id != 'phrase' || h.lyricLine == null) continue;
            expect(h.rect.left, greaterThanOrEqualTo(0));
            expect(h.rect.right, lessThanOrEqualTo(width));
            expect(system.hitTest(h.rect.center), same(h));
            phrases.add(h);
          }
        }
        expect(phrases, hasLength(4));
        for (final h in phrases) {
          final line = int.parse(h.lyricLine!);
          final at = h.positionIn(timeline)!;
          expect(at.inMilliseconds, 500 + (line - 1) * 5000);
        }
      }
    });
  }

  for (final staff in [false, true]) {
    final name = staff ? 'Staff' : 'Jianpu';
    List<ScoreSystem<ScoreHit>> layout(Score song, double width) => staff
        ? StaffLayout(song, width: width).systems
        : JianpuLayout(song, width: width).systems;

    for (final width in [300.0, 820.0]) {
      test('$name shares the whole reciting tone across verses at $width', () {
        final song = readMusicXml(_recitation);
        final row = layout(song, width).single;
        Rect attack(String id) => row.hits
            .firstWhere((h) => h.note.id == id && h.lyricLine == null)
            .rect;
        ScoreHit lyric(String id, String line) =>
            row.hits.singleWhere((h) => h.note.id == id && h.lyricLine == line);
        final short = lyric('hold', '1'), long = lyric('hold', '2');
        expect(short.rect.left, closeTo(long.rect.left, .01));
        expect(short.rect.left, greaterThanOrEqualTo(0));
        final syllable = lyric('cadence', '2').rect;
        expect(
          short.rect.left + syllable.width / 2,
          closeTo(attack('hold').center.dx, .01),
        );
        expect(long.rect.right, lessThan(syllable.left));
        expect(syllable.center.dx, closeTo(attack('cadence').center.dx, .01));
        // Only the sung character of “起。” sits under the final note.
        final end = lyric('end', '2');
        expect(
          end.rect.left + syllable.width / 2,
          closeTo(attack('end').center.dx, .01),
        );
        expect(
          row.hitTest(end.rect.centerRight - const Offset(1, 0)),
          same(end),
        );
        final canvas = _LyricsCanvas();
        if (row is StaffSystem) {
          StaffSystemPainter(row).draw(canvas);
        } else {
          JianpuSystemPainter(row as JianpuSystem).draw(canvas);
        }
        expect(canvas.lines, hasLength(width == 300 ? 2 : 1));
        for (final line in canvas.lines) {
          expect(line.left, closeTo(long.rect.left, .1));
          expect(line.right, lessThan(syllable.left));
          expect(row.hitTest(line.center), same(long));
        }
        expect(
          long.positionIn(
            Timeline(song, plan: PerformancePlan.verses(song, ['2'])),
          ),
          Duration.zero,
        );
      });
    }

    test('$name spreads only the extension shared by all verses', () {
      for (final common in [true, false]) {
        final middle = common ? '<extend type="continue"/>' : '<text>新</text>';
        final song = readMusicXml('''<score-partwise><part id="P"><measure>
          <attributes><divisions>1</divisions><time><senza-misura/></time></attributes>
          <note id="first"><pitch><step>C</step><octave>4</octave></pitch>
          <duration>2</duration><type>half</type>
          <lyric number="1"><text>树梢</text><extend type="start"/></lyric>
          <lyric number="2"><text>$_longVerse</text><extend type="start"/></lyric></note>
          <note id="middle"><pitch><step>D</step><octave>4</octave></pitch>
          <duration>2</duration><type>half</type>
          <lyric number="1">$middle</lyric><lyric number="2"><extend type="continue"/></lyric></note>
          <note id="last"><pitch><step>E</step><octave>4</octave></pitch>
          <duration>1</duration><type>quarter</type>
          ${common ? '<lyric number="1"><extend type="stop"/></lyric>' : ''}
          <lyric number="2"><extend type="stop"/></lyric></note>
          </measure></part></score-partwise>''');
        final row = layout(song, 400).single;
        final verse = row.hits.singleWhere((h) => h.lyricLine == '2').rect;
        double at(String id) =>
            row.hits.firstWhere((h) => h.note.id == id).rect.center.dx;
        expect(
          verse.right,
          common ? greaterThan(at('middle')) : lessThan(at('middle')),
        );
        expect(verse.right, lessThan(at('last')));
      }
    });

    test('$name moves a recitation out of a cramped line ending', () {
      final song = readMusicXml('''<score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions><time><senza-misura/></time></attributes>
        ${_syllable * 9}
        <note id="recite"><pitch><step>C</step><octave>4</octave></pitch>
          <duration>4</duration><type>whole</type>
          <lyric><text>晨风吹过山谷</text><extend type="start"/></lyric></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration>
          <lyric><extend type="stop"/></lyric></note>
        </measure></part></score-partwise>''');
      for (final width in [240.0, 255.0, 280.0, 320.0]) {
        final rows = layout(song, width);
        final lyrics = rows
            .expand((s) => s.hits)
            .where((h) => h.lyricLine != null);
        final phrase = lyrics.singleWhere((h) => h.note.id == 'recite');
        expect(
          phrase.rect.height,
          closeTo(lyrics.first.rect.height, .01),
          reason: 'A full phrase fits on a fresh line at $width',
        );
      }
    });

    test('$name keeps the short cadence after a recitation together', () {
      final song = readMusicXml('''<score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions><time><senza-misura/></time></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch>
          <duration>4</duration><type>whole</type>
          <lyric><text>晨风吹过山谷</text><extend type="start"/></lyric></note>
        <note id="release"><pitch><step>D</step><octave>4</octave></pitch>
          <duration>1</duration><type>quarter</type><lyric><extend type="stop"/></lyric></note>
        ${_syllable * 6}
        </measure></part></score-partwise>''');
      final rows = layout(song, 210);
      expect(rows, hasLength(2));
      expect(rows.first.hits.any((h) => h.note.id == 'release'), isTrue);
      expect(rows.last.hits.where((h) => h.lyricLine != null), hasLength(6));
    });

    test('$name keeps metered lyrics centred on long notes', () {
      final song = readMusicXml(
        _recitation.replaceFirst(
          '<senza-misura/>',
          '<beats>11</beats><beat-type>4</beat-type>',
        ),
      );
      final held = layout(
        song,
        820,
      ).first.hits.where((h) => h.note.id == 'hold');
      final x = held.firstWhere((h) => h.lyricLine == null).rect.center.dx;
      for (final hit in held.where((h) => h.lyricLine != null)) {
        expect(hit.rect.center.dx, closeTo(x, .01));
      }
    });

    testWidgets('$name highlights one whole verse until the next note', (
      tester,
    ) async {
      final clock = ValueNotifier(Duration.zero);
      addTearDown(clock.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: staff
              ? StaffView(score: score, timeline: timeline, position: clock)
              : JianpuView(score: score, timeline: timeline, position: clock),
        ),
      );
      for (final (ms, expected) in [
        (500, '晨风吹过山谷'),
        (4499, '晨风吹过山谷'),
        (4500, '风'),
        (5000, '听'),
        (5500, '白云飘向远方'),
        (20499, '听'),
      ]) {
        clock.value = Duration(milliseconds: ms);
        await tester.pump();
        final words = highlightedHits(tester).where((h) => h.lyricLine != null);
        expect(words.map((h) => h.note.lyrics[h.lyricLine]!.text), [expected]);
      }
      clock.value = timeline.duration;
      await tester.pump();
      expect(highlightedHits(tester), isEmpty);
    });
  }
}
