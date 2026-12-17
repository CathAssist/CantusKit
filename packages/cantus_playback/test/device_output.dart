// Explicit opt-in because this opens the default output. All samples are silent.
import 'dart:typed_data';

import 'package:cantus_playback/src/device.dart';
import 'package:test/test.dart';

void main() {
  test('cancel a prepared output before starting and open it again', () async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final output = await DeviceOutput.prepare(48000, 4800, 48000);
      output.close();
      output.close();
      expect(output.start, throwsStateError);
    }
  });

  for (final rate in [44100, 48000]) {
    test(
      'native queue freezes on starvation and resumes at $rate Hz',
      () async {
        final capacity = rate ~/ 10;
        final first = capacity ~/ 2;
        final total = first + capacity;
        final output = await DeviceOutput.prepare(rate, capacity, total);
        addTearDown(output.close);
        final block = Float32List(capacity * 2);
        output.write(Float32List(first * 2));
        // A rejected write must not leave a partial block in the queue.
        expect(() => output.write(block), throwsStateError);
        output.start();
        while (output.underruns == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(output.playedFrames, first);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(output.playedFrames, first);

        // A full block now wraps around the end of the ring.
        output.write(block);
        while (output.playedFrames < total) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(output.playedFrames, total);
        expect(() => output.write(Float32List(2)), throwsStateError);
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );
  }
}
