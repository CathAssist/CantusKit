import 'dart:async';
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_demo/playback.dart';
import 'package:cantus_demo/preview_output.dart';
import 'package:cantus_demo/synth.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

class _Session implements PreviewOutput {
  final outputs = <_Queue>[];
  bool closed = false;
  bool blocked = false;
  Completer<void>? pending;

  @override
  AudioOutputFactory get factory => (rate, capacity, length) {
    expect(closed, isFalse);
    final device = _Queue(capacity, length);
    outputs.add(device);
    return device;
  };

  @override
  Future<void> activate() async {
    if (blocked) throw const PlaybackBlocked();
    await pending?.future;
  }

  @override
  Future<void> suspend() async {}

  @override
  Future<void> close() async => closed = true;
}

class _Queue implements AudioOutput {
  _Queue(this.capacity, this.length);
  final int capacity, length;
  int written = 0;
  bool closed = false;
  bool failed = false;
  bool audible = false;

  @override
  int get playedFrames {
    if (failed) throw StateError('Disconnected');
    return 0;
  }

  @override
  int get underruns => 0;

  @override
  void write(Float32List stereo) {
    written += stereo.length ~/ 2;
    expect(written, lessThanOrEqualTo(capacity));
    expect(written, lessThanOrEqualTo(length));
    audible = stereo.any((v) => v != 0);
  }

  @override
  void start() => expect(written, greaterThan(0));

  @override
  void close() => closed = true;
}

void main() {
  late _Session session;
  Playback makePlayer(Score score) {
    session = _Session();
    final p = Playback(CantusController(score), Sound(), output: session);
    addTearDown(p.dispose);
    return p;
  }

  test(
    'over 128 MiB streams with a bounded queue and seeks directly',
    () async {
      final p = makePlayer(
        readMusicXml('''
      <score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions><time><senza-misura/></time></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
        <forward><duration>3598</duration></forward>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note>
      </measure></part></score-partwise>'''),
      );
      p.prepare();
      expect(p.duration, const Duration(minutes: 30));
      expect(session.outputs, isEmpty);
      await p.toggle();
      final first = session.outputs.single;
      expect(first.length * 4, greaterThan(maxWaveBytes));
      expect(first.written, lessThanOrEqualTo(44100));
      expect(first.audible, isTrue);
      p.seek(const Duration(minutes: 15));
      expect(first.closed, isTrue);
      expect(session.outputs.last.audible, isFalse);
      p.seek(p.duration - const Duration(milliseconds: 500));
      expect(session.outputs.last.audible, isTrue);
      expect(session.outputs.last.length, 22050);
      p.setSpeed(2);
      expect(session.outputs.last.length, 11025);
      expect(p.playing, isTrue);
      await expectLater(
        waveBytes(p.sound.renderer(p.control), () => false),
        throwsUnsupportedError,
      );
      await p.close();
      expect(session.outputs.every((q) => q.closed), isTrue);
    },
  );

  test('a drag discards the old queue and reopens only on release', () async {
    final p = makePlayer(readMusicXml(fixture('choir')))..prepare();
    await p.toggle();
    p.beginDrag();
    p.seek(const Duration(seconds: 2));
    p.seek(const Duration(seconds: 4));
    expect(session.outputs.single.closed, isTrue);
    p.endDrag();
    await Future<void>.delayed(Duration.zero);
    expect(session.outputs, hasLength(2));
    expect(p.playing, isTrue);
    expect(p.position.value, const Duration(seconds: 4));
    p.pause();
    p.beginDrag();
    p.seek(Duration.zero);
    p.endDrag();
    expect(p.playing || p.waiting, isFalse);
  });

  test('cancel, retry blocked play, and close during activation', () async {
    final p = makePlayer(readMusicXml(fixture('choir')));
    await p.toggle();
    expect(p.waiting, isTrue);
    p.pause();
    p.prepare();
    session.blocked = true;
    await p.toggle();
    expect(p.playBlocked, isTrue);
    expect(p.ready, isTrue);
    session.blocked = false;
    final starting = p.toggle();
    p.pause();
    await starting;
    expect(session.outputs, isEmpty);
    await p.toggle();
    expect(p.playing, isTrue);
    p.pause();
    session.pending = Completer<void>();
    final restarting = p.toggle();
    await p.close();
    session.pending!.complete();
    await restarting;
    expect(session.closed, isTrue);
    expect(session.outputs.single.closed, isTrue);
    expect(p.playing, isFalse);
  });

  test('one clock covers all voices, click and changes to the mix', () async {
    final p = makePlayer(readMusicXml(fixture('choir')));
    p.prepare();
    await p.toggle();
    expect(session.outputs.single.audible, isTrue);
    for (final v in p.control.score.voices) {
      p.control.setMuted(v, true);
    }
    p.syncMix();
    expect(session.outputs.single.closed, isFalse);
    p.seek(Duration.zero);
    expect(session.outputs.last.audible, isFalse);
    p.sound.metronome = true;
    p.syncMix();
    p.seek(Duration.zero);
    expect(session.outputs.last.audible, isTrue);
    p.sound.volume = 0;
    p.syncMix();
    p.seek(Duration.zero);
    expect(session.outputs.last.audible, isFalse);
    const target = Duration(milliseconds: 5320);
    p.seek(target);
    p.sound
      ..ambience = .42
      ..transpose = 2;
    p.configure();
    expect(p.position.value, target);
    expect(p.current.value.$1!.pass, 2);
    p.seek(p.duration);
    expect(p.playing, isFalse);
    await p.toggle();
    expect(p.position.value, Duration.zero);
    session.outputs.last.failed = true;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(p.error, contains('Disconnected'));
    expect(p.playing, isFalse);
    expect(session.closed, isTrue);
  });
}
