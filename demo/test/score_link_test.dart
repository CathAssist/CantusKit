import 'dart:async';
import 'dart:typed_data';

import 'package:cantus_demo/components.dart';
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/score_file.dart';
import 'package:cantus_demo/score_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart';

void main() {
  final uri = Uri.parse('https://example.org/download?id=123');

  test('only accepts HTTP(S) and keeps query parameters out of filenames', () {
    for (final value in [
      '',
      'x',
      'https://',
      'file:///song.xml',
      'https://user:pass@example.org/',
      'http://host:99999/',
      'http://bad host/',
    ]) {
      expect(scoreLink(value), isNull, reason: value);
    }
    expect(scoreLink(' $uri#page '), uri);
    expect(scoreLinkName(uri), 'download');
    expect(scoreLinkName(Uri.parse('https://host/合唱.mxl?k=x')), '合唱.mxl');
    expect(scoreLinkName(Uri.parse('https://host/a%2Fb')), '网络乐谱');
  });

  test('a URL without an extension loads through the byte parser', () async {
    final client = MockClient((request) async {
      expect(request.url, uri);
      expect(request.method, 'GET');
      return http.Response.bytes(fixtureFile('choir').readAsBytesSync(), 200);
    });
    final bytes = await ScoreDownload(uri).read(client: client);
    expect(Document.readBytes(scoreLinkName(uri), bytes).voices, hasLength(4));
  });

  test('reports HTTP errors, empty responses and oversized streams', () async {
    for (final client in [
      MockClient((_) async => http.Response('missing', 404)),
      MockClient((_) async => http.Response('', 200)),
      MockClient((_) async => throw http.ClientException('failed', uri)),
      MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.fromIterable([
            Uint8List(maxScoreBytes),
            [1],
          ]),
          200,
        ),
      ),
    ]) {
      await expectLater(
        ScoreDownload(uri).read(client: client),
        throwsFormatException,
      );
    }
  });

  test('replacing a download aborts the previous request', () async {
    final started = Completer<void>();
    final client = MockClient.streaming((request, _) async {
      started.complete();
      await (request as http.Abortable).abortTrigger;
      throw http.RequestAbortedException(uri);
    });
    final download = ScoreDownload(uri);
    final result = expectLater(
      download.read(client: client),
      throwsFormatException,
    );
    await started.future;
    download.cancel();
    await result;
  });

  testWidgets('timeout aborts a stalled response body', (tester) async {
    final body = StreamController<List<int>>();
    final client = MockClient.streaming((request, _) async {
      final abort = (request as http.Abortable).abortTrigger!;
      unawaited(abort.then((_) => body.close()));
      return http.StreamedResponse(body.stream, 200);
    });
    final result = expectLater(
      ScoreDownload(uri).read(client: client),
      throwsFormatException,
    );
    await tester.pump(const Duration(seconds: 31));
    await result;
    expect(body.isClosed, isTrue);
  });

  testWidgets('narrow dialog validates, submits with Enter and cancels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    Uri? selected;
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => selected = await askScoreLink(context),
              child: const Text('链接'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('链接'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'file:///etc');
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入有效'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '$uri');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(selected, uri);
    await tester.tap(find.text('链接'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(selected, isNull);
  });
}
