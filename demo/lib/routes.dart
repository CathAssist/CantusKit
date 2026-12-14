import 'package:cantus_core/cantus_core.dart';
import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'score.dart';
import 'studio.dart';

class Routes extends StatefulWidget {
  const Routes(this.s, {super.key});
  final Studio s;
  @override
  State<Routes> createState() => _RoutesState();
}

class _RoutesState extends State<Routes> with AutomaticKeepAliveClientMixin {
  Studio get s => widget.s;
  late final sections = [...?s.route.plan?.sections];
  late int last = s.doc.score.measures.length;
  int first = 1;
  String line = '';
  late String fixed = s.route.verse ?? '';
  late bool reuse = s.route.reuse;
  late bool custom = sections.isNotEmpty;
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final score = s.doc.score;
    final lines = {'': '自动选择', for (final l in s.doc.lines) l: '第 $l 段'};
    final visits = s.control.timeline.visits;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          sliver: SliverList.list(
            children: [
              const Text('演唱路线', style: bold),
              const SizedBox(height: 14),
              Segments(
                const {false: Text('按谱反复'), true: Text('自选顺序')},
                custom,
                (v) => setState(() => custom = v),
              ),
              const SizedBox(height: 16),
              if (!custom) ...[
                setting(
                  '固定歌词',
                  Choice(lines, fixed, (v) => setState(() => fixed = v)),
                ),
                const SizedBox(height: 10),
                if (score.daCapoFine case final fine?)
                  Text(
                    score.daCapoVerses.isNotEmpty && fixed.isEmpty
                        ? '自由节奏共 ${score.daCapoVerses.length} 段，每段唱完按 D.C. 从头唱到第 ${fine + 1} 小节的 Fine。'
                        : '末尾按 D.C. 从头再唱，到第 ${fine + 1} 小节的 Fine 结束。',
                    style: dim,
                  )
                else
                  Text(
                    score.repeats.isEmpty
                        ? '原谱没有反复记号。'
                        : [
                            for (final r in score.repeats)
                              '第 ${r.start + 1}–${r.end} 小节 × ${r.times}${r.firstEnding == null ? '' : '（一、二房）'}',
                          ].join('\n'),
                    style: dim,
                  ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: Choice(
                        {
                          for (var i = 1; i <= score.measures.length; i++)
                            i: '第 $i 小节',
                        },
                        first,
                        (v) => setState(() {
                          first = v;
                          if (last < first) last = first;
                        }),
                        tip: '起始小节',
                      ),
                    ),
                    const Text(' 至 ', style: dim),
                    Expanded(
                      child: Choice(
                        {
                          for (var i = first; i <= score.measures.length; i++)
                            i: '第 $i 小节',
                        },
                        last,
                        (v) => setState(() => last = v),
                        tip: '结束小节',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Choice(
                        lines,
                        line,
                        (v) => setState(() => line = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => setState(() {
                        sections.add(
                          PerformanceSection(
                            first - 1,
                            last,
                            verse: line.isEmpty ? null : line,
                          ),
                        );
                      }),
                      child: const Text('添加选段'),
                    ),
                  ],
                ),
                if (s.doc.lines.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      sections
                        ..clear()
                        ..addAll(
                          PerformancePlan.verses(score, s.doc.lines).sections,
                        );
                    }),
                    child: const Text('按歌词顺序唱完所有段落'),
                  ),
                for (final (i, item) in sections.indexed)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${i + 1}.  小节 ${item.start + 1}–${item.end}  ·  ${lines[item.verse ?? '']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      tool(
                        '上移',
                        Icons.arrow_upward,
                        i == 0
                            ? null
                            : () => setState(
                                () => sections.insert(
                                  i - 1,
                                  sections.removeAt(i),
                                ),
                              ),
                      ),
                      tool(
                        '删除',
                        Icons.close,
                        () => setState(() => sections.removeAt(i)),
                      ),
                    ],
                  ),
              ],
              Row(
                children: [
                  const Text('复用共用尾句', style: dim),
                  const Spacer(),
                  Switch(
                    value: reuse,
                    onChanged: (v) => setState(() => reuse = v),
                  ),
                ],
              ),
              FilledButton(
                onPressed: custom && sections.isEmpty
                    ? null
                    : () {
                        try {
                          s.changeRoute(
                            RouteSpec(
                              plan: custom ? PerformancePlan(sections) : null,
                              verse: !custom && fixed.isNotEmpty ? fixed : null,
                              reuse: reuse,
                            ),
                          );
                        } catch (e) {
                          message(context, '无法应用路线 · $e');
                        }
                      },
                child: const Text('应用并回到起点'),
              ),
              const SizedBox(height: 22),
              const Divider(),
              const SizedBox(height: 18),
              Text('当前顺序  ·  ${visits.length} 小节', style: bold),
              const SizedBox(height: 8),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          sliver: SliverList.builder(
            itemCount: visits.length,
            itemBuilder: (_, index) {
              final v = visits[index];
              return InkWell(
                onTap: () => s.seek(v.start),
                child: ValueListenableBuilder(
                  valueListenable: s.player.current,
                  builder: (_, current, child) => ColoredBox(
                    color: current.$1 == v ? accentSurface : Colors.transparent,
                    child: child,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Text(clockText(v.start), style: dim),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            '第 ${v.measure + 1} 小节 · 第 ${v.pass} 轮${v.verse == null ? '' : ' · 第 ${v.verse} 段'}',
                          ),
                        ),
                        const Icon(Icons.chevron_right, size: 17, color: muted),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
