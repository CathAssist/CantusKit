import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'inspector.dart';
import 'score.dart';
import 'studio.dart';
import 'transport.dart';

class Workspace extends StatelessWidget {
  const Workspace(this.studio, {super.key});
  final Studio studio;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.space): () =>
          studio.player.toggle(),
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          studio.edit(() => studio.focus = false),
    },
    child: Focus(
      autofocus: true,
      child: ListenableBuilder(
        listenable: studio,
        builder: (context, _) {
          final width = MediaQuery.sizeOf(context).width;
          final compact = width < 920;
          final margin = width < 650 ? 8.0 : 22.0;
          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(margin),
                  child: Row(
                    children: [
                      Expanded(
                        child: Panel(
                          child: Column(
                            children: [
                              _toolbar(context, compact),
                              const Divider(),
                              Expanded(child: _Music(studio)),
                            ],
                          ),
                        ),
                      ),
                      if (!compact && !studio.focus) ...[
                        const SizedBox(width: 18),
                        SizedBox(
                          width: (width * .26).clamp(320, 384),
                          child: Panel(child: Inspector(studio)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Transport(studio),
            ],
          );
        },
      ),
    ),
  );

  Widget _toolbar(BuildContext context, bool compact) {
    final s = studio;
    void zoom(double scale) => s.edit(() => s.scale = scale.clamp(.65, 2.5));
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 550;
        final tiny = constraints.maxWidth < 370;
        return Container(
          height: narrow ? 52 : 62,
          padding: EdgeInsets.symmetric(horizontal: narrow ? 5 : 18),
          child: Row(
            children: [
              if (!narrow)
                Expanded(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.audio_file_outlined,
                        color: accent,
                        size: 21,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Tooltip(
                          message: s.doc.name,
                          child: Text(
                            s.doc.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                      if (s.doc.example && constraints.maxWidth > 660)
                        Container(
                          margin: const EdgeInsets.only(left: 9),
                          decoration: BoxDecoration(
                            color: accentSurface,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          child: const Text(
                            '示例',
                            style: TextStyle(fontSize: 11, color: accent),
                          ),
                        ),
                      const SizedBox(width: 8),
                    ],
                  ),
                )
              else
                const SizedBox(width: 2),
              SizedBox(
                width: tiny ? 112 : 152,
                child: Segments(
                  const {false: Text('简谱'), true: Text('五线谱')},
                  s.staff,
                  (value) => s.edit(() => s.staff = value),
                ),
              ),
              if (narrow) const Spacer() else divider,
              tool(
                '缩小',
                Icons.remove,
                s.scale <= .65 ? null : () => zoom(s.scale - .1),
              ),
              InkWell(
                onTap: () => zoom(1),
                child: Tooltip(
                  message: '恢复原始大小',
                  child: SizedBox(
                    width: 48,
                    child: Text(
                      '${(s.scale * 100).round()}%',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ),
              tool(
                '放大',
                Icons.add,
                s.scale >= 2.5 ? null : () => zoom(s.scale + .1),
              ),
              if (!tiny)
                tool(
                  '定位当前小节',
                  Icons.my_location_rounded,
                  () => s.edit(() => s.anchor++),
                ),
              if (compact)
                tool(
                  '控制面板',
                  Icons.tune_rounded,
                  () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) => FractionallySizedBox(
                      heightFactor: .83,
                      child: ListenableBuilder(
                        listenable: s,
                        builder: (_, _) => Inspector(s),
                      ),
                    ),
                  ),
                  active: true,
                )
              else
                tool(
                  s.focus ? '显示控制面板' : '专注读谱',
                  s.focus ? Icons.close_fullscreen : Icons.open_in_full_rounded,
                  () => s.edit(() => s.focus = !s.focus),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Music extends StatefulWidget {
  const _Music(this.studio);
  final Studio studio;

  @override
  State<_Music> createState() => _MusicState();
}

class _MusicState extends State<_Music> {
  // Stable styles let the package reuse its layout cache across mix edits.
  final _styles = <(bool, int), JianpuStyle>{};
  final _staff = <bool, StaffStyle>{};
  Object? _checked;
  String? _invalid;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final s = widget.studio;
      final control = s.control;
      if (s.doc.voices.isEmpty) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text('这份乐谱没有音符或休止符。可在「详情」中查看小节信息。', style: dim),
          ),
        );
      }
      final voices = control.visibleVoices;
      if (voices.isEmpty) {
        return Center(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('显示全部声部'),
            onPressed: () => s.edit(() {
              for (final v in s.doc.voices) {
                control.setVisible(v, true);
              }
            }),
          ),
        );
      }
      void select(ScoreHit hit) {
        final target = hit.positionIn(
          control.timeline,
          near: s.player.position.value,
        );
        if (target == null) {
          message(context, '当前演唱路线不包含此音符或歌词，请在「路线」中调整。');
        } else {
          s.player.seek(target);
        }
      }

      void zoom(double value) => s.edit(() => s.scale = value);
      final padding = EdgeInsets.symmetric(
        horizontal: size.maxWidth < 550 ? 14 : 38,
        vertical: 24,
      );
      final key = ValueKey(s.anchor);
      if (!s.staff) {
        return JianpuView(
          key: key,
          score: s.doc.score,
          voices: voices,
          padding: padding,
          style: _styles.putIfAbsent(
            (s.harmonies, s.octave),
            () => JianpuStyle(
              noteFamily: sheetStyle.noteFamily,
              lyricFamily: sheetStyle.lyricFamily,
              ink: sheetStyle.ink,
              lyricInk: sheetStyle.lyricInk,
              secondary: sheetStyle.secondary,
              highlight: sheetStyle.highlight,
              octaveShift: s.octave,
              showHarmonies: s.harmonies,
            ),
          ),
          lyricMode: s.lyrics,
          lyricVoice: control.followVoice,
          scale: s.scale,
          onScaleChanged: zoom,
          onTap: select,
          timeline: control.timeline,
          position: s.player.position,
          followPlayback: s.followPlayback,
        );
      }
      final view = StaffView(
        key: key,
        score: s.doc.score,
        voices: voices,
        padding: padding,
        style: _staff.putIfAbsent(
          s.harmonies,
          () => StaffStyle(
            noteFamily: sheetStyle.noteFamily,
            lyricFamily: sheetStyle.lyricFamily,
            ink: sheetStyle.ink,
            highlight: sheetStyle.highlight,
            showHarmonies: s.harmonies,
          ),
        ),
        scale: s.scale,
        onScaleChanged: zoom,
        onTap: select,
        timeline: control.timeline,
        position: s.player.position,
        followPlayback: s.followPlayback,
      );
      // A staff can reject a clef or a column that doesn't fit on a phone.
      // Keep the numbered view and transport usable in that case.
      final options = (
        size.maxWidth,
        s.scale,
        s.harmonies,
        Object.hashAll(voices),
      );
      if (_checked != options && size.maxWidth > padding.horizontal) {
        _checked = options;
        _invalid = null;
        try {
          view.buildSystems(size.maxWidth - padding.horizontal, voices);
        } on UnsupportedError catch (e) {
          _invalid = e.message;
        }
      }
      if (_invalid == null) return view;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text('当前五线谱无法排版，请缩小或切换简谱。\n$_invalid'),
        ),
      );
    },
  );
}
