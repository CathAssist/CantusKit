import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'renderer.dart';

/// Stream a little-endian 16-bit stereo WAVE to a file or other sink.
/// Keep the controller's mix unchanged for the duration of an export.
Stream<List<int>> renderWave(CantusRenderer renderer) async* {
  final size = renderer.frameCount * 4;
  if (size > 0xffffffff - 36) throw UnsupportedError('Score exceeds RIFF size');
  final header = Uint8List(44);
  final data = ByteData.sublistView(header);
  void tag(int at, String value) => header.setAll(at, ascii.encode(value));
  void word(int at, int value) => data.setUint32(at, value, Endian.little);
  void half(int at, int value) => data.setUint16(at, value, Endian.little);

  tag(0, 'RIFF');
  word(4, size + 36);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  word(16, 16);
  half(20, 1);
  half(22, 2);
  word(24, renderer.sampleRate);
  word(28, 4 * renderer.sampleRate);
  half(32, 4);
  half(34, 16);
  tag(36, 'data');
  word(40, size);
  yield header;
  final reader = renderer.open();
  while (reader.remaining > 0) {
    final samples = reader.read(math.min(4096, reader.remaining));
    final block = ByteData(samples.length * 2);
    for (int i = 0; i < samples.length; i++) {
      block.setInt16(i * 2, (samples[i] * 32767).round(), Endian.little);
    }
    yield block.buffer.asUint8List();
  }
}
