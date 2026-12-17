import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:cantus_playback/cantus_playback.dart';
import 'package:web/web.dart' as web;

import 'preview_output.dart';

class LocalOutput implements PreviewOutput {
  LocalOutput([this._context]);
  web.AudioContext? _context;

  @override
  AudioOutputFactory get factory =>
      (rate, _, _) => _WebQueue(_context!, rate);

  @override
  Future<void> activate() async {
    // Create/resume in the play gesture. Some browsers leave the promise
    // pending indefinitely when autoplay is blocked.
    final context = _context ??= web.AudioContext(
      web.AudioContextOptions(sampleRate: 44100),
    );
    // A previous suspend may still be queued while state says 'running'.
    // Always enqueue resume within the new gesture.
    try {
      await context.resume().toDart.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      throw const PlaybackBlocked();
    } catch (error) {
      if ((error as JSAny).isA<web.DOMException>() &&
          (error as web.DOMException).name == 'NotAllowedError') {
        throw const PlaybackBlocked();
      }
      rethrow;
    }
  }

  @override
  Future<void> suspend() async {
    final context = _context;
    if (context != null && context.state != 'closed') {
      await context.suspend().toDart;
    }
  }

  @override
  Future<void> close() async {
    final context = _context;
    _context = null;
    if (context != null && context.state != 'closed') {
      await context.close().toDart;
    }
  }
}

class _WebQueue implements AudioOutput {
  _WebQueue(this.context, this.rate);
  final web.AudioContext context;
  final int rate;
  final _pending = Queue<({web.AudioBufferSourceNode source, double end})>();
  int _written = 0;
  int _base = 0;
  double _origin = 0;
  @override
  int underruns = 0;

  @override
  int get playedFrames {
    if (context.state == 'closed') throw StateError('AudioContext closed');
    return (_base + ((context.currentTime - _origin) * rate).floor()).clamp(
      _base,
      _written,
    );
  }

  @override
  void write(Float32List stereo) {
    final count = stereo.length ~/ 2;
    final buffer = context.createBuffer(2, count, rate.toDouble());
    for (var channel = 0; channel < 2; channel++) {
      final samples = Float32List(count);
      for (var i = 0; i < count; i++) {
        samples[i] = stereo[2 * i + channel];
      }
      buffer.copyToChannel(samples.toJS, channel);
    }
    final source = context.createBufferSource()..buffer = buffer;
    source.connect(context.destination);
    final now = context.currentTime;
    while (_pending.isNotEmpty && _pending.first.end <= now) {
      _pending.removeFirst().source.disconnect();
    }
    // An empty queue must not advance the score through missing audio.
    // Place all contiguous blocks on one absolute sample grid.
    if (_written == 0 || _origin + (_written - _base) / rate < now) {
      if (_written > 0) underruns++;
      _base = _written;
      _origin = now + .01;
    }
    source.start(_origin + (_written - _base) / rate);
    _written += count;
    _pending.add((source: source, end: _origin + (_written - _base) / rate));
  }

  @override
  void start() {} // Each source starts at its scheduled audio time.

  @override
  void close() {
    for (final block in _pending) {
      block.source.stop();
      block.source.disconnect();
    }
    _pending.clear();
  }
}
