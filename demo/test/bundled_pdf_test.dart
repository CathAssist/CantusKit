import 'dart:convert';

import 'package:cantus_demo/main.dart' show samples;
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/score_pdf.dart';
import 'package:cantus_demo/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
  for (final title in samples.keys) {
    test('both notations of $title contain only vector content', () async {
      final xml = await rootBundle.loadString('assets/scores/$title.musicxml');
      final studio = Studio(
        Document.read('$title.musicxml', xml),
        (_, _) => fail('Unexpected audio'),
      );
      addTearDown(studio.dispose);
      final hasMarks = studio.doc.score.notation.values.any(
        (detail) => detail.marks.isNotEmpty,
      );
      for (final staff in [false, true]) {
        studio.staff = staff;
        final bytes = (await scorePdf(studio, cancelled: () => false))!;
        final source = latin1.decode(bytes);
        expect(
          RegExp(r'/Subtype\s*/Image\b').hasMatch(source),
          isFalse,
          reason: 'staff=$staff',
        );
        expect(source.contains('/ToUnicode'), isTrue);
        expect(source.contains('CantusMusic'), staff || hasMarks);
      }
    });
  }
}
