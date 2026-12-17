// Optional local MXL smoke test. The source score stays outside the repository.
import 'dart:convert';

import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/studio.dart';
import 'package:cantus_demo/synth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('long MXL streams on the platform output', () async {
    final bytes = base64Decode(const String.fromEnvironment('TEST_MXL'));
    final s = Studio(Document.readBytes('long.mxl', bytes));
    addTearDown(s.dispose);
    // The Chrome launcher mutes the browser. On desktop silence the renderer.
    if (!kIsWeb) s.sound.volume = 0;
    final p = s.player..prepare();
    expect(p.error, isNull);
    expect(
      s.sound.renderer(s.control).frameCount * 4,
      greaterThan(maxWaveBytes),
    );
    debugPrint(
      'measures=${s.doc.score.measures.length} duration=${p.duration}',
    );
    Future<void> checkProgress(Duration from) async {
      for (var i = 0; i < 150; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(p.error, isNull);
        if (p.position.value - from > const Duration(milliseconds: 600)) {
          debugPrint(
            'from=$from now=${p.position.value} measure=${p.current.value.$1!.measure + 1}',
          );
          return;
        }
      }
      fail('Stalled at ${p.position.value}');
    }

    await p.toggle();
    expect(p.error, isNull);
    await checkProgress(Duration.zero);
    final mid = p.duration ~/ 2;
    p.seek(mid);
    await checkProgress(mid);
    p.pause();
    final at = p.position.value;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(p.position.value, at);
    p.setSpeed(1.5);
    await p.toggle();
    await checkProgress(at);
    s.sound.transpose = 2;
    s.configureSound();
    await checkProgress(p.position.value);
    p.seek(p.duration - const Duration(seconds: 1));
    await checkProgress(p.duration - const Duration(seconds: 1));
    for (var i = 0; i < 100 && p.playing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(p.error, isNull);
    expect(p.playing, isFalse);
    expect(p.position.value, p.duration);
    debugPrint('completed at ${p.position.value}');
    await p.toggle();
    await checkProgress(Duration.zero);
    expect(p.position.value, lessThan(mid));
    await p.close();
  });
}
