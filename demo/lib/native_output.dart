import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:cantus_playback/cantus_playback.dart';
import 'package:ffi/ffi.dart';

import 'preview_output.dart';

class LocalOutput implements PreviewOutput {
  @override
  AudioOutputFactory? get factory =>
      Platform.isLinux || Platform.isWindows ? _DesktopQueue.new : null;

  @override
  Future<void> activate() async {}

  @override
  Future<void> suspend() async {}

  @override
  Future<void> close() async {}
}

// Windows and Linux runners export these symbols. Apple platforms use
// CantusPlayer's built-in Audio Unit output.
@Native<Pointer<Void> Function(Int32, Int32, Int64)>(symbol: 'preview_open')
external Pointer<Void> _open(int rate, int capacity, int length);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'preview_start')
external int _start(Pointer<Void> device);

@Native<Int32 Function(Pointer<Void>, Pointer<Float>, Int32)>(
  symbol: 'preview_write',
)
external int _write(Pointer<Void> device, Pointer<Float> pcm, int frames);

@Native<Int64 Function(Pointer<Void>)>(symbol: 'preview_played')
external int _played(Pointer<Void> device);

@Native<Int32 Function(Pointer<Void>)>(symbol: 'preview_underruns')
external int _underruns(Pointer<Void> device);

@Native<Void Function(Pointer<Void>)>(symbol: 'preview_close')
external void _close(Pointer<Void> device);

class _DesktopQueue implements AudioOutput {
  _DesktopQueue(int rate, this.capacity, int length)
    : _handle = _open(rate, capacity, length) {
    if (_handle == nullptr) throw StateError('无法打开音频设备');
  }

  final int capacity;
  final Pointer<Void> _handle;
  late final _buffer = calloc<Float>(capacity * 2);

  @override
  int get playedFrames {
    final frames = _played(_handle);
    if (frames < 0) throw StateError('音频设备已停止');
    return frames;
  }

  @override
  int get underruns => _underruns(_handle);

  @override
  void start() {
    if (_start(_handle) != 0) throw StateError('无法启动音频设备');
  }

  @override
  void write(Float32List stereo) {
    _buffer.asTypedList(capacity * 2).setAll(0, stereo);
    if (_write(_handle, _buffer, stereo.length ~/ 2) != 0) {
      throw StateError('音频缓冲区已满');
    }
  }

  @override
  void close() {
    _close(_handle);
    calloc.free(_buffer);
  }
}
