import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_playback/cantus_playback.dart';

/// The rehearsal host supplies the organ written into morning.musicxml.
InstrumentBank rehearsalBank() =>
    InstrumentBank(programs: {20: const _Organ()});

final class _Organ implements PlaybackInstrument {
  const _Organ();

  static const _levels = [.68, .32, .135, .092, .054, .032, .017, .009];

  @override
  void render(Float64List mono, int rate, double hz, int offset, int velocity) {
    for (var i = 0; i < mono.length; i++) {
      final t = (offset + i) / rate;
      final phase = 2 * math.pi * hz * t;
      var sample = 0.0;
      for (var n = 1; n <= _levels.length && n * hz <= rate * .47; n++) {
        sample += _levels[n - 1] * math.sin(n * phase + (n - 1) * 1.27);
      }
      if (hz * 2.003 <= rate * .47) {
        sample += .085 * math.sin(2.003 * phase + .7);
      }
      if (hz * 3 <= rate * .47) {
        sample += .09 * math.exp(-39 * t) * math.sin(3 * phase + 1.2);
      }
      mono[i] = sample * math.min(1, t / .035);
    }
  }
}
