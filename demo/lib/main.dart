import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import 'browser.dart' if (dart.library.io) 'desktop.dart';
import 'components.dart';
import 'score.dart';
import 'score_pdf.dart';
import 'studio.dart';
import 'workspace.dart';

void main() => runApp(
  MaterialApp(
    title: 'CantusKit · 咏谱',
    debugShowCheckedModeBanner: false,
    theme: studioTheme(),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const Demo(),
  ),
);

const samples = {
  'advent': ('将临期进堂咏和声', '四声部 · 三段歌词'),
  'father': ('父亲啊父亲', '和弦标记 · 共用尾句'),
  'alleluia': ('福音前欢呼阿肋路亚', '6/8 拍 · 歌词延唱'),
  'dream': ('梦开始的地方', '跨小节延音'),
  'morning': ('晨光', '四声部与管风琴'),
  'choir': ('错拍合唱', '同谱表多声部 · 反复变速'),
};

enum _Output { pdf, print, wav, xml }

class Demo extends StatefulWidget {
  const Demo({super.key});

  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  late final ScoreFiles files;
  late final AppLifecycleListener lifecycle;
  Studio? studio;
  int generation = 0;
  String? error;
  bool dragging = false, loading = false, exporting = false;

  @override
  void initState() {
    super.initState();
    files = ScoreFiles((value) {
      if (value != dragging) setState(() => dragging = value);
    }, _open);
    lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        await studio?.player.close();
        return AppExitResponse.exit;
      },
    );
    _sample(samples.keys.first);
  }

  Future<void> _choose() async {
    try {
      await files.choose();
    } catch (e) {
      if (mounted) setState(() => error = '无法选择乐谱 · $e');
    }
  }

  void _sample(String key) => _open(
    '${samples[key]!.$1}.musicxml',
    () => rootBundle.loadString('assets/$key.musicxml'),
    example: true,
  );

  Future<void> _open(
    String name,
    Future<String> Function() read, {
    bool example = false,
  }) async {
    final current = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final source = await read();
      if (!mounted || current != generation) return;
      final next = Studio(
        Document.read(name, source, example: example),
        localUrl,
      );
      Navigator.of(context).popUntil((r) => r.isFirst);
      studio?.dispose();
      studio = next;
      next.player.prepare();
    } catch (e) {
      if (!mounted || current != generation) return;
      final detail = e is FormatException ? e.message : e.toString();
      error = '无法打开 $name · $detail';
    } finally {
      if (mounted && current == generation) setState(() => loading = false);
    }
  }

  Future<void> _export(_Output output) async {
    if (studio == null || loading || exporting) return;
    final s = studio!;
    final name = s.doc.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    setState(() {
      exporting = true;
      error = null;
    });
    try {
      switch (output) {
        case _Output.print:
        case _Output.pdf:
          final bytes = await scorePdf(
            s,
            View.of(context),
            cancelled: () => !mounted || studio != s,
          );
          if (bytes == null || !mounted || studio != s) return;
          if (output == _Output.print) {
            await Printing.layoutPdf(
              name: '$name.pdf',
              format: scorePaper,
              dynamicLayout: false,
              onLayout: (_) => bytes,
            );
          } else {
            await save('$name.pdf', bytes, 'application/pdf');
          }
        case _Output.wav:
          final bytes = await s.exportWave();
          if (mounted && bytes != null && studio == s) {
            await save('$name.wav', bytes, 'audio/wav');
          }
        case _Output.xml:
          await save(
            '$name.normalized.musicxml',
            utf8.encode(s.doc.xml),
            'application/xml;charset=utf-8',
          );
      }
    } catch (e) {
      final action = output == _Output.print ? '打印' : '导出';
      final detail = e is UnsupportedError ? e.message : e.toString();
      if (mounted && studio == s) setState(() => error = '$action失败 · $detail');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  void dispose() {
    lifecycle.dispose();
    files.dispose();
    studio?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => files.dropTarget(_page(context));

  Widget _page(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Stack(
        children: [
          Column(
            children: [
              Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  _header(MediaQuery.sizeOf(context).width),
                  if (loading || exporting)
                    const LinearProgressIndicator(minHeight: 3),
                ],
              ),
              if (error != null)
                Container(
                  color: const Color(0xffffeded),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, color: Colors.red),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          error!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      tool(
                        '关闭',
                        Icons.close,
                        () => setState(() => error = null),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: studio == null
                    ? Center(
                        child: loading
                            ? const CircularProgressIndicator()
                            : OutlinedButton(
                                onPressed: _choose,
                                child: const Text('拖入或选择 MusicXML 文件'),
                              ),
                      )
                    : Workspace(studio!, key: ObjectKey(studio)),
              ),
            ],
          ),
          if (dragging)
            Positioned.fill(
              child: ColoredBox(
                color: accentSurface.withAlpha(238),
                child: Container(
                  margin: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(width: 2, color: brandGreen),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.upload_file_rounded, size: 60, color: accent),
                      SizedBox(height: 14),
                      Text(
                        '松开以打开乐谱',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text('MusicXML / XML · 仅在本机处理', style: dim),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _header(double width) {
    final small = width < 700;
    return Container(
      height: small ? 58 : 70,
      padding: EdgeInsets.symmetric(horizontal: small ? 12 : 26),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/cantuskit.png',
            width: small ? 32 : 38,
            height: small ? 32 : 38,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 10),
          Text(
            'CantusKit',
            style: TextStyle(
              color: accent,
              fontSize: small ? 18 : 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -.7,
            ),
          ),
          if (width >= 890) ...[
            const SizedBox(width: 10),
            const Text('咏谱', style: TextStyle(fontSize: 17, color: muted)),
          ],
          const Spacer(),
          if (width >= 960) ...[
            const Text('将 MusicXML 文件拖入窗口', style: dim),
            const SizedBox(width: 22),
          ],
          PopupMenuButton<String>(
            tooltip: '示例乐谱',
            position: PopupMenuPosition.under,
            onSelected: _sample,
            itemBuilder: (_) => [
              for (final e in samples.entries)
                PopupMenuItem(
                  value: e.key,
                  height: 62,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.value.$1, style: bold),
                      Text(e.value.$2, style: dim),
                    ],
                  ),
                ),
            ],
            child: small
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.library_music_outlined),
                  )
                : const Row(
                    children: [
                      Icon(Icons.library_music_outlined, size: 19),
                      SizedBox(width: 7),
                      Text('示例乐谱'),
                      SizedBox(width: 4),
                      Icon(Icons.expand_more_rounded, size: 18),
                    ],
                  ),
          ),
          SizedBox(width: small ? 4 : 20),
          FilledButton.icon(
            onPressed: _choose,
            style: small
                ? FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  )
                : null,
            icon: const Icon(Icons.file_upload_outlined, size: 19),
            label: Text(small ? '导入' : '导入乐谱'),
          ),
          if (studio != null) ...[
            if (!small) const SizedBox(width: 10),
            Semantics(
              container: true,
              child: PopupMenuButton<_Output>(
                tooltip: '导出',
                position: PopupMenuPosition.under,
                enabled: !exporting && !loading,
                onSelected: _export,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _Output.print, child: Text('打印乐谱')),
                  PopupMenuItem(value: _Output.pdf, child: Text('导出乐谱 PDF')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: _Output.wav, child: Text('导出当前混音 WAV')),
                  PopupMenuItem(
                    value: _Output.xml,
                    child: Text('导出规范化 MusicXML'),
                  ),
                ],
                child: small
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.download_rounded),
                      )
                    : Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          border: Border.all(color: border),
                          borderRadius: radius,
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.file_download_outlined, size: 19),
                            const SizedBox(width: 6),
                            const Text('导出'),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
