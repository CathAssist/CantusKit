import 'package:cantus_core/cantus_core.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'score.dart';
import 'studio.dart';

class Details extends StatelessWidget {
  const Details(this.s, {super.key});
  final Studio s;

  @override
  Widget build(BuildContext context) {
    final score = s.doc.score;
    final time = s.control.timeline;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('乐谱信息', style: bold),
        const SizedBox(height: 10),
        Text(s.doc.name, style: dim),
        _item('小节 / 声部', '${score.measures.length} / ${s.doc.voices.length}'),
        _item('每拍刻度', '${score.ticksPerQuarter}'),
        _item('歌词行号', s.doc.lines.isEmpty ? '无' : s.doc.lines.join('、')),
        _item('谱面音符', '${score.notation.length}（含休止）'),
        _item('演唱事件', '${time.events.length}'),
        _item('合并后起音', '${time.soundingNotes.length}'),
        _item('和弦标记', '${score.measures.expand((m) => m.harmonies).length}'),
        const SizedBox(height: 12),
        const Divider(),
        const SizedBox(height: 14),
        const Text('当前小节与音符', style: bold),
        ValueListenableBuilder(
          valueListenable: s.player.current,
          builder: (_, selection, _) {
            final (visit, events) = selection;
            if (visit == null) return const Text('已结束');
            final i = visit.measure;
            final m = score.measures[i];
            final frame = s.control.at(s.player.position.value);
            final columns = score.columns(
              i,
              1,
              minGap: 0,
              voices: s.control.visibleVoices,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _item('谱面 / 轮次', '${m.number ?? i + 1} / ${visit.pass}'),
                _item(
                  '速度 BPM',
                  [
                    number(m.tempo),
                    for (final change in m.tempoChanges)
                      '${number(change.bpm)} @${change.tick}',
                  ].join(' → '),
                ),
                _item('对齐刻度', columns.keys.join(' · ')),
                if (m.harmonies.isNotEmpty)
                  _item(
                    '和弦',
                    m.harmonies.map((h) => '${h.text} @${h.tick}').join(' · '),
                  ),
                _item(
                  '可见 / 混音',
                  '${frame.visible.length} / ${frame.audible.length}',
                ),
                _item('跟唱', frame.lyrics.map((e) => e.lyric).join(' · ')),
                for (final event in events) _note(event, m),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        const Divider(),
        const SizedBox(height: 14),
        const Text('原谱乐器', style: bold),
        for (final p in score.parts.values)
          _item(
            p.id,
            [
              p.name,
              for (final inst in p.instruments.values)
                '${inst.name} · 通道 ${inst.channel ?? '–'} · 音色 ${inst.program ?? '–'}',
            ].join('\n'),
          ),
        const SizedBox(height: 16),
        Text('导入诊断  ·  ${score.diagnostics.length}', style: bold),
        if (score.diagnostics.isEmpty) const Text('未报告问题', style: dim),
        for (final d in score.diagnostics)
          _item('${d.part} / ${d.measure + 1}', switch (d.feature) {
            'duplicate-lyric-number' => '已重新编号重复歌词行',
            'grace-type' => '不支持的倚音时值，按八分音符显示',
            _ => d.feature,
          }),
      ],
    );
  }

  Widget _note(Occurrence e, Measure m) {
    final n = e.note;
    final pitch = n.pitch;
    final detail = s.doc.score.notation[n.id]!;
    final staff = m.staffAt(n.voice, n.start);
    final line = s.control.timeline.lyricLineOf(e);
    final labels = [
      if (pitch == null)
        '休止'
      else
        '${pitch.step}${pitch.octave}${pitch.alter == 0 ? '' : ' (${number(pitch.alter)})'} · MIDI ${number(m.soundingMidi(n)!)}',
      if (detail.grace != null) '倚音',
      ?detail.type,
      if (detail.dots > 0) '附点 × ${detail.dots}',
      if (detail.dynamics != null) '力度 ${number(detail.dynamics!)}%',
      if (detail.beams.isNotEmpty) '符杠 ${detail.beams.length}',
      if (staff.transpose != null) '谱表移调 ${staff.transpose!.chromatic}',
      if (staff.key != null) '五度数 ${staff.key!.fifths}',
      if (detail.chordRootId != null) '和弦',
      if (detail.ties.isNotEmpty) '延音线',
      if (detail.slurs.isNotEmpty) '圆滑线',
      if (detail.timeModification case final mod?)
        '连音 ${mod.actual}:${mod.normal}',
      if (staff.clef != null) '${staff.clef!.sign} 谱号',
      if (staff.time != null) '${staff.time!.beats}/${staff.time!.beatType}',
      if (staff.freeTime) '自由节奏',
    ];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: const BoxDecoration(color: paper, borderRadius: radius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${s.doc.voiceName(n.voice)} · ${n.id}',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          Text(labels.join(' · '), style: dim),
          Text(
            '${e.start.inMilliseconds}–${e.end.inMilliseconds} ms · ${n.length} ticks',
            style: dim,
          ),
          if (line != null)
            Text('${e.lyric} · 第 $line 段 · ${e.lyricSourceId}', style: dim),
        ],
      ),
    );
  }

  Widget _item(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 94, child: Text(label, style: dim)),
        Expanded(child: Text(value)),
      ],
    ),
  );
}
