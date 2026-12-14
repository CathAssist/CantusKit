import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('measure taps cover gaps without stealing note taps', (
    tester,
  ) async {
    final score = readMusicXml(
      File('../cantus_core/example/morning.musicxml').readAsStringSync(),
    );
    for (final staff in [false, true]) {
      final measures = <int>[];
      final notes = <ScoreHit>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: staff
              ? StaffView(
                  score: score,
                  onTap: notes.add,
                  onMeasureTap: measures.add,
                )
              : JianpuView(
                  score: score,
                  onTap: notes.add,
                  onMeasureTap: measures.add,
                ),
        ),
      );
      final row = find
          .byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                (w.painter is StaffSystemPainter ||
                    w.painter is JianpuSystemPainter),
          )
          .first;
      final painter = tester.widget<CustomPaint>(row).painter!;
      final ScoreSystem system = painter is StaffSystemPainter
          ? painter.system
          : (painter as JianpuSystemPainter).system;
      final origin = tester.getTopLeft(row);
      await tester.tapAt(origin + system.hits.first.rect.center);
      expect(notes, hasLength(1));
      expect(measures, isEmpty);
      final gap =
          [
            for (double y = 4; y < system.size.height; y += 6)
              for (double x = 4; x < system.size.width; x += 6) Offset(x, y),
          ].firstWhere(
            (point) =>
                system.hitTest(point) == null &&
                system.measureAt(point) == system.lastMeasure,
          );
      await tester.tapAt(origin + gap);
      expect(measures, [system.lastMeasure]);
      expect(notes, hasLength(1));
    }
  });
}
