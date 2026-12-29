import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Canvas implements ScoreCanvas {
  final marks = <(int, Offset)>[];
  final tenutos = <Rect>[];
  final arcStarts = <Offset>[];

  ScoreSystem draw(Score score, bool staff) {
    if (staff) {
      final system = StaffLayout(score, width: 340).systems.single;
      StaffSystemPainter(system).draw(this);
      return system;
    }
    final system = JianpuLayout(score, width: 340).systems.single;
    JianpuSystemPainter(system).draw(this);
    return system;
  }

  @override
  void drawPath(ScorePath path, Paint paint) {
    if (paint.style != PaintingStyle.stroke) return;
    path.replay(
      addRect: (_) {},
      moveTo: (x, y) => arcStarts.add(Offset(x, y)),
      lineTo: (_, _) {},
      cubicTo: (_, _, _, _, _, _) {},
      close: () {},
    );
  }

  @override
  void drawText(TextPainter painter, Offset origin) {
    final code = painter.text!.toPlainText().runes.first;
    if (code == 0xe4a4 ||
        code == 0xe4a5 ||
        code >= 0xe4c0 && code <= 0xe4c9 ||
        code >= 0xe566 && code <= 0xe56d) {
      final baseline = origin.translate(
        0,
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      );
      marks.add((code, baseline));
      if (code == 0xe4a4 || code == 0xe4a5) {
        // Bravura's tenuto ink spans x = -1..338 and y = 0..±48 per em.
        final unit = painter.text!.style!.fontSize! / 1000;
        tenutos.add(
          baseline.translate(-unit, code == 0xe4a4 ? -48 * unit : 0) &
              Size(339 * unit, 48 * unit),
        );
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml('''<score-partwise><part id="P">
  <measure><attributes><divisions>1</divisions></attributes>
  <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration>
  <notations><fermata/><ornaments><inverted-mordent/></ornaments></notations>
  <lyric><text>one</text></lyric></note>
  <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration>
  <notations><fermata/></notations></note>
  <note><rest/><duration>2</duration><notations>
  <fermata type="inverted"/><ornaments><mordent placement="below"/></ornaments>
  </notations></note></measure></part></score-partwise>''');
  for (final staff in [false, true]) {
    test(
      '${staff ? "Staff" : "Jianpu"} stacks marks once per chord and rest',
      () {
        final canvas = _Canvas();
        final row = canvas.draw(score, staff);
        expect(canvas.marks.map((m) => m.$1), [0xe4c0, 0xe56c, 0xe4c1, 0xe56d]);
        final [fermata, upper, inverted, lower] = canvas.marks
            .map((m) => m.$2.dy)
            .toList();
        expect(upper, inExclusiveRange(0, fermata));
        expect(fermata, lessThan(row.hits.first.rect.center.dy));
        expect(
          inverted,
          greaterThan(
            row.hits.firstWhere((h) => h.note.pitch == null).rect.bottom,
          ),
        );
        expect(
          lower,
          inExclusiveRange(
            inverted,
            row.hits.singleWhere((h) => h.lyricLine != null).rect.top,
          ),
        );
      },
    );
    test('tenuto clears slurs, chord heads and lyrics staff=$staff', () {
      final source = readMusicXml(
        '''<score-partwise><part id="P">
        <measure><attributes><divisions>2</divisions></attributes>
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration>
        <notations><slur type="start"/><articulations><tenuto/></articulations></notations></note>
        <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration>
        <notations><articulations><tenuto placement="above"/></articulations></notations></note>
        <note id="low"><pitch><step>A</step><octave>3</octave></pitch><duration>1</duration>
        <notations><slur type="stop"/><articulations><tenuto placement="below"/></articulations></notations>
        <lyric><text>la</text></lyric></note></measure></part></score-partwise>''',
      );
      final canvas = _Canvas();
      final row = canvas.draw(source, staff);
      expect(canvas.marks.map((m) => m.$1), [0xe4a4, 0xe4a5]);
      final [above, below] = canvas.tenutos;
      for (final hit in row.hits.where((h) => h.tick == 0)) {
        expect(above.center.dx, closeTo(hit.rect.center.dx, .05));
        expect(above.bottom, lessThan(hit.rect.top));
      }
      final low = row.hits.singleWhere(
        (h) => h.note.id == 'low' && h.lyricLine == null,
      );
      expect(below.center.dx, closeTo(low.rect.center.dx, .05));
      expect(below.top, greaterThan(low.rect.bottom));
      final lyric = row.hits.singleWhere((h) => h.lyricLine != null);
      expect(below.bottom, lessThan(lyric.rect.top));
      if (row is JianpuSystem) {
        expect(row.hasNoteMarks, isTrue);
        expect(above.top - canvas.arcStarts.single.dy, greaterThan(1));
      }
    });
  }
}
