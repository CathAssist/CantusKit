import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

// Replay the actual overlay of each mounted system, including the last row.
Iterable<ScoreHit> highlightedHits(WidgetTester tester) sync* {
  final rows = find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        (w.painter is JianpuSystemPainter || w.painter is StaffSystemPainter),
  );
  for (final row in rows.evaluate()) {
    final ScoreSystem<ScoreHit> system =
        switch ((row.widget as CustomPaint).painter!) {
          JianpuSystemPainter(:final system) => system,
          StaffSystemPainter(:final system) => system,
          _ => throw StateError('Unexpected score painter'),
        };
    final stack = find
        .ancestor(of: find.byWidget(row.widget), matching: find.byType(Stack))
        .first;
    final overlay = find
        .descendant(of: stack, matching: find.byType(CustomPaint))
        .last;
    final canvas = TestRecordingCanvas();
    tester.widget<CustomPaint>(overlay).painter!.paint(canvas, system.size);
    for (final call in canvas.invocations) {
      if (call.invocation.memberName != #drawRRect) continue;
      final box = call.invocation.positionalArguments.first as RRect;
      yield system.hits.singleWhere((h) => box.contains(h.rect.center));
    }
  }
}
