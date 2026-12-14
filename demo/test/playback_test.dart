import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_demo/playback.dart';
import 'package:cantus_demo/preview_track.dart';
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/synth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

class _Track implements PreviewTrack {
  _Track({this.failLoad = false});
  final bool failLoad;

  @override
  bool playing = false;
  bool closed = false;
  bool failSeek = false;
  bool blocked = false;
  double gain = 1, rate = 1;
  Duration? at;

  @override
  Stream<Object> get errors => const Stream.empty();
  @override
  Stream<void> get ended => const Stream.empty();
  @override
  Stream<Duration> get positions => const Stream.empty();
  @override
  Future<void> load(Uri uri) async {
    if (failLoad) throw StateError('Unavailable track');
  }

  @override
  Future<void> setVolume(double volume) async => gain = volume;
  @override
  Future<void> setSpeed(double speed) async => rate = speed;
  @override
  Future<void> seek(Duration position) async {
    if (failSeek) throw StateError('Seek failed');
    at = position;
  }

  @override
  Future<void> play() async {
    if (blocked) throw const PlaybackBlocked();
    playing = true;
  }

  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> dispose() async => closed = true;
}

void main() {
  Playback singleVoice(_Track voice, _Track click) {
    final score = readMusicXml('''
      <score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
      </measure></part></score-partwise>
    ''');
    final available = [voice, click];
    final p = Playback(
      CantusController(score),
      const RouteSpec(),
      Sound(),
      (_, _) => (uri: Uri.file('/track.wav'), revoke: () async {}),
      createTrack: () => available.removeAt(0),
    );
    addTearDown(p.dispose);
    return p;
  }

  test(
    'blocked playback pauses all tracks and allows a manual retry',
    () async {
      final voice = _Track()..blocked = true;
      final click = _Track();
      final p = singleVoice(voice, click);
      await p.prepare();
      const target = Duration(milliseconds: 125);
      await p.seek(target);
      await p.toggle();
      await Future<void>.delayed(Duration.zero);
      expect(p.playBlocked, isTrue);
      expect(p.playing, isFalse);
      expect(click.playing, isFalse);
      expect(p.ready, isTrue);
      expect(p.error, isNull);
      voice.blocked = false;
      await p.toggle();
      expect(p.playBlocked, isFalse);
      expect(voice.playing && click.playing, isTrue);
      expect(voice.at, target);
      expect(click.at, target);
    },
  );

  test('a blocked click alone does not interrupt the score', () async {
    final voice = _Track(), click = _Track()..blocked = true;
    final p = singleVoice(voice, click);
    await p.prepare();
    await p.toggle();
    await Future<void>.delayed(Duration.zero);
    expect(p.playing && voice.playing, isTrue);
    expect(p.playBlocked, isFalse);
    expect(p.metronomeError, isNotNull);
    expect(click.closed, isTrue);
  });

  test('a failed click track leaves voice playback available', () async {
    final voice = _Track(), click = _Track(failLoad: true);
    final p = singleVoice(voice, click);
    p.sound.metronome = true;
    await p.prepare();
    expect(p.ready, isTrue);
    expect(p.error, isNull);
    expect(p.metronomeError, isNotNull);
    expect(click.closed, isTrue);
    await p.toggle();
    expect(voice.playing, isTrue);
    expect(click.playing, isFalse);
  });

  test('a muted click failing to seek does not stop the score', () async {
    final voice = _Track(), click = _Track();
    final p = singleVoice(voice, click);
    await p.prepare();
    await p.toggle();
    expect(click.gain, 0);
    click.failSeek = true;
    const target = Duration(milliseconds: 125);
    await p.seek(target);
    expect(p.error, isNull);
    expect(p.metronomeError, isNotNull);
    expect(p.playing, isTrue);
    expect(voice.playing, isTrue);
    expect(voice.at, target);
    expect(click.closed, isTrue);
    // Errors in real voices are still fatal.
    voice.failSeek = true;
    await p.seek(Duration.zero);
    expect(p.error, isNotNull);
    expect(p.playing, isFalse);
  });

  test(
    'one click track follows transport but stays outside the voice mix',
    () async {
      final score = readMusicXml(fixture('choir'));
      final control = CantusController(score);
      final sound = Sound();
      final tracks = <_Track>[];
      final waves = <Uint8List>[];
      var revoked = 0;
      final p = Playback(
        control,
        const RouteSpec(),
        sound,
        (bytes, mime) {
          waves.add(bytes);
          return (
            uri: Uri.file('/${waves.length}.wav'),
            revoke: () async {
              revoked++;
            },
          );
        },
        createTrack: () {
          final track = _Track();
          tracks.add(track);
          return track;
        },
      );
      addTearDown(p.dispose);
      await p.prepare();
      expect(p.error, isNull);
      expect(tracks, hasLength(score.voices.length + 1));
      expect(waves.map((w) => w.length).toSet(), {44 + 22050 * 4 * 10});
      final click = tracks.last;
      expect(click.gain, 0);
      // The click has a dry attack, silence between beats, and no voice audio.
      final pcm = waves.last.sublist(44);
      expect(pcm.take(3000).any((x) => x != 0), isTrue);
      expect(pcm.sublist(4000, 44100).every((x) => x == 0), isTrue);
      expect(pcm.sublist(0, 44100), orderedEquals(pcm.sublist(441000, 485100)));
      await p.toggle();
      expect(tracks.every((t) => t.playing), isTrue);
      const target = Duration(milliseconds: 5320);
      await p.seek(target);
      p.setSpeed(1.5);
      control.setSolo(score.voices.first, true);
      control.setMuted(score.voices.first, true);
      sound.metronome = true;
      sound.metronomeVolume = .5;
      p.syncMix();
      expect(
        tracks.take(score.voices.length).every((t) => t.gain == 0),
        isTrue,
      );
      expect(click.gain, .4);
      expect(tracks.every((t) => t.at == target && t.rate == 1.5), isTrue);
      sound.volume = 0;
      p.syncMix();
      expect(click.gain, 0);
      p.pause();
      expect(tracks.every((t) => !t.playing), isTrue);
      await p.seek(p.duration);
      await p.toggle();
      expect(tracks.every((t) => t.playing && t.at == Duration.zero), isTrue);
      await p.close();
      expect(tracks.every((t) => t.closed), isTrue);
      expect(revoked, tracks.length);
    },
  );
}
