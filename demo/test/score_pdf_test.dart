import 'dart:convert';
import 'dart:io';

import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/score_pdf.dart';
import 'package:cantus_demo/studio.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

Studio sample(String name) => Studio(
  Document.read(
    name == 'advent' ? '将临期进堂咏和声.musicxml' : '父亲啊父亲.musicxml',
    fixture(name),
    example: true,
  ),
  (_, _) => fail('Printing should not need audio'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader(
      'NotoSansSC-Subset',
    )..addFont(rootBundle.load('assets/NotoSansSC-Subset.ttf'))).load();
    await (FontLoader('packages/cantus_flutter/Bravura')..addFont(
          rootBundle.load('packages/cantus_flutter/assets/bravura/Bravura.otf'),
        ))
        .load();
  });

  test('a replaced document is cancelled and hidden voices cannot create a blank PDF', () async {
    final studio = sample('father');
    addTearDown(studio.dispose);
    var cancelled = false;
    final export = scorePdf(studio, cancelled: () => cancelled);
    cancelled = true;
    expect(await export, isNull);
    for (final voice in studio.doc.voices) {
      studio.control.setVisible(voice, false);
    }
    await expectLater(
      scorePdf(studio, cancelled: () => false),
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
      final export = scorePdf(studio, cancelled: () => false);
      for (final voice in others) {
        studio.control.setVisible(voice, true);
      }
      final source = latin1.decode((await export)!);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(source), hasLength(1));
    },
  );

  test('staff PDF prints only the selected shared lyrics', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // Only the second voice needs a glyph outside the demo font subset.
    String part(String id, String word) =>
        '<part id="$id"><measure><attributes><divisions>1</divisions></attributes>'
        '<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>'
        '<lyric><text>$word</text></lyric></note></measure></part>';
    final xml =
        '<score-partwise>${part("a", "亲")}${part("b", "親")}</score-partwise>';
    final studio = Studio(
      Document.read('duet.musicxml', xml),
      (_, _) => fail('Unexpected audio'),
    )..staff = true;
    addTearDown(studio.dispose);
    Future<bool> printsSecondVoice() async {
      final bytes = (await scorePdf(studio, cancelled: () => false))!;
      return RegExp(r'/Subtype\s*/Image\b').hasMatch(latin1.decode(bytes));
    }

    studio.lyrics = JianpuLyricMode.shared;
    expect(await printsSecondVoice(), isFalse);
    studio.control.followVoice = studio.doc.voices.last;
    expect(await printsSecondVoice(), isTrue);
    studio.control.followVoice = studio.doc.voices.first;
    studio.lyrics = JianpuLyricMode.perVoice;
    expect(await printsSecondVoice(), isTrue);
  });

  test('a missing character is reused without flattening the page', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final xml = fixture('father').replaceFirst('父亲啊父亲', '父親啊父親');
    final studio = Studio(
      Document.read('rare.musicxml', xml),
      (_, _) => fail('Unexpected audio'),
    );
    addTearDown(studio.dispose);
    final source = latin1.decode(
      (await scorePdf(studio, cancelled: () => false))!,
    );
    expect(source.contains('/ToUnicode'), isTrue);
    // A single glyph and its alpha mask, even when the character repeats.
    expect(RegExp(r'/Subtype\s*/Image\b').allMatches(source), hasLength(2));
  });

  for (final staff in [false, true]) {
    final name = staff ? 'advent' : 'father';
    test(
      'renders a complete ${staff ? "staff" : "numbered"} PDF without a viewport',
      () async {
        final studio = sample(name)..staff = staff;
        addTearDown(studio.dispose);
        final bytes = (await scorePdf(studio, cancelled: () => false))!;
        final source = latin1.decode(bytes);
        expect(source, startsWith('%PDF-'));
        expect(source.trim(), endsWith('%%EOF'));
        final count = RegExp(r'/Type\s*/Page\b').allMatches(source).length;
        expect(count, staff ? greaterThan(1) : 1);
        expect(source, isNot(contains(RegExp(r'/Subtype\s*/Image\b'))));
        expect(source, contains('/ToUnicode'));
        expect(source, contains('/FontFile2'));
        expect(source, contains('NotoSansSC-Subset'));
        if (staff) expect(source, contains('CantusMusic'));
        expect(bytes.length, lessThan(500000));
        const out = String.fromEnvironment('PDF_OUT');
        if (out.isNotEmpty) File('$out/$name.pdf').writeAsBytesSync(bytes);
      },
    );
  }
}
