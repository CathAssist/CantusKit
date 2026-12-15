// Use the isolated headless Chrome launcher in demo/README.md for autoplay.
import 'dart:js_interop';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_demo/browser.dart';
import 'package:cantus_demo/playback.dart';
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/synth.dart';
import 'package:cantus_demo/web_track.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'highlight follows media time through stalls, seeks and speed changes',
    () async {
      final score = readMusicXml('''
      <score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration></note>
      </measure></part></score-partwise>
    ''');
      final media = <web.HTMLAudioElement>[];
      final p = Playback(
        CantusController(score),
        const RouteSpec(),
        Sound()..programs[score.voices.single] = 53,
        localUrl,
        createTrack: () {
          final audio = web.HTMLAudioElement()..muted = true;
          media.add(audio);
          return LocalTrack(audio: audio);
        },
      );
      addTearDown(p.dispose);
      await p.prepare();
      expect(p.error, isNull);
      expect(media, hasLength(2));
      final audio = media.first;
      Future<void> advance(Duration from) async {
        for (var i = 0; i < 200; i++) {
          if (p.position.value > from + const Duration(milliseconds: 100)) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(p.error, isNull);
        }
        fail('Media did not advance from $from (audio ${audio.currentTime})');
      }

      var lead = Duration.zero;
      p.position.addListener(() {
        if (audio.seeking) return;
        final delta =
            p.position.value -
            Duration(microseconds: (audio.currentTime * 1e6).round());
        if (delta > lead) lead = delta;
      });
      await p.toggle();
      await advance(Duration.zero);
      expect(lead, lessThan(const Duration(milliseconds: 5)));
      // Stop the media clock without notifying Playback, as during buffering.
      audio.pause();
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(p.playing, isTrue);
      expect(
        p.position.value.inMilliseconds,
        lessThanOrEqualTo(audio.currentTime * 1000 + 1),
      );
      await audio.play().toDart;
      p.pause();
      const target = Duration(milliseconds: 2100);
      await p.seek(target);
      expect(p.position.value, target);
      p.setSpeed(1.5);
      expect(audio.playbackRate, 1.5);
      lead = Duration.zero;
      await p.toggle();
      await advance(target);
      expect(lead, lessThan(const Duration(milliseconds: 5)));
      await p.seek(const Duration(milliseconds: 3800));
      for (var i = 0; i < 150 && p.playing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(p.position.value, p.duration);
      expect(p.playing, isFalse);
      await p.toggle();
      await advance(Duration.zero);
      expect(p.position.value, lessThan(target));
      await p.close();
      expect(media.every((a) => a.paused && !a.hasAttribute('src')), isTrue);
    },
  );
}
