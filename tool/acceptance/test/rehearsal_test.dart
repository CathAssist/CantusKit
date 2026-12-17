import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_acceptance/accompaniment.dart';
import 'package:cantus_acceptance/main.dart';
import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/cantus_flutter/test/highlighted_hits.dart';

// Only the hardware sink is simulated. The player still has to fill its
// bounded queue with the real stereo mix and publish the consumed position.
class _Output implements AudioOutput {
  _Output(this.rate, this.capacity, this.length);
  final int rate, capacity, length;
  int written = 0;
  bool closed = false;
  late Float32List last;

  @override
  int playedFrames = 0;
  @override
  int get underruns => 0;
  @override
  void start() => expect(written, greaterThan(0));
  @override
  void close() => closed = true;
  @override
  void write(Float32List stereo) {
    expect(closed, isFalse);
    last = stereo;
    written += stereo.length ~/ 2;
    expect(written - playedFrames, inInclusiveRange(0, capacity));
    expect(written, lessThanOrEqualTo(length));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const font = 'packages/cantus_flutter/assets/bravura/Bravura.otf';
  const family = 'packages/cantus_flutter/Bravura';
  setUpAll(() async {
    await (FontLoader(family)..addFont(rootBundle.load(font))).load();
  });

  test(
    'bundles the music font, license and only the local XML score',
    () async {
      final assets = (await AssetManifest.loadFromAssetBundle(rootBundle))
          .listAssets();
      expect(assets.where((a) => a.endsWith('.musicxml')), [
        'assets/morning.musicxml',
      ]);
      expect(
        assets.where((a) => RegExp(r'\.(mid|pdf|wav|mp3|lrc)$').hasMatch(a)),
        isEmpty,
      );
      final fonts =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      expect(
        fonts
            .singleWhere((f) => f['family'] == family)['fonts']
            .single['asset'],
        font,
      );
      final license = await rootBundle.loadString(
        'packages/cantus_flutter/assets/bravura/OFL.txt',
      );
      expect(license, contains('SIL OPEN FONT LICENSE Version 1.1'));
    },
  );

  testWidgets(
    'PDF button shares the selected notation without a Chinese font asset',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const outlines = MethodChannel('cantus_pdf/outlines');
      const printing = MethodChannel('net.nfet.printing');
      final files = <String>[];
      messenger.setMockMethodCallHandler(
        outlines,
        (call) async => [
          for (final _ in call.arguments as List) 'M0 0L800 0L800 800Z',
        ],
      );
      messenger.setMockMethodCallHandler(printing, (call) async {
        expect(call.method, 'sharePdf');
        expect(call.arguments['name'], 'morning.pdf');
        expect(call.arguments['w'], greaterThan(0));
        files.add(latin1.decode(call.arguments['doc'] as Uint8List));
        return 1;
      });
      addTearDown(() {
        // Don't share a cached loadString future across fake clocks.
        rootBundle.evict('assets/morning.musicxml');
        messenger.setMockMethodCallHandler(outlines, null);
        messenger.setMockMethodCallHandler(printing, null);
      });
      final player = await loadMorning(output: _Output.new);
      await tester.pumpWidget(Rehearsal(player));
      for (final staff in [false, true]) {
        if (staff) {
          await tester.tap(find.text('五线谱'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('导出 PDF'));
        await tester.pumpAndSettle();
        expect(files, hasLength(staff ? 2 : 1));
        expect(files.last.startsWith('%PDF-'), isTrue);
        expect(files.last.contains('CantusMusic'), staff);
        expect(files.last.contains('NotoSansSC'), isFalse);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('one audio clock drives both notations, solo and both verses', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final outputs = <_Output>[];
    final player = await loadMorning(
      output: (rate, capacity, length) {
        outputs.add(_Output(rate, capacity, length));
        return outputs.last;
      },
    );
    addTearDown(player.dispose);
    final control = player.controller;
    final timeline = control.timeline;
    final score = control.score;
    final organ = score.voices.singleWhere((v) => v.part == 'POrg');
    final melody = control.followVoice!;
    expect(score.voices.map((v) => v.part), ['PS', 'PA', 'PT', 'PB', 'POrg']);
    final reference = CantusController(
      score,
      plan: PerformancePlan.verses(score, ['1', '2']),
    );
    final renderer = CantusRenderer(
      reference,
      masterGain: .5,
      bank: rehearsalBank(),
    );
    expect(
      renderer.notes
          .where((n) => n.voice == organ)
          .map((n) => n.program)
          .toSet(),
      {20},
    );
    final reader = renderer.open();

    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    void checkWord(String id, String verse, String text) {
      final active = player.snapshot.lyrics.single;
      expect(active.lyricSourceId, id);
      expect(timeline.lyricLineOf(active), verse);
      expect(active.lyric, text);
      expect(find.text('第 $verse 段 · $text'), findsOneWidget);
      final hits = highlightedHits(tester).where((h) => h.lyricLine != null);
      expect(hits.map((h) => (h.note.id, h.lyricLine)), [(id, verse)]);
    }

    await tester.pumpWidget(Rehearsal(player));
    await tap('播放');
    final device = outputs.single;
    expect(device.last, reader.read(device.written));
    expect(device.last.any((v) => v != 0), isTrue);
    expect(player.snapshot.audible, hasLength(7));
    final clock = tester.widget<JianpuView>(find.byType(JianpuView)).position!;

    Future<void> consumeTo(int frame) async {
      while (device.playedFrames < frame) {
        expect(device.written, greaterThan(device.playedFrames));
        device.playedFrames = math.min(frame, device.written);
        await tester.pump(const Duration(milliseconds: 15));
      }
      await tester.pump();
      expect(clock.value, renderer.positionAt(frame));
    }

    await consumeTo(device.rate ~/ 20);
    final at = player.position;
    checkWord('S0', '1', '晨');
    await tap('五线谱');
    final staff = tester.widget<StaffView>(find.byType(StaffView));
    expect(staff.lyricVoice, melody);
    expect(staff.timeline, same(timeline));
    expect(staff.position, same(clock));
    checkWord('S0', '1', '晨');
    await tap('只看旋律');
    expect(control.visibleVoices, {melody});
    expect(player.snapshot.audible, hasLength(7));
    await tap('只听管风琴');
    expect(player.position, at);
    expect(control.audibleVoices, {organ});
    expect(player.snapshot.audible, hasLength(3));
    expect(outputs.single, same(device));
    expect(player.state, PlaybackState.playing);

    // Match the room history, then compare the next live block with an
    // independent mix that mutes each vocal part instead of soloing the organ.
    reader.read(device.written - reader.frame);
    for (final v in score.voices.where((v) => v != organ)) {
      reference.setMuted(v, true);
    }
    await consumeTo(device.rate ~/ 10);
    expect(device.last, reader.read(device.written - reader.frame));
    expect(device.last.any((v) => v != 0), isTrue);

    final change = renderer.frameAt(timeline.visits[4].start);
    await consumeTo(change - 1);
    expect(player.snapshot.lyrics.single.lyric, '主');
    await consumeTo(change);
    checkWord('S0', '2', '晚');
    await tap('简谱');
    final numbered = tester.widget<JianpuView>(find.byType(JianpuView));
    expect(numbered.position, same(clock));
    expect(numbered.timeline, same(timeline));
    checkWord('S0', '2', '晚');
    await tap('只看旋律');
    expect(control.visibleVoices, score.voices.toSet());
    expect(control.audibleVoices, {organ});
    expect(outputs.single, same(device));
    expect(player.position, timeline.visits[4].start);
    await consumeTo(
      renderer.frameAt(
        timeline.visits[4].start + const Duration(milliseconds: 700),
      ),
    );
    checkWord('S1', '2', '风');

    // Seek via the other printed verse while still playing.
    final row = find
        .byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is JianpuSystemPainter,
        )
        .first;
    final painter =
        tester.widget<CustomPaint>(row).painter! as JianpuSystemPainter;
    final first = painter.system.hits.singleWhere(
      (h) => h.note.id == 'S0' && h.lyricLine == '1',
    );
    await tester.tapAt(tester.getTopLeft(row) + first.rect.center);
    await tester.pumpAndSettle();
    expect(player.position, Duration.zero);
    expect(device.closed, isTrue);
    expect(outputs, hasLength(2));
    checkWord('S0', '1', '晨');
    await tester.pumpWidget(const SizedBox.shrink());
    expect(outputs.last.closed, isTrue);
    expect(player.state, PlaybackState.disposed);
  });
}
