import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/widgets.dart';

abstract interface class ScoreTypography {
  String? get noteFamily;
  String? get lyricFamily;
  Color get ink;
  Color get secondary;
}

/// Both notations use the same palette, fonts and overlay settings.
@immutable
abstract class ScoreStyle implements ScoreTypography {
  const ScoreStyle({
    this.noteFamily,
    this.lyricFamily,
    this.ink = const Color(0xff17202a),
    this.lyricInk = const Color(0xff283039),
    this.secondary = const Color(0xff52616c),
    this.highlight = const Color(0xff186235),
    this.playhead = const Color(0xff56bf42),
    this.showHarmonies = true,
  });

  @override
  final String? noteFamily, lyricFamily;
  @override
  final Color ink, secondary;
  final Color lyricInk, highlight;

  /// Tint for the current measure and the vertical playback cursor.
  final Color playhead;

  /// Show chord symbols from the visible source parts above each system.
  final bool showHarmonies;
}

class ScoreHeader extends StatelessWidget {
  const ScoreHeader(
    this.score,
    this.style,
    this.width, {
    super.key,
    this.keyName,
    this.meter,
    this.showTempo = true,
  });
  final Score score;
  final String? keyName;
  final TimeSignature? meter;
  final bool showTempo;
  final ScoreTypography style;
  final double width;

  String credits(Locale? locale) {
    final authors = score.creators;
    if (locale == null || locale.languageCode != 'zh') {
      return authors.map((c) => c.name).join('\n');
    }
    final traditional =
        locale.scriptCode == 'Hant' ||
        (locale.scriptCode == null &&
            const {'TW', 'HK', 'MO'}.contains(locale.countryCode));
    // Normalize common labels already included in the creator text.
    final words = RegExp(r'^作[词詞]\s*[：:]\s*|\s+[词詞]$');
    final music = RegExp(r'^作曲\s*[：:]\s*|\s+曲$');
    final role = traditional ? '作詞' : '作词';
    return [
      for (final c in authors.where((c) => c.type == 'lyricist'))
        '$role：${c.name.replaceAll(words, '')}',
      for (final c in authors.where((c) => c.type == 'composer'))
        '作曲：${c.name.replaceAll(music, '')}',
      for (final c in authors)
        if (c.type != 'lyricist' && c.type != 'composer') c.name,
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final bar = score.measures.first;
    final meter = this.meter;
    final unit = (width / 20).clamp(16.0, 22.0);
    final text = TextStyle(
      fontFamily: style.noteFamily,
      fontSize: unit * .86,
      height: 1.15,
      color: style.ink,
      fontWeight: FontWeight.w500,
    );
    final tempo = bar.tempo.toStringAsFixed(bar.tempo % 1 == 0 ? 0 : 1);
    return Padding(
      padding: EdgeInsets.only(bottom: unit * .89),
      child: DefaultTextStyle(
        style: text,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (score.title?.isNotEmpty == true)
              Padding(
                padding: EdgeInsets.only(bottom: unit * .88),
                child: Text(
                  score.title!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: style.lyricFamily,
                    fontWeight: FontWeight.w600,
                    fontSize: unit * 1.42,
                    height: 1.32,
                    letterSpacing: unit * .04,
                  ),
                ),
              ),
            OverflowBar(
              spacing: unit * .9,
              overflowSpacing: unit * .45,
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                Wrap(
                  spacing: unit * .75,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (keyName != null) Text('1 = $keyName'),
                    if (meter != null)
                      DefaultTextStyle(
                        style: text.copyWith(fontSize: unit * .69, height: 1),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${meter.beats}'),
                            Container(
                              height: 1.1,
                              width: unit * .78,
                              color: style.ink,
                            ),
                            Text('${meter.beatType}'),
                          ],
                        ),
                      ),
                    if (showTempo)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CustomPaint(
                            size: Size(unit * .59, unit),
                            painter: _QuarterNote(style.ink),
                          ),
                          Text(' = $tempo'),
                        ],
                      ),
                  ],
                ),
                if (score.creators.isNotEmpty)
                  Text(
                    credits(locale),
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      color: style.secondary,
                      fontFamily: style.lyricFamily,
                      fontSize: unit * .83,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuarterNote extends CustomPainter {
  const _QuarterNote(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final brush = Paint()..color = ink;
    canvas.drawRect(Rect.fromLTWH(h * .417, h * .08, h * .066, h * .68), brush);
    canvas.save();
    canvas.translate(h * .253, h * .76);
    canvas.rotate(-.44);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: h * .486, height: h * .325),
      brush,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_QuarterNote oldDelegate) => oldDelegate.ink != ink;
}
