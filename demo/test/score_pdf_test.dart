import 'dart:convert';
import 'dart:io';

import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/score_pdf.dart';
import 'package:cantus_demo/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Studio sample(String name) => Studio(
  Document.read(
    name == 'advent' ? '将临期进堂咏和声.musicxml' : '父亲啊父亲.musicxml',
    File('assets/$name.musicxml').readAsStringSync(),
    example: true,
  ),
  (_, _) => fail('Printing should not need audio'),
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final window = binding.platformDispatcher.views.first;

  setUpAll(() async {
    await (FontLoader(
      'DemoSans',
    )..addFont(rootBundle.load('assets/DemoSans.otf'))).load();
    await (FontLoader('packages/cantus_flutter/Bravura')..addFont(
          rootBundle.load('packages/cantus_flutter/assets/bravura/Bravura.otf'),
        ))
        .load();
  });

  test('pagination never separates the heading or splits a voice group', () {
    expect(paginate([80, 50, 50, 200, 90], 100, 40), [
      (start: 0, end: 1, scale: 100 / 120, height: 100.0),
      (start: 1, end: 3, scale: 1.0, height: 100.0),
      (start: 3, end: 4, scale: .5, height: 100.0),
      (start: 4, end: 5, scale: 1.0, height: 90.0),
    ]);
    expect(paginate([], 100, 40), isEmpty);
  });

  test('a replaced document is cancelled and hidden voices cannot create a blank PDF', () async {
    final studio = sample('father');
    addTearDown(studio.dispose);
    var cancelled = false;
    final export = scorePdf(studio, window, cancelled: () => cancelled);
    cancelled = true;
    expect(await export, isNull);
    for (final voice in studio.doc.voices) {
      studio.control.setVisible(voice, false);
    }
    await expectLater(
      scorePdf(studio, window, cancelled: () => false),
      throwsUnsupportedError,
    );
  });

  test(
    'a single visible staff stays selected while the PDF is rendering',
    () async {
      final studio = sample('advent')..staff = true;
      addTearDown(studio.dispose);
      final others = studio.doc.voices.skip(1);
      for (final voice in others) {
        studio.control.setVisible(voice, false);
      }
      final export = scorePdf(studio, window, cancelled: () => false);
      for (final voice in others) {
        studio.control.setVisible(voice, true);
      }
      final source = latin1.decode((await export)!);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(source), hasLength(1));
    },
  );

  for (final staff in [false, true]) {
    final name = staff ? 'advent' : 'father';
    test(
      'renders a complete ${staff ? "staff" : "numbered"} PDF without a viewport',
      () async {
        final studio = sample(name)..staff = staff;
        addTearDown(studio.dispose);
        final bytes = (await scorePdf(studio, window, cancelled: () => false))!;
        final source = latin1.decode(bytes);
        expect(source, startsWith('%PDF-'));
        expect(source.trim(), endsWith('%%EOF'));
        final count = RegExp(r'/Type\s*/Page\b').allMatches(source).length;
        expect(count, staff ? greaterThan(1) : 1);
        // Latin-1 preserves byte offsets. Decode the emitted image streams
        // to catch mismatched filters, truncated pages and blank output.
        final images = RegExp(r'/Subtype\s*/Image\b([^>]*)>>\s*stream\r?\n')
            .allMatches(source);
        expect(images, hasLength(count));
        for (final image in images) {
          final dict = image[1]!;
          expect(dict, contains('/DeviceGray'));
          expect(dict, contains('/FlateDecode'));
          int field(String key) =>
              int.parse(RegExp('/$key\\s+(\\d+)').firstMatch(dict)![1]!);
          final data = bytes.sublist(image.end, image.end + field('Length'));
          final pixels = zlib.decode(data);
          expect(pixels.length, field('Width') * field('Height'));
          expect(pixels.any((v) => v < 128), isTrue);
          expect(pixels.contains(255), isTrue);
        }
        const out = String.fromEnvironment('PDF_OUT');
        if (out.isNotEmpty) File('$out/$name.pdf').writeAsBytesSync(bytes);
      },
    );
  }
}
