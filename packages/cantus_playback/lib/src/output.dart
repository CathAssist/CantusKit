import 'dart:typed_data';

/// Open an empty output for one uninterrupted span of music. The capacity
/// is in stereo frames. A seek starts a new span with a fresh frame counter.
typedef AudioOutputFactory =
    AudioOutput Function(int sampleRate, int capacity, int length);

/// The clock counts frames consumed by the device, excluding any silence
/// inserted by the device on starvation. [close] discards all queued data.
abstract interface class AudioOutput {
  int get playedFrames;
  int get underruns;
  void write(Float32List stereo);
  void start();
  void close();
}
