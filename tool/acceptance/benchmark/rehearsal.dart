// Time actual view switches, including mounting, scrolling and painting. Keep
// the standalone cold-start measurement in long_score.dart in a fresh process.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/cantus_flutter/test/highlighted_hits.dart';
import 'long_score.dart' show expand;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('switch notation and repaint at the end of a long score', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final source = expand(
      await rootBundle.loadString('assets/morning.musicxml'),
    );
    final score = readMusicXml(source);
    final timeline = Timeline(
      score,
      plan: PerformancePlan.verses(score, ['1', '2']),
    );
    final position = ValueNotifier(timeline.visits.last.start);
    addTearDown(position.dispose);
    final results = <String, List<int>>{};
    for (var i = 0; i < 6; i++) {
      for (final staff in [false, true]) {
        final name = staff ? 'staff' : 'jianpu';
        final watch = Stopwatch()..start();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: staff
                ? StaffView(
                    score: score,
                    timeline: timeline,
                    position: position,
                  )
                : JianpuView(
                    score: score,
                    timeline: timeline,
                    position: position,
                  ),
          ),
        );
        await tester.pumpAndSettle();
        final key = i == 0 ? 'first' : 'switch';
        (results['${name}_$key'] ??= []).add(watch.elapsedMicroseconds);
        expect(
          highlightedHits(tester)
              .singleWhere((h) => h.lyricLine == '2')
              .measure,
          score.measures.length - 1,
        );
        final layers = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              (w.painter is StaffSystemPainter ||
                  w.painter is JianpuSystemPainter),
        );
        final painter = tester.widget<CustomPaint>(layers.last).painter!;
        final size = tester.getSize(layers.last);
        watch.reset();
        for (var j = 0; j < 50; j++) {
          final recorder = ui.PictureRecorder();
          painter.paint(Canvas(recorder), size);
          recorder.endRecording().dispose();
        }
        (results['${name}_paint50'] ??= []).add(watch.elapsedMicroseconds);
      }
    }
    // A width change forces new line breaks. Include placement of the
    // first and last visible systems; do not accidentally walk every row.
    for (final width in [340.0, 360.0, 380.0, 400.0, 420.0]) {
      for (final staff in [false, true]) {
        final name = staff ? 'staff' : 'jianpu';
        final watch = Stopwatch()..start();
        final List<ScoreSystem> systems = staff
            ? StaffLayout(score, width: width).systems
            : JianpuLayout(score, width: width).systems;
        final hits = systems.first.hits.length + systems.last.hits.length;
        (results['${name}_width'] ??= []).add(watch.elapsedMicroseconds);
        expect(hits, greaterThan(0));
        expect(systems.last.lastMeasure, score.measures.length - 1);
      }
    }
    // Isolate delivery to the mounted overlay, without pumping GPU frames.
    for (var trial = 0; trial < 9; trial++) {
      final watch = Stopwatch()..start();
      for (var tick = 0; tick < 100000; tick++) {
        position.value = Duration(milliseconds: tick * 15);
      }
      (results['ticks_100000'] ??= []).add(watch.elapsedMicroseconds);
    }
    await tester.pump();
    debugPrint(
      jsonEncode({
        'measures': score.measures.length,
        'elapsed_us': results,
        'peak_rss_bytes': ProcessInfo.maxRss,
      }),
    );
  });
}
