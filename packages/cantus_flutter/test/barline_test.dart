import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _rest = '<note><rest/><duration>1</duration><type>quarter</type></note>';
const _double = '<barline><bar-style>light-light</bar-style></barline>';

Score _score({bool wrap = false, bool repeat = false}) =>
    readMusicXml('''<score-partwise><part id="P">
    <measure><attributes><divisions>1</divisions>
    <time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    $_rest<barline><bar-style>regular</bar-style></barline></measure>
    <measure>${repeat ? '<barline location="left"><repeat direction="forward"/></barline>' : ''}
    $_rest${repeat ? '<barline><repeat direction="backward"/></barline>' : _double}</measure>
    <measure>${wrap ? '<attributes><time><senza-misura/></time></attributes>' : ''}
    $_rest${wrap ? '' : '<barline><bar-style>light-heavy</bar-style></barline>'}</measure>
    </part></score-partwise>''');

// Staff rules are filled paths in staff spaces. Numbered rules are strokes
// in logical pixels. Rests avoid note stems in the measured paths.
class _Rules implements ScoreCanvas {
  final lines = <({double x, double width})>[];
  int dots = 0;

  @override
  void drawLine(Offset a, Offset b, Paint paint) {
    if (a.dx == b.dx) lines.add((x: a.dx, width: paint.strokeWidth));
  }

  @override
  void drawPath(ScorePath path, Paint paint) => path.replay(
    addRect: (r) {
      if (r.top == 0 && r.bottom == 4) {
        lines.add((x: r.center.dx, width: r.width));
      }
    },
    moveTo: (_, _) {},
    lineTo: (_, _) {},
    cubicTo: (_, _, _, _, _, _) {},
    close: () {},
  );

  @override
  void drawCircle(Offset center, double radius, Paint paint) => dots++;

  @override
  void drawText(TextPainter painter, Offset origin) {
    if (painter.text!.toPlainText() == '\ue1e7') dots++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final staff in [false, true]) {
    final name = staff ? 'staff' : 'numbered';
    final thin = staff ? .14 : 1.3;
    final heavy = staff ? .32 : 2.3;
    final secondary = staff ? .14 : 1.0;
    final gap = staff ? .56 : 3.6;
    final opening = [if (!staff) thin];

    List<_Rules> render(Score score) {
      final rows = staff
          ? StaffLayout(score, width: 390).systems
          : JianpuLayout(score, width: 390).systems;
      return rows.map((row) {
        final canvas = _Rules();
        if (row is StaffSystem) {
          StaffSystemPainter(row).draw(canvas);
        } else {
          JianpuSystemPainter(row as JianpuSystem).draw(canvas);
        }
        canvas.lines.sort((a, b) => a.x.compareTo(b.x));
        return canvas;
      }).toList();
    }

    void widths(_Rules row, List<double> expected) {
      expect(
        row.lines.map((l) => l.width),
        expected.map((w) => closeTo(w, .001)).toList(),
      );
    }

    for (final wrap in [false, true]) {
      test(
        '$name draws a single double rule ${wrap ? "at a break" : "inline"}',
        () {
          final rows = render(_score(wrap: wrap));
          expect(rows, hasLength(wrap ? 2 : 1));
          widths(rows.first, [
            ...opening,
            thin,
            thin,
            thin,
            if (!wrap) ...[secondary, heavy],
          ]);
          final lines = rows.first.lines;
          final i = opening.length + 1;
          expect(lines[i + 1].x - lines[i].x, closeTo(gap, .001));
          expect(lines[i].x - lines[i - 1].x, greaterThan(gap));
          if (wrap) widths(rows.last, [...opening, secondary, heavy]);
          expect(rows.first.dots, 0);
        },
      );
    }
    test('$name infers a Fine end rule only at a system end', () {
      List<_Rules> fine({bool wrap = false, String style = ''}) {
        final score = readMusicXml('''<score-partwise><part id="P">
        <measure><attributes><divisions>1</divisions>
        <time><beats>1</beats><beat-type>4</beat-type></time></attributes>
        $_rest<sound fine="yes"/>$style</measure>
        <measure>${wrap ? '<attributes><time><senza-misura/></time></attributes>' : ''}
        $_rest<sound dacapo="yes"/></measure></part></score-partwise>''');
        expect(score.daCapoFine, 0);
        return render(score);
      }

      widths(fine().single, [...opening, thin, secondary, heavy]);
      widths(fine(wrap: true).first, [...opening, secondary, heavy]);
      widths(fine(wrap: true, style: _double).first, [...opening, thin, thin]);
      const end = '<barline><bar-style>light-heavy</bar-style></barline>';
      widths(fine(style: end).single, [
        ...opening,
        secondary,
        heavy,
        secondary,
        heavy,
      ]);
    });

    test('$name draws only the relevant repeat side at each system edge', () {
      final score = readMusicXml('''<score-partwise><part id="P">
      <measure><attributes><divisions>1</divisions>
      <time><beats>1</beats><beat-type>4</beat-type></time></attributes>
      $_rest<barline><bar-style>light-light</bar-style><repeat direction="backward"/></barline></measure>
      <measure><barline location="left"><bar-style>heavy-light</bar-style><repeat direction="forward"/></barline>
      <attributes><time><senza-misura/></time></attributes>
      $_rest<barline><repeat direction="backward"/></barline></measure>
      </part></score-partwise>''');
      final [first, last] = render(score);
      widths(first, [heavy, secondary, secondary, heavy]);
      widths(last, [heavy, secondary, secondary, heavy]);
      expect(first.dots, 4);
      expect(last.dots, 4);
    });

    test('$name keeps both repeat directions and the final rule', () {
      final row = render(_score(repeat: true)).single;
      widths(row, [
        ...opening,
        heavy,
        secondary,
        secondary,
        heavy,
        secondary,
        heavy,
      ]);
      expect(row.dots, 4);
    });
  }
}
