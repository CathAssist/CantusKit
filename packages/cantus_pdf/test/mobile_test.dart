import 'dart:convert';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_pdf/cantus_pdf.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cantus_pdf/outlines');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test('$platform uses one system outline per distinct character', () async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });
      final seen = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'paths');
        final chars = (call.arguments as List).cast<String>();
        seen.addAll(chars);
        return [for (final _ in chars) 'M10 10L100 10Q500 300 500 700Z'];
      });
      final score = readMusicXml(
        '''<score-partwise><work><work-title>晨光</work-title></work>
        <part id="P"><measure>
        <attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>
        <lyric><text>晨</text></lyric></note></measure></part></score-partwise>''',
      );
      final control = CantusController(score);
      for (final staff in [false, true]) {
        seen.clear();
        final bytes = await renderScorePdf(control, staff: staff);
        final pdf = latin1.decode(bytes!);
        expect(seen.where((c) => c == '晨'), hasLength(1));
        expect(seen, contains('光'));
        expect(pdf.contains('NotoSansSC'), isFalse);
        expect(pdf.contains('/Image '), isFalse);
        expect(RegExp(r'/Subtype\s*/Image\b').hasMatch(pdf), isFalse);
        expect(pdf.contains('CantusMusic'), staff);
      }
    });
  }
}
