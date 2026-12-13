import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

String _mark(String root, int tick) =>
    '<harmony><root><root-step>$root</root-step></root>'
    '<kind>minor</kind><offset>$tick</offset></harmony>';

String _part(String id, String marks) =>
    '<part id="$id"><measure><attributes><divisions>4</divisions></attributes>'
    '$marks<note><pitch><step>C</step><octave>4</octave></pitch>'
    '<duration>16</duration><type>whole</type></note></measure></part>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml('''<score-partwise>
    ${_part('A', _mark('C', 0) + _mark('G', 3))}
    ${_part('B', _mark('C', 0) + _mark('D', 3))}
    </score-partwise>''');

  for (final staff in [false, true]) {
    List<ScoreSystem<ScoreHit>> layout(
      Score source, {
      Set<Voice>? voices,
      bool show = true,
      double width = 550,
    }) => staff
        ? StaffLayout(
            source,
            width: width,
            voices: voices,
            style: StaffStyle(showHarmonies: show),
          ).systems
        : JianpuLayout(
            source,
            width: width,
            voices: voices,
            style: JianpuStyle(showHarmonies: show),
          ).systems;

    test(
      '${staff ? "Staff" : "Jianpu"} shares visible symbols at a silent tick',
      () {
        final row = layout(score).single;
        final labels = row.harmonies;
        expect(labels.map((l) => l.text), ['Cm', 'Gm', 'Dm']);
        expect(labels[1].tick, 3);
        expect(labels[1].rect.center.dx, greaterThan(labels[0].rect.center.dx));
        expect(labels[1].rect.center.dx, labels[2].rect.center.dx);
        expect(labels[1].rect.bottom, lessThan(labels[2].rect.top));
        expect(row.hits.where((h) => h.tick == 3), isEmpty);
        expect(row.hitTest(labels[1].rect.center), isNull);

        final canvas = TestRecordingCanvas();
        if (row is StaffSystem) {
          StaffSystemPainter(row).paint(canvas, row.size);
        } else {
          JianpuSystemPainter(row as JianpuSystem).paint(canvas, row.size);
        }
        expect(
          canvas.invocations.where(
            (i) => i.invocation.memberName == #drawRRect,
          ),
          hasLength(3),
        );
        final single = layout(score, voices: {score.voices.last}).single;
        expect(single.harmonies.map((l) => l.text), ['Cm', 'Dm']);
        final hidden = layout(score, show: false).single;
        expect(hidden.size.height, lessThan(row.size.height));
        expect(hidden.harmonies, isEmpty);
        expect(
          hidden.hits.map((h) => h.note.id),
          row.hits.map((h) => h.note.id),
        );
      },
    );

    test('${staff ? "Staff" : "Jianpu"} fits a slash chord at phone zoom', () {
      const mark = '''<harmony>
        <root><root-step>B</root-step><root-alter>-1</root-alter></root>
        <kind>half-diminished</kind>
        <bass><bass-step>D</bass-step><bass-alter>-1</bass-alter></bass>
      </harmony>''';
      final s = readMusicXml(
        '<score-partwise>${_part("P", mark)}</score-partwise>',
      );
      const width = 288.0;
      final List<ScoreSystem<ScoreHit>> rows = staff
          ? StaffLayout(s, width: width, scale: 2.5).systems
          : JianpuLayout(s, width: width, scale: 2.5).systems;
      final label = rows.first.harmonies.single;
      expect(label.text, 'B♭m7♭5/D♭');
      expect(label.rect.left, greaterThanOrEqualTo(0));
      expect(label.rect.right, lessThanOrEqualTo(width));
      expect(label.rect.bottom, lessThan(rows.first.hits.first.rect.top));
    });

    test('${staff ? "Staff" : "Jianpu"} keeps offsets across forced wraps', () {
      final marks = List.generate(16, (i) => _mark('E', i)).join();
      final long = readMusicXml(
        '<score-partwise>${_part("P", marks)}</score-partwise>',
      );
      final rows = layout(long, width: 144);
      expect(rows.length, greaterThan(1));
      expect(
        rows.expand((r) => r.harmonies).map((h) => h.tick),
        List.generate(16, (i) => i),
      );
      for (final row in rows) {
        var end = 0.0;
        for (final label in row.harmonies) {
          expect(label.rect.left, greaterThan(end));
          expect(label.rect.right, lessThan(row.size.width));
          end = label.rect.right;
        }
      }
    });
  }
}
