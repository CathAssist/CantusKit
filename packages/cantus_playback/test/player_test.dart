import 'dart:io';
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

class _Output implements AudioOutput {
  _Output(this.capacity, this.length);
  final int capacity, length;
  int played = 0, written = 0;
  bool started = false, closed = false, disconnected = false;
  Float32List? last;

  @override
  int get underruns => 0;
  @override
  int get playedFrames {
    if (disconnected) throw StateError('Device disconnected');
    return played;
  }

  @override
  void write(Float32List stereo) {
    expect(closed, isFalse);
    last = stereo;
    written += stereo.length ~/ 2;
    expect(written, lessThanOrEqualTo(length));
    expect(written - played, inInclusiveRange(0, capacity));
  }

  @override
  void start() {
    expect(written, greaterThan(0));
    expect(started || closed, isFalse);
    if (disconnected) throw StateError('Output could not start');
    started = true;
  }

  @override
  void close() {
    expect(closed, isFalse);
    closed = true;
  }
}

void main() {
  final choir = readMusicXml(
    File('../cantus_core/example/choir.musicxml').readAsStringSync(),
  );
  late List<_Output> devices;
  late CantusPlayer player;
  late CantusController control;
  setUp(() {
    devices = [];
    control = CantusController(choir)..followVoice = choir.voices.first;
    player = CantusPlayer(
      CantusRenderer(control, sampleRate: 24000, ambience: 0),
      output: (rate, capacity, length) {
        expect(rate, 24000);
        devices.add(_Output(capacity, length));
        return devices.last;
      },
    );
  });
  tearDown(() => player.dispose());

  test(
    'live gain keeps the device and ambience keeps the consumed position',
    () {
      fakeAsync((time) {
        player.play();
        final first = devices.single;
        expect(first.last!.any((v) => v != 0), isTrue);
        player.configure(masterGain: 0);
        first.played = 1200;
        time.elapse(const Duration(milliseconds: 15));
        expect(first.last!.every((v) => v == 0), isTrue);
        expect(
          () => player.configure(masterGain: double.nan, metronomeGain: .7),
          throwsArgumentError,
        );
        expect(player.metronomeGain, 0);
        expect(devices.single.closed, isFalse);
        player.configure(ambience: .42);
        expect(first.closed, isTrue);
        expect(player.position, const Duration(milliseconds: 50));
        expect(devices.last.last!.every((v) => v == 0), isTrue);
        player.configure(masterGain: .5);
        devices.last.played = 1200;
        time.elapse(const Duration(milliseconds: 15));
        expect(devices.last.last!.any((v) => v != 0), isTrue);
        player.stop();
      });
    },
  );

  test('metronome changes affect the next block without restarting output', () {
    fakeAsync((time) {
      for (final v in choir.voices) {
        control.setMuted(v, true);
      }
      player.seek(const Duration(milliseconds: 400));
      player.play();
      final device = devices.single;
      expect(device.last!.every((x) => x == 0), isTrue);
      device.played = 1200;
      player.configure(metronomeGain: .7);
      expect(player.position, const Duration(milliseconds: 450));
      expect(() => player.configure(metronomeGain: -1), throwsArgumentError);
      expect(player.metronomeGain, .7);
      time.elapse(const Duration(milliseconds: 15));
      expect(device.last!.any((x) => x != 0), isTrue);
      expect(devices.single.closed, isFalse);
      player.configure(speed: 2);
      expect(player.metronomeGain, .7);
      expect(player.position, const Duration(milliseconds: 450));
      player.seek(const Duration(seconds: 5));
      expect(devices.last.last!.any((x) => x != 0), isTrue);
      player.configure(metronomeGain: 0);
      player.seek(const Duration(seconds: 5));
      expect(devices.last.last!.every((x) => x == 0), isTrue);
      player.stop();
    });
  });

  test(
    'prefill and timer ticks do not advance the clock, pause discards ahead',
    () {
      fakeAsync((time) {
        player.play();
        player.play();
        final device = devices.single;
        final updates = <Duration>[];
        player.positions.listen(updates.add);
        time.elapse(const Duration(seconds: 1));
        expect(device.written, 2400);
        expect(player.position, Duration.zero);
        device.played = 1200;
        time.elapse(const Duration(milliseconds: 15));
        expect(device.written, 3600);
        expect(updates.last, const Duration(milliseconds: 50));
        device.played = 1800;
        player.pause();
        expect(device.closed, isTrue);
        time.elapse(const Duration(seconds: 1));
        expect(player.position, const Duration(milliseconds: 75));
        player.play();
        expect(devices.length, 2);
        expect(devices.last.length, device.length - 1800);
        expect(player.position, const Duration(milliseconds: 75));
        player.stop();
        expect(player.state, PlaybackState.stopped);
        expect(player.position, Duration.zero);
        expect(time.periodicTimerCount, 0);
      });
    },
  );

  test('switching a voice keeps the playhead and can restore the score', () {
    fakeAsync((time) {
      final lead = choir.voices.first;
      control.setSolo(lead, true);
      player.play();
      devices.single.played = 1200;
      const at = Duration(milliseconds: 50);
      final overrides = {lead: BuiltInTone.choir.program};
      player.configure(programs: overrides);
      overrides.clear();
      expect(player.programs, {lead: 53});
      expect(player.state, PlaybackState.playing);
      expect(player.position, at);
      expect(devices.first.closed, isTrue);
      final expected = CantusRenderer(
        control,
        sampleRate: 24000,
        ambience: 0,
        programs: {lead: 53},
      );
      expect(
        devices.last.last,
        orderedEquals(expected.open(startFrame: 1200).read(2400)),
      );
      player.configure(programs: {lead: 53});
      expect(() => player.configure(programs: {lead: 129}), throwsRangeError);
      expect(devices, hasLength(2));
      expect(devices.last.closed, isFalse);
      player.configure(speed: 1.5);
      expect(player.programs, {lead: 53});
      player.pause();
      player.configure(programs: const {});
      expect(player.programs, isEmpty);
      expect(player.position, at);
      expect(player.state, PlaybackState.paused);
    });
  });

  test('seek, speed, pitch and muted mix preserve lyric source and visit', () {
    fakeAsync((time) {
      final original = control.timeline;
      player.seek(const Duration(milliseconds: 320));
      player.play();
      expect(player.snapshot.lyrics.single.lyric, '晨');
      devices.single.played = 600;
      player.configure(speed: 2, transpose: 3);
      expect(devices.first.closed, isTrue);
      expect(player.state, PlaybackState.playing);
      expect(player.position, const Duration(milliseconds: 345));
      devices.last.played = 600;
      expect(player.position, const Duration(milliseconds: 395));
      player.seek(const Duration(milliseconds: 5320));
      expect(devices[1].closed, isTrue);
      expect(player.snapshot.lyrics.single.lyric, '晚');
      expect(player.snapshot.lyrics.single.note.id, 'S0_1');
      expect(player.snapshot.lyrics.single.lyricSourceId, 'S0_0');
      expect(devices.last.last!.any((s) => s != 0), isTrue);
      for (final v in choir.voices) {
        control.setMuted(v, true);
      }
      devices.last.played = 600;
      time.elapse(const Duration(milliseconds: 15));
      expect(devices.last.last!.every((s) => s == 0), isTrue);
      expect(player.snapshot.lyrics.single.lyric, '晚');
      expect(control.timeline, same(original));
      player.dispose();
      expect(devices.every((d) => d.closed), isTrue);
      expect(time.periodicTimerCount, 0);
      expect(player.play, throwsStateError);
    });
  });

  test('completion follows the last consumed sample and supports replay', () {
    fakeAsync((time) {
      player.seek(player.duration - const Duration(milliseconds: 35));
      player.play();
      final d = devices.single;
      expect(d.written, 840);
      d.played = 839;
      time.elapse(const Duration(milliseconds: 30));
      expect(player.state, PlaybackState.playing);
      d.played++;
      time.elapse(const Duration(milliseconds: 15));
      expect(player.state, PlaybackState.completed);
      expect(player.position, player.duration);
      expect(d.closed, isTrue);
      expect(time.periodicTimerCount, 0);
      player.play();
      expect(player.position, Duration.zero);
      player.seek(player.duration);
      expect(player.state, PlaybackState.completed);
      expect(time.periodicTimerCount, 0);
    });
  });

  test('failed device and invalid requests do not leak a queue or timer', () {
    fakeAsync((time) {
      final errors = <Object>[];
      player.positions.listen((_) {}, onError: errors.add);
      player.play();
      expect(() => player.configure(speed: double.nan), throwsArgumentError);
      expect(() => player.configure(transpose: -200), throwsRangeError);
      expect(
        () => player.seek(const Duration(seconds: -1)),
        throwsArgumentError,
      );
      expect(player.state, PlaybackState.playing);
      devices.single.disconnected = true;
      time.elapse(const Duration(milliseconds: 20));
      expect(errors.single, isA<StateError>());
      expect(player.state, PlaybackState.paused);
      expect(devices.single.closed, isTrue);
      expect(time.periodicTimerCount, 0);
      player.play();
      expect(devices.last.started, isTrue);
      player.stop();
    });
  });

  test(
    'a failed preloaded output can be replaced at the same position',
    () async {
      const target = Duration(milliseconds: 5320);
      player.seek(target);
      await player.prepare();
      devices.single.disconnected = true;
      expect(player.play, throwsStateError);
      expect(devices.single.closed, isTrue);
      expect(player.state, PlaybackState.paused);
      expect(player.position, target);
      player.play();
      expect(devices.last.started, isTrue);
      expect(player.snapshot.lyrics.single.lyric, '晚');
      player.stop();
    },
  );

  test('seek and pause on an attack keep the new syllable', () {
    fakeAsync((time) {
      final score = readMusicXml(
        File(
          '../../testdata/advent-entrance/将临期进堂咏和声.musicxml',
        ).readAsStringSync(),
      );
      final r = CantusRenderer(CantusController(score));
      late _Output device;
      final p = CantusPlayer(
        r,
        output: (rate, capacity, length) => device = _Output(capacity, length),
      );
      const attack = Duration(microseconds: 3428571);
      p.seek(attack);
      p.play();
      time.elapse(const Duration(milliseconds: 60));
      expect(p.position, attack);
      expect(p.snapshot.lyrics.map((e) => e.lyric).join(), '来来来我');
      const before = Duration(milliseconds: 3400);
      p.seek(before);
      expect(p.snapshot.lyrics.map((e) => e.lyric).join(), '们们们');
      device.played = r.frameAt(attack) - r.frameAt(before);
      p.pause();
      expect(p.position, attack);
      p.configure(speed: .75);
      p.play();
      expect(p.snapshot.lyrics.map((e) => e.lyric).join(), '来来来我');
      p.dispose();
    });
  });

  test(
    'prepare pre-opens only once and drops a stale queue after seeking',
    () async {
      await player.prepare();
      await player.prepare();
      expect(devices.single.started, isFalse);
      player.seek(const Duration(seconds: 1));
      expect(devices.single.closed, isTrue);
      await player.prepare();
      player.play();
      expect(devices.length, 2);
      expect(devices.last.started, isTrue);
      player.dispose();
      expect(devices.last.closed, isTrue);
    },
  );
}
