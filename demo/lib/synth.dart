import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_synthesis.dart';

// A short, looped waveform demonstrates the sample bank alongside the
// built-in piano and organ. One 100-frame cycle at 44.1 kHz is A = 441 Hz.
final _bank = InstrumentBank(
  programs: {
    74: SampleInstrument(
      Float32List.fromList(
        List.generate(100, (i) {
          final t = 2 * math.pi * i / 100;
          return .76 * math.sin(t) +
              .14 * math.sin(2 * t) +
              .06 * math.sin(3 * t);
        }),
      ),
      sampleRate: 44100,
      rootHz: 441,
      loopStart: 0,
    ),
  },
);

class Sound {
  final Map<Voice, int> programs = {};
  int transpose = 0;
  double ambience = .16;
  double speed = 1;
  double volume = .8;

  CantusRenderer renderer(CantusController control, {bool export = false}) {
    return CantusRenderer(
      control,
      sampleRate: export ? 44100 : 22050,
      bank: _bank,
      programs: programs,
      ambience: ambience,
      transpose: transpose,
      // just_audio applies rate and gain live to the preview.
      speed: export ? speed : 1,
      masterGain: export ? volume : 1,
    );
  }
}

const maxWaveBytes = 128 << 20;

/// Yield regularly so the host can paint, import another score or cancel.
Future<Uint8List?> waveBytes(
  CantusRenderer renderer,
  bool Function() cancelled,
) async {
  if (renderer.frameCount * 4 > maxWaveBytes) {
    throw UnsupportedError('WAV 超过 128 MiB，请在演唱路线中缩短选段。');
  }
  final bytes = BytesBuilder(copy: false);
  var blocks = 0;
  await for (final block in renderWave(renderer)) {
    if (cancelled()) return null;
    bytes.add(block);
    if (++blocks % 32 == 0) await Future<void>.delayed(Duration.zero);
  }
  return cancelled() ? null : bytes.takeBytes();
}
