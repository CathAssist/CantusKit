// System font files are read locally, never packaged with CantusKit.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/previews');
const _digits = String.fromEnvironment(
  'DIGITS',
  defaultValue: '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
);
const _chinese = String.fromEnvironment(
  'CJK',
  defaultValue: '/System/Library/Fonts/Hiragino Sans GB.ttc',
);

Future<void> _load(String family, String path) async {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  await (FontLoader(family)..addFont(Future.value(data))).load();
}

/// Run from a sample's flutter test entrypoint. A null selection shows all voices.
/// For long scores, [screenBars] captures individual viewports at the first
/// visit to each one-based bar instead of creating a single oversized bitmap.
void renderPreviews(
  Score score, {
  required Map<String, Set<Voice>?> arrangements,
  required bool staff,
  int octaveShift = 0,
  JianpuLyricMode lyricMode = JianpuLyricMode.automatic,
  PerformancePlan? plan,
  Duration highlightAt = const Duration(milliseconds: 3500),
  List<int> screenBars = const [],
}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  final timeline = Timeline(score, plan: plan);
  setUpAll(() async {
    Directory(_out).createSync(recursive: true);
    await _load('Numbers', _digits);
    await _load('Lyrics', _chinese);
    // Both notations use the music font for missing chord accidentals.
    await _load(
      'packages/cantus_flutter/Bravura',
      'assets/bravura/Bravura.otf',
    );
  });

  final previews = [
    for (final width in [390.0, 820.0, 1024.0])
      if (screenBars.isEmpty)
        (width, null)
      else
        for (final bar in screenBars) (width, bar),
  ];
  for (final (width, bar) in previews) {
    for (final entry in arrangements.entries) {
      final arrangement = entry.key;
      final voices = entry.value;
      final prefix = '${staff ? 'staff-' : ''}$arrangement-${width.toInt()}';
      final name = bar == null ? prefix : '$prefix-m$bar';
      testWidgets(name, (tester) async {
        final style = JianpuStyle(
          octaveShift: octaveShift,
          noteFamily: 'Numbers',
          lyricFamily: 'Lyrics',
        );
        final padding = EdgeInsets.symmetric(
          horizontal: width > 600 ? 40 : 16,
          vertical: width > 600 ? 32 : 20,
        );
        final key = GlobalKey();
        final position = ValueNotifier(
          bar == null
              ? timeline.duration
              : timeline.visits.firstWhere((v) => v.measure == bar - 1).start,
        );
        addTearDown(position.dispose);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final screenHeight = width > 600 ? 1100.0 : 844.0;
        final viewport = Size(width, bar == null ? 6000 : screenHeight);
        await tester.binding.setSurfaceSize(viewport);
        await tester.pumpWidget(
          Localizations(
            locale: const Locale('zh'),
            delegates: const [DefaultWidgetsLocalizations.delegate],
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: const Color(0xffffffff),
                child: staff
                    ? StaffView(
                        score: score,
                        voices: voices,
                        timeline: timeline,
                        position: position,
                        padding: padding,
                        lyricMode: lyricMode,
                        style: const StaffStyle(
                          noteFamily: 'Numbers',
                          lyricFamily: 'Lyrics',
                        ),
                        scrollController: scroll,
                      )
                    : JianpuView(
                        score: score,
                        voices: voices,
                        lyricMode: lyricMode,
                        timeline: timeline,
                        position: position,
                        style: style,
                        padding: padding,
                        scrollController: scroll,
                      ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rows = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              (w.painter is JianpuSystemPainter ||
                  w.painter is StaffSystemPainter),
        );
        final ranges = <String>[];
        var targetVisible = false;
        for (final row in tester.widgetList<CustomPaint>(rows)) {
          final ScoreSystem<ScoreHit> system = switch (row.painter!) {
            StaffSystemPainter(:final system) => system,
            JianpuSystemPainter(:final system) => system,
            _ => throw StateError('Unexpected painter'),
          };
          final first = system.firstMeasure + 1, last = system.lastMeasure + 1;
          ranges.add('$first-$last');
          if (bar != null && first <= bar && bar <= last) {
            final bounds = tester.getRect(find.byWidget(row));
            targetVisible |= bounds.overlaps(Offset.zero & viewport);
          }
        }
        var height = viewport.height;
        if (bar == null) {
          height = (tester.getBottomRight(rows.last).dy + padding.bottom)
              .ceilToDouble();
          await tester.binding.setSurfaceSize(Size(width, height));
          await tester.pumpAndSettle();
          expect(scroll.position.maxScrollExtent, closeTo(0, 1));
        } else {
          expect(
            targetVisible,
            isTrue,
            reason: 'bar $bar is outside the viewport',
          );
        }
        expect(tester.takeException(), isNull);
        debugPrint('$name ${width}x$height    ${ranges.join(', ')}');
        Future<void> save(String file) async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(
              pixelRatio: width > 600 ? 1.5 : 2,
            );
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            File(
              '$_out/$file.png',
            ).writeAsBytesSync(bytes.buffer.asUint8List());
            image.dispose();
          });
          expect(File('$_out/$file.png').lengthSync(), greaterThan(10000));
        }

        await save(name);
        if (bar == null && (voices == null || staff)) {
          await tester.binding.setSurfaceSize(Size(width, screenHeight));
          await tester.pumpAndSettle();
          if (width == 390) await save('$name-screen');
          position.value = highlightAt;
          await tester.pumpAndSettle();
          await save('$name-active');
        }
      });
    }
  }
}
