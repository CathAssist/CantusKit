// Offline host for device acceptance. Only the host knows this score's parts.
import 'dart:async';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_pdf/cantus_pdf.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import 'accompaniment.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final player = await loadMorning();
  runApp(Rehearsal(player));
}

Future<CantusPlayer> loadMorning({AudioOutputFactory? output}) async {
  final score = readMusicXml(
    await rootBundle.loadString('assets/morning.musicxml'),
  );
  final control = CantusController(
    score,
    plan: PerformancePlan.verses(score, ['1', '2']),
  )..followVoice = score.voices.singleWhere((v) => v.part == 'PS');
  final bank = rehearsalBank();
  return CantusPlayer(
    CantusRenderer(control, masterGain: .5, bank: bank),
    output: output,
  );
}

class Rehearsal extends StatefulWidget {
  const Rehearsal(this.player, {super.key});
  final CantusPlayer player;

  @override
  State<Rehearsal> createState() => _RehearsalState();
}

class _RehearsalState extends State<Rehearsal> with WidgetsBindingObserver {
  late final player = widget.player;
  late final control = player.controller;
  late final organ = control.score.voices.singleWhere((v) => v.part == 'POrg');
  final position = ValueNotifier(Duration.zero);
  late final StreamSubscription<Duration> updates;
  late final StreamSubscription<PlaybackState> states;
  bool staff = false, melody = false, preparing = false;
  bool exporting = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    updates = player.positions.listen(
      (at) => position.value = at,
      onError: _error,
    );
    states = player.states.listen((_) => setState(() {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    try {
      player.pause();
    } catch (e) {
      _error(e);
    }
  }

  void _error(Object e) {
    if (mounted) setState(() => error = '音频输出失败 · $e');
  }

  Future<void> _toggle() async {
    try {
      if (player.state == PlaybackState.playing) {
        player.pause();
        return;
      }
      setState(() {
        preparing = true;
        error = null;
      });
      await player.prepare();
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        player.play();
      }
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  Future<void> _export(BuildContext anchor) async {
    setState(() {
      exporting = true;
      error = null;
    });
    try {
      final bytes = await renderScorePdf(
        control,
        staff: staff,
        cancelled: () => !mounted,
      );
      if (bytes == null || !anchor.mounted) return;
      final box = anchor.findRenderObject()! as RenderBox;
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'morning.pdf',
        bounds: box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (e) {
      if (mounted) setState(() => error = 'PDF 导出失败 · $e');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  void _seek(ScoreHit hit) {
    if (preparing) return;
    try {
      final to = hit.positionIn(control.timeline, near: player.position);
      if (to != null) player.seek(to);
    } catch (e) {
      _error(e);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    updates.cancel();
    states.cancel();
    player.dispose();
    position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff117c75)),
    home: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('简谱')),
                      ButtonSegment(value: true, label: Text('五线谱')),
                    ],
                    selected: {staff},
                    onSelectionChanged: (v) => setState(() => staff = v.single),
                  ),
                  Builder(
                    builder: (anchor) => IconButton(
                      tooltip: '导出 PDF',
                      onPressed: exporting ? null : () => _export(anchor),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: staff
                  ? StaffView(
                      score: control.score,
                      voices: control.visibleVoices,
                      lyricVoice: control.followVoice,
                      timeline: control.timeline,
                      position: position,
                      onTap: _seek,
                    )
                  : JianpuView(
                      score: control.score,
                      voices: control.visibleVoices,
                      lyricVoice: control.followVoice,
                      timeline: control.timeline,
                      position: position,
                      onTap: _seek,
                    ),
            ),
            const Divider(height: 1),
            Wrap(
              spacing: 10,
              children: [
                FilterChip(
                  label: const Text('只看旋律'),
                  selected: melody,
                  onSelected: (value) => setState(() {
                    melody = value;
                    for (final v in control.score.voices) {
                      control.setVisible(
                        v,
                        !melody || v == control.followVoice,
                      );
                    }
                  }),
                ),
                FilterChip(
                  label: const Text('只听管风琴'),
                  selected: control.isSolo(organ),
                  onSelected: (value) =>
                      setState(() => control.setSolo(organ, value)),
                ),
              ],
            ),
            if (error != null)
              Text(error!, maxLines: 2, overflow: TextOverflow.ellipsis),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  FilledButton(
                    onPressed: preparing ? null : _toggle,
                    child: Text(
                      player.state == PlaybackState.playing ? '暂停' : '播放',
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: position,
                      builder: (_, at, _) {
                        final visit = control.timeline.visitAt(at);
                        final lyric = control
                            .at(at)
                            .lyrics
                            .map((e) => e.lyric)
                            .join();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              visit == null
                                  ? '结束'
                                  : '第 ${visit.verse} 段 · $lyric',
                            ),
                            LinearProgressIndicator(
                              value:
                                  at.inMicroseconds /
                                  player.duration.inMicroseconds,
                            ),
                            Text(
                              '缺帧次数 ${player.underruns}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
