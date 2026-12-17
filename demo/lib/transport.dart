import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'score.dart';
import 'studio.dart';

class Transport extends StatelessWidget {
  const Transport(this.s, {super.key});
  final Studio s;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s.player,
    builder: (context, _) {
      final p = s.player;
      final compact = MediaQuery.sizeOf(context).width < 920;
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tool('上一小节', Icons.skip_previous_rounded, () => s.step(-1), size: 26),
          const SizedBox(width: 6),
          SizedBox.square(
            dimension: compact ? 42 : 50,
            child: IconButton.filled(
              tooltip: p.waiting
                  ? '取消播放'
                  : p.playing
                  ? '暂停'
                  : '播放',
              onPressed: p.error == null ? p.toggle : null,
              icon: p.waiting
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      p.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: compact ? 26 : 33,
                      color: Colors.white,
                    ),
            ),
          ),
          const SizedBox(width: 6),
          tool('下一小节', Icons.skip_next_rounded, () => s.step(1), size: 26),
          if (!compact)
            tool('停止并回到起点', Icons.stop_rounded, () {
              p.pause();
              s.seek(Duration.zero);
            }, size: 24),
        ],
      );
      final progress = ValueListenableBuilder(
        valueListenable: p.position,
        builder: (_, at, _) {
          final visit = p.timeline.visitAt(at);
          final lyrics = s.control
              .at(at)
              .lyrics
              .map((e) => e.lyric)
              .toSet()
              .join(' · ');
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    clockText(at),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text('  /  ${clockText(p.duration)}', style: dim),
                  Expanded(
                    child: Text(
                      lyrics,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: const TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    visit == null
                        ? '已结束'
                        : '第 ${visit.measure + 1} / ${s.doc.score.measures.length} 小节   ·   第 ${visit.pass} 轮',
                    style: dim,
                  ),
                ],
              ),
              SizedBox(
                height: 24,
                child: Slider(
                  value: p.duration == Duration.zero
                      ? 0
                      : (at.inMicroseconds / p.duration.inMicroseconds).clamp(
                          0,
                          1,
                        ),
                  onChangeStart: (_) => p.beginDrag(),
                  onChanged: (v) => p.seek(p.duration * v),
                  onChangeEnd: (_) {
                    p.endDrag();
                    s.edit(() => s.anchor++);
                  },
                ),
              ),
            ],
          );
        },
      );
      final settings = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 80,
            child: Choice(
              {
                for (final speed in [.5, .75, 1.0, 1.25, 1.5, 2.0])
                  speed: '${number(speed)}×',
              },
              s.sound.speed,
              (value) => s.edit(() => p.setSpeed(value)),
              tip: '播放速度',
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: compact ? 68 : 102,
            child: Choice(
              {
                for (int i = -12; i <= 12; i++)
                  i: '${compact ? '' : '移调  '}${i > 0 ? '+' : ''}$i',
              },
              s.sound.transpose,
              (value) {
                s.sound.transpose = value;
                s.configureSound();
              },
              tip: '播放移调（半音）',
            ),
          ),
          if (!compact) ...[
            divider,
            tool(
              '总音量',
              s.sound.volume == 0
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_outlined,
              () => s.mix(() => s.sound.volume = s.sound.volume > 0 ? 0 : .8),
            ),
            SizedBox(
              width: 100,
              child: Slider(
                value: s.sound.volume,
                onChanged: (v) => s.mix(() => s.sound.volume = v),
              ),
            ),
          ],
        ],
      );
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 30,
          vertical: compact ? 10 : 18,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!p.ready && p.error == null) const Text('正在准备播放…', style: dim),
            if (p.playBlocked && p.error == null)
              const Text('浏览器阻止了自动播放，请再次点击播放。', style: dim),
            if (p.error != null)
              Text(
                p.error!,
                style: const TextStyle(color: Colors.red),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            if (compact) progress,
            SizedBox(
              height: compact ? 44 : 52,
              child: Row(
                children: [
                  controls,
                  if (compact)
                    const Spacer()
                  else ...[
                    const SizedBox(width: 28),
                    Expanded(child: progress),
                    const SizedBox(width: 38),
                  ],
                  settings,
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
