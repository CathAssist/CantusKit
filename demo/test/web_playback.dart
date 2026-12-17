// Use the isolated headless Chrome launcher in demo/README.md for autoplay.
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_demo/playback.dart';
import 'package:cantus_demo/synth.dart';
import 'package:cantus_demo/web_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

Future<void> waitForState(web.AudioContext context, String state) async {
  for (var i = 0; i < 100 && context.state != state; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(context.state, state);
}

void main() {
  test(
    'a starved queue excludes the silent gap from its frame clock',
    () async {
      final context = web.AudioContext(
        web.AudioContextOptions(sampleRate: 44100),
      );
      final output = LocalOutput(context);
      addTearDown(output.close);
      await output.activate();
      final queue = output.factory(44100, 4410, 8820);
      addTearDown(queue.close);
      final block = Float32List(4410 * 2);
      queue.write(block);
      queue.start();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      expect(queue.playedFrames, 4410);
      queue.write(block);
      expect(queue.underruns, 1);
      expect(queue.playedFrames, lessThan(8820));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(queue.playedFrames, 8820);
    },
  );

  test(
    'Web Audio clock survives suspension, seeking, speed and replay',
    () async {
      final score = readMusicXml('''
      <score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration></note>
      </measure></part></score-partwise>
    ''');
      final context = web.AudioContext(
        web.AudioContextOptions(sampleRate: 44100),
      );
      final p = Playback(
        CantusController(score),
        Sound()..programs[score.voices.single] = 53,
        output: LocalOutput(context),
      );
      addTearDown(p.dispose);
      p.prepare();
      final start = context.currentTime;
      await p.toggle();
      expect(p.error, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 650));
      expect(p.position.value.inMilliseconds, greaterThan(300));
      expect(
        p.position.value.inMilliseconds,
        lessThanOrEqualTo((context.currentTime - start) * 1000 + 1),
      );
      await context.suspend().toDart;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final frozen = p.position.value;
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(p.position.value, frozen);
      expect(p.playing, isTrue);
      await context.resume().toDart;
      p.pause();
      await waitForState(context, 'suspended');
      await p.toggle();
      p.pause();
      // Resume immediately, even if the preceding suspend is still pending.
      const target = Duration(milliseconds: 2100);
      p.seek(target);
      p.setSpeed(1.5);
      final resumed = context.currentTime;
      await p.toggle();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      final delta = (p.position.value - target).inMilliseconds;
      expect(delta, greaterThan(350));
      expect(
        delta,
        lessThanOrEqualTo((context.currentTime - resumed) * 1500 + 1),
      );
      p.seek(const Duration(milliseconds: 3800));
      for (var i = 0; i < 150 && p.playing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(p.position.value, p.duration);
      expect(p.playing, isFalse);
      await waitForState(context, 'suspended');
      await p.toggle();
      expect(p.position.value, lessThan(target));
      await p.close();
      expect(context.state, 'closed');
    },
  );
}
