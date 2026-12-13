// Run with flutter test --dart-define=OUT=build/previews tool/render_advent.dart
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const staff = bool.fromEnvironment('STAFF');
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  setUpAll(() async {
    Directory(_out).createSync(recursive: true);
    await _load('Numbers', _digits);
    await _load('Lyrics', _chinese);
    if (staff) {
      await _load(
        'packages/cantus_flutter/Bravura',
        'assets/bravura/Bravura.otf',
      );
    }
  });

  const separate = !staff && bool.fromEnvironment('PER_VOICE');
  for (final width in [390.0, 820.0, 1024.0]) {
    for (final solo in [true, false]) {
      if (separate && solo) continue;
      final arrangement = separate
          ? 'choir-separate'
          : (solo ? 'melody' : 'choir');
      final name = '${staff ? 'staff-' : ''}$arrangement-${width.toInt()}';
      testWidgets(name, (tester) async {
        final voices = solo ? {score.voices.first} : null;
        const style = JianpuStyle(noteFamily: 'Numbers', lyricFamily: 'Lyrics');
        final padding = EdgeInsets.symmetric(
          horizontal: width > 600 ? 40 : 16,
          vertical: width > 600 ? 32 : 20,
        );
        final key = GlobalKey();
        final timeline = Timeline(score);
        final position = ValueNotifier(timeline.duration);
        addTearDown(position.dispose);
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(Size(width, 6000));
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
                        style: const StaffStyle(
                          noteFamily: 'Numbers',
                          lyricFamily: 'Lyrics',
                        ),
                        scrollController: scroll,
                      )
                    : JianpuView(
                        score: score,
                        voices: voices,
                        lyricMode: separate
                            ? JianpuLyricMode.perVoice
                            : JianpuLyricMode.shared,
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
        final height = (tester.getBottomRight(rows.last).dy + padding.bottom)
            .ceilToDouble();
        final ranges = tester
            .widgetList<CustomPaint>(rows)
            .map((w) {
              final (first, last) = switch (w.painter!) {
                StaffSystemPainter(:final system) => (
                  system.firstMeasure,
                  system.lastMeasure,
                ),
                JianpuSystemPainter(:final system) => (
                  system.firstMeasure,
                  system.lastMeasure,
                ),
                _ => throw StateError('Unexpected painter'),
              };
              return '${first + 1}-${last + 1}';
            })
            .join(', ');
        await tester.binding.setSurfaceSize(Size(width, height));
        await tester.pumpAndSettle();
        expect(scroll.position.maxScrollExtent, closeTo(0, 1));
        expect(tester.takeException(), isNull);
        debugPrint('$name ${width}x$height    $ranges');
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
        if (width == 390 && (!solo || staff)) {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          await tester.pumpAndSettle();
          await save('$name-screen');
          position.value = const Duration(milliseconds: 3500);
          await tester.pump();
          await save('$name-active');
        }
      });
    }
  }
}
