import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_playback/cantus_synthesis.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'routes.dart';
import 'details.dart';
import 'studio.dart';

extension on BuiltInTone {
  String get label => switch (this) {
    BuiltInTone.piano => '钢琴',
    BuiltInTone.softGrand => '柔音钢琴',
    BuiltInTone.electricPiano => '电钢琴',
    BuiltInTone.musicBox => '八音盒',
    BuiltInTone.pipeOrgan => '管风琴',
    BuiltInTone.nylonGuitar => '尼龙吉他',
    BuiltInTone.harp => '竖琴',
    BuiltInTone.strings => '弦乐',
    BuiltInTone.choir => '合唱',
    BuiltInTone.flute => '长笛',
    BuiltInTone.warmPad => '暖音垫',
  };
}

class Inspector extends StatelessWidget {
  const Inspector(this.s, {super.key});
  final Studio s;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        const TabBar(
          indicatorColor: brandGreen,
          dividerColor: border,
          labelColor: accent,
          unselectedLabelColor: muted,
          labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          labelPadding: EdgeInsets.zero,
          tabs: [
            _Tab(Icons.tune_rounded, '声部'),
            _Tab(Icons.alt_route_rounded, '路线'),
            _Tab(Icons.info_outline_rounded, '详情'),
          ],
        ),
        Expanded(
          child: TabBarView(children: [_Mixer(s), Routes(s), Details(s)]),
        ),
      ],
    ),
  );
}

class _Tab extends StatelessWidget {
  const _Tab(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Tab(
    height: 55,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 18), const SizedBox(width: 7), Text(label)],
    ),
  );
}

class _Mixer extends StatelessWidget {
  const _Mixer(this.s);
  final Studio s;

  void _reset() {
    s.mix(() {
      for (final v in s.doc.voices) {
        s.control.setSolo(v, false);
        s.control.setMuted(v, false);
        s.control.setVolume(v, 1);
        s.control.setVisible(v, true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = s.control;
    final voices = s.doc.voices;
    final visible = c.visibleVoices;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      children: [
        Row(
          children: [
            const Text('声部混音', style: bold),
            const SizedBox(width: 8),
            Text('${visible.length}/${voices.length}', style: dim),
            const Spacer(),
            TextButton.icon(
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                foregroundColor: muted,
                textStyle: const TextStyle(fontSize: 13),
              ),
              onPressed: _reset,
              icon: const Icon(Icons.replay_rounded, size: 16),
              label: const Text('重置'),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: s.player,
          builder: (_, _) => _metronome(),
        ),
        const Divider(),
        for (final (i, v) in voices.indexed) ...[
          _voice(i, v, visible.contains(v)),
          const Divider(),
        ],
        const SizedBox(height: 20),
        const Text('歌词与谱面', style: bold),
        if (s.doc.singers.isNotEmpty) ...[
          const SizedBox(height: 14),
          setting(
            '跟唱声部',
            Choice(
              {
                -1: '全部声部',
                for (final v in s.doc.singers)
                  voices.indexOf(v): s.doc.voiceName(v),
              },
              c.followVoice == null ? -1 : voices.indexOf(c.followVoice!),
              (i) => s.edit(() => c.followVoice = i < 0 ? null : voices[i]),
            ),
          ),
          const SizedBox(height: 12),
          if (!s.staff)
            Segments(
              const {
                JianpuLyricMode.automatic: Text('自动'),
                JianpuLyricMode.shared: Text('共享歌词'),
                JianpuLyricMode.perVoice: Text('分声部'),
              },
              s.lyrics,
              (mode) => s.edit(() => s.lyrics = mode),
            )
          else
            const Text('五线谱按声部分别显示歌词', style: dim),
        ] else
          const Text('此谱没有歌词', style: dim),
        const SizedBox(height: 14),
        if (!s.staff)
          setting(
            '简谱八度',
            Choice(
              {
                for (int n = -9; n <= 9; n++)
                  n: n == 0 ? '原始八度' : '${n > 0 ? '+' : ''}$n 八度',
              },
              s.octave,
              (n) => s.edit(() => s.octave = n),
            ),
          ),
        for (final (label, value, update) in [
          ('显示和弦标记', s.harmonies, (bool on) => s.harmonies = on),
          ('播放时自动滚动', s.followPlayback, (bool on) => s.followPlayback = on),
        ])
          MergeSemantics(
            child: Row(
              children: [
                Text(label, style: dim),
                const Spacer(),
                Switch(
                  value: value,
                  onChanged: (on) => s.edit(() => update(on)),
                ),
              ],
            ),
          ),
        const Divider(),
        const SizedBox(height: 16),
        setting(
          '空间混响',
          Choice(
            {0.0: '关闭', .16: '自然', .42: '大厅', .8: '教堂'},
            s.sound.ambience,
            (value) {
              s.sound.ambience = value;
              s.renderAgain();
            },
          ),
        ),
        const SizedBox(height: 12),
        setting(
          '总音量',
          Slider(
            value: s.sound.volume,
            onChanged: (v) => s.mix(() => s.sound.volume = v),
          ),
        ),
      ],
    );
  }

  Widget _metronome() {
    final sound = s.sound;
    final warning = s.player.metronomeError;
    final available = warning == null && s.player.error == null;
    final enabled = available && sound.metronome;
    return Column(
      children: [
        Row(
          children: [
            const ExcludeSemantics(child: Text('节拍器', style: dim)),
            const SizedBox(width: 16),
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  label: '节拍器音量',
                  child: Slider(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 16,
                    ),
                    value: sound.metronomeVolume,
                    onChanged: enabled
                        ? (v) => s.mix(() => sound.metronomeVolume = v)
                        : null,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 45,
              child: ExcludeSemantics(
                child: Text(
                  '${(sound.metronomeVolume * 100).round()}%',
                  style: dim.copyWith(fontSize: 12),
                  textAlign: TextAlign.right,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              container: true,
              label: '节拍器',
              child: Switch(
                value: enabled,
                onChanged: available
                    ? (on) => s.mix(() => sound.metronome = on)
                    : null,
              ),
            ),
          ],
        ),
        if (warning != null) Text(warning, style: dim),
      ],
    );
  }

  Widget _voice(int i, Voice v, bool visible) {
    final c = s.control;
    final color = const [
      accent,
      Color(0xff168e88),
      Color(0xffd48728),
      Color(0xff4377dc),
      Color(0xffbf5280),
    ][i % 5];
    final part = s.doc.score.parts[v.part]!;
    final selected = s.sound.programs[v] ?? 0;
    // A part can select different instruments on individual notes.
    final program = selected == 0
        ? part.instruments.values.singleOrNull?.program
        : selected;
    final label = selected == 0 && part.instruments.length > 1
        ? '跟随原谱'
        : (BuiltInTone.fromProgram(program) ?? BuiltInTone.piano).label;
    final volume = c.volume(v);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: .11),
                child: Text(
                  s.doc.badge(i),
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tooltip(
                      message:
                          '${v.part} · staff ${v.staff} · voice ${v.voice}',
                      child: Text(
                        s.doc.voiceName(v),
                        style: bold.copyWith(fontSize: 14),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuButton<int>(
                      tooltip: '切换音色',
                      initialValue: selected,
                      onSelected: (id) {
                        if (id == selected) return;
                        if (id == 0) {
                          s.sound.programs.remove(v);
                        } else {
                          s.sound.programs[v] = id;
                        }
                        s.renderAgain();
                      },
                      itemBuilder: (_) => [
                        for (final (id, name) in [
                          (0, '跟随原谱'),
                          for (final option in BuiltInTone.values)
                            (option.program, option.label),
                        ])
                          CheckedPopupMenuItem(
                            value: id,
                            checked: id == selected,
                            height: 44,
                            child: Text(name),
                          ),
                      ],
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              label,
                              style: dim.copyWith(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(
                            Icons.expand_more_rounded,
                            size: 15,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              tool(
                visible ? '隐藏声部' : '显示声部',
                visible
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                () => s.edit(() => c.setVisible(v, !visible)),
                active: visible,
              ),
              const SizedBox(width: 6),
              _switch(
                'M',
                '静音',
                c.isMuted(v),
                const Color(0xffd45061),
                () => s.mix(() => c.setMuted(v, !c.isMuted(v))),
              ),
              const SizedBox(width: 6),
              _switch(
                'S',
                '独奏',
                c.isSolo(v),
                accent,
                () => s.mix(() => c.setSolo(v, !c.isSolo(v))),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              SizedBox(
                width: 36,
                child: Icon(
                  c.gain(v) == 0
                      ? Icons.volume_off_outlined
                      : Icons.volume_up_outlined,
                  color: muted,
                  size: 17,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: 22,
                  child: Slider(
                    value: volume,
                    activeColor: c.gain(v) == 0 ? muted : color,
                    onChanged: (value) => s.mix(() => c.setVolume(v, value)),
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(
                  '${(volume * 100).round()}%',
                  style: dim.copyWith(fontSize: 12),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _switch(
    String label,
    String tip,
    bool on,
    Color color,
    VoidCallback change,
  ) => Tooltip(
    message: tip,
    child: Semantics(
      button: true,
      toggled: on,
      label: tip,
      child: InkWell(
        onTap: change,
        borderRadius: radius,
        child: Container(
          width: 30,
          height: 29,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? color : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: on ? color : border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: on ? Colors.white : muted,
            ),
          ),
        ),
      ),
    ),
  );
}
