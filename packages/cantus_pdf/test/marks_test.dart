import 'dart:convert';
import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_pdf/cantus_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the print subset has all note mark glyphs', () async {
    final data = await rootBundle.load(
      'packages/cantus_pdf/assets/CantusMusic.ttf',
    );
    final font = PdfTtfFont(PdfDocument(), data);
    for (final code in [
      for (var c = 0xe220; c <= 0xe222; c++) c,
      for (var c = 0xe4a0; c <= 0xe4a5; c++) c,
      0xe4ce,
      for (var c = 0xe4c0; c <= 0xe4c9; c++) c,
      0xe566,
      0xe567,
      0xe568,
      0xe56c,
      0xe56d,
    ]) {
      expect(
        font.isRuneSupported(code),
        isTrue,
        reason: code.toRadixString(16),
      );
    }
  });

  for (final staff in [false, true]) {
    test('tenuto alone loads the vector music font staff=$staff', () async {
      final score = readMusicXml('''<score-partwise><part id="P">
        <measure><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration>
        <notations><articulations><tenuto/></articulations></notations></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration>
        <notations><articulations><tenuto placement="below"/></articulations></notations></note>
        </measure></part></score-partwise>''');
      final bytes = await renderScorePdf(CantusController(score), staff: staff);
      final source = latin1.decode(bytes!);
      expect(source, contains('CantusMusic'));
      expect(RegExp(r'/Subtype\s*/Image\b').hasMatch(source), isFalse);
    });

    test(
      'native directions and articulations remain vector staff=$staff',
      () async {
        final score = readMusicXml(
          File('../../testdata/support/navigation.musicxml').readAsStringSync(),
        );
        final bytes = await renderScorePdf(
          CantusController(score),
          staff: staff,
        );
        final source = latin1.decode(bytes!);
        expect(source, contains('CantusMusic'));
        expect(RegExp(r'/Subtype\s*/Image\b').hasMatch(source), isFalse);
      },
    );
  }

  test('numbered notation embeds vector fermatas and ornaments', () async {
    final score = readMusicXml('''<score-partwise><part id="P">
      <measure><attributes><divisions>1</divisions></attributes>
      <note><rest/><duration>1</duration><notations>
      <fermata/><ornaments><inverted-mordent/></ornaments>
      </notations></note></measure></part></score-partwise>''');
    final bytes = await renderScorePdf(CantusController(score));
    final source = latin1.decode(bytes!);
    expect(source, contains('CantusMusic'));
    expect(RegExp(r'/Subtype\s*/Image\b').hasMatch(source), isFalse);
  });
}
