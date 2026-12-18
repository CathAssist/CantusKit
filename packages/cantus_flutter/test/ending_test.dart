import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Canvas implements ScoreCanvas {
  final labels = <String>[];
  final lines = <(Offset, Offset)>[];
  @override
  void drawText(TextPainter painter, Offset origin) {
    final text = painter.text!.toPlainText();
    if (text == '1.' || text == '2.') labels.add(text);
  }

  @override
  void drawLine(Offset a, Offset b, Paint paint) => lines.add((a, b));
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const rest = '<note><rest/><duration>1</duration><type>quarter</type></note>';
  final bars =
      '''<measure><attributes><divisions>1</divisions></attributes>$rest</measure>
 <measure><barline location="left"><ending number="1" type="start"/></barline>${rest * 10}</measure>
 <measure>$rest<barline><ending number="1" type="stop"/><repeat direction="backward"/></barline></measure>
 <measure><barline location="left"><ending number="2" type="start"/></barline>
 $rest<barline><ending number="2" type="discontinue"/></barline></measure>''';
  final score = readMusicXml(
    '<score-partwise><part id="P">$bars</part><part id="Q">$bars</part></score-partwise>',
  );

  test('hidden starts leave playback intact and visible parts still print', () {
    final hidden = bars.replaceAll(
      'type="start"',
      'type="start" print-object="no"',
    );
    for (final other in [hidden, bars]) {
      final s = readMusicXml(
        '<score-partwise><part id="P">$hidden</part><part id="Q">$other</part></score-partwise>',
      );
      expect(Timeline(s).visits.map((v) => v.measure), [0, 1, 2, 0, 3]);
      final ink = _Canvas();
      for (final row in JianpuLayout(s, width: 210).systems) {
        JianpuSystemPainter(row).draw(ink);
      }
      expect(ink.labels, other == hidden ? isEmpty : ['1.', '2.']);
    }
  });
  for (final staff in [false, true]) {
    for (final width in [210.0, 1200.0]) {
      test('ending brackets staff=$staff width=$width', () {
        expect(Timeline(score).visits.map((v) => v.measure), [0, 1, 2, 0, 3]);
        final List<ScoreSystem> rows = staff
            ? StaffLayout(score, width: width).systems
            : JianpuLayout(score, width: width).systems;
        expect(rows.length, width == 210 ? greaterThan(1) : 1);
        final canvas = _Canvas();
        for (final row in rows) {
          if (row is StaffSystem) {
            StaffSystemPainter(row).draw(canvas);
          } else {
            JianpuSystemPainter(row as JianpuSystem).draw(canvas);
          }
        }
        expect(canvas.labels, ['1.', '2.']);
        final roofs = canvas.lines.where((l) => l.$1.dy == l.$2.dy);
        expect(
          roofs.length,
          rows.where((r) => r.lastMeasure >= 1).length +
              rows
                  .where((r) => r.firstMeasure <= 2 && r.lastMeasure == 3)
                  .length,
        );
        expect(
          canvas.lines.where(
            (l) =>
                l.$1.dx == l.$2.dx &&
                roofs.any((r) => r.$1 == l.$1 || r.$2 == l.$1),
          ),
          hasLength(3),
        );
      });
    }
  }
}
