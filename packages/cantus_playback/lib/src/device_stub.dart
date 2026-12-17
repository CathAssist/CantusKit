import 'output.dart';

// Browser layout and painting can interrupt the producer for several frames.
int bufferMillis(bool custom) => 500;

AudioOutput openDevice(int rate, int capacity, int length) =>
    throw UnsupportedError('Supply an AudioOutput factory for this platform');

Future<AudioOutput> prepareDevice(int rate, int capacity, int length) async =>
    openDevice(rate, capacity, length);
