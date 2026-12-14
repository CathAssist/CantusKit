import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_synthesis.dart';

class Sound {
  final Map<Voice, int> programs = {};
  int transpose = 0;
  double ambience = .16;
  double speed = 1;
  double volume = .8;
  bool metronome = false;
  double metronomeVolume = .6;

  CantusRenderer renderer(CantusController control, {bool export = false}) {
    return CantusRenderer(
      control,
      sampleRate: export ? 44100 : 22050,
      programs: programs,
      ambience: ambience,
      transpose: transpose,
      // The preview player applies rate and gain live to the preview. Its separate
      // practice click stays out of both voice tracks and WAV exports.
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
