import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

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

@Native<Pointer<Void> Function(Int32, Int32, Int64, Pointer<Int32>)>(
  symbol: 'cantus_open',
)
external Pointer<Void> _open(
  int rate,
  int capacity,
  int length,
  Pointer<Int32> error,
);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'cantus_start')
external int _start(Pointer<Void> device);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'cantus_write',
)
external int _write(Pointer<Void> device, Pointer<Float> samples, int frames);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'cantus_played')
external int _played(Pointer<Void> device);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'cantus_error')
external int _error(Pointer<Void> device);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'cantus_underruns')
external int _underruns(Pointer<Void> device);

@Native<Void Function(Pointer<Void>)>(symbol: 'cantus_close')
external void _close(Pointer<Void> device);

final class DeviceOutput implements AudioOutput {
  final Pointer<Void> _handle;
  final Pointer<Float> _buffer;
  final int _capacity;
  bool _closed = false;

  factory DeviceOutput(int rate, int capacity, int length) =>
      DeviceOutput._(_allocate(rate, capacity, length), capacity);

  // The native unit has no Dart callbacks and is not started yet. Hand its
  // ownership to the caller only after initialization completes.
  static Future<DeviceOutput> prepare(
    int rate,
    int capacity,
    int length,
  ) async {
    final address = await Isolate.run(
      () => _allocate(rate, capacity, length).address,
    );
    return DeviceOutput._(Pointer<Void>.fromAddress(address), capacity);
  }

  static Pointer<Void> _allocate(int rate, int capacity, int length) {
    if (!(Platform.isMacOS || Platform.isIOS || Platform.isAndroid)) {
      throw UnsupportedError(
        'No built-in output for ${Platform.operatingSystem}',
      );
    }
    final status = calloc<Int32>();
    try {
      final handle = _open(rate, capacity, length, status);
      if (handle == nullptr) {
        throw StateError('Audio output could not open (${status.value})');
      }
      return handle;
    } finally {
      calloc.free(status);
    }
  }

  DeviceOutput._(this._handle, this._capacity)
    : _buffer = calloc<Float>(_capacity * 2);

  @override
  int get playedFrames {
    if (_closed) throw StateError('Output is closed');
    final error = _error(_handle);
    if (error != 0) throw StateError('Audio output stopped ($error)');
    return _played(_handle);
  }

  @override
  int get underruns => _closed ? 0 : _underruns(_handle);

  @override
  void start() {
    if (_closed) throw StateError('Output is closed');
    final result = _start(_handle);
    if (result != 0) throw StateError('Audio output could not start ($result)');
  }

  @override
  void write(Float32List stereo) {
    if (_closed) throw StateError('Output is closed');
    if (stereo.length.isOdd || stereo.length > _capacity * 2) {
      throw ArgumentError('Invalid stereo buffer');
    }
    _buffer.asTypedList(stereo.length).setAll(0, stereo);
    if (_write(_handle, _buffer, stereo.length ~/ 2) != 1) {
      throw StateError('Audio output overflow');
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _close(_handle);
    calloc.free(_buffer);
  }
}
