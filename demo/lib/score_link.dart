import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'score_file.dart';

/// No parameter selects the bundled example. A bad link must not silently
/// open a different score or include a signed URL in the error message.
Uri? initialScoreLink(Uri? page) {
  if (page == null || !page.hasQuery) return null;
  const invalid = FormatException('mxl 参数无效，请提供一个 HTTP 或 HTTPS 乐谱链接。');
  // queryParametersAll would also decode malformed values in unrelated fields.
  String? encoded;
  for (final field in page.query.split('&')) {
    if (field == 'mxl') throw invalid;
    if (!field.startsWith('mxl=')) continue;
    if (encoded != null) throw invalid;
    encoded = field.substring('mxl='.length);
  }
  if (encoded == null) return null;
  final String value;
  try {
    // Decode the outer URL once, keeping escapes in the score URL intact.
    value = Uri.decodeQueryComponent(encoded);
  } on FormatException {
    throw invalid;
  }
  return scoreLink(value) ?? (throw invalid);
}

Uri? scoreLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.host.contains('%') ||
      uri.port < 1 ||
      uri.port > 65535) {
    return null;
  }
  return uri.removeFragment();
}

String scoreLinkName(Uri uri) {
  // Never display query parameters or use decoded path separators in exports.
  try {
    final name = uri.pathSegments.lastOrNull?.trim() ?? '';
    if (name.isNotEmpty && !RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(name)) {
      return name;
    }
  } on FormatException {
    // Non-UTF-8 paths can still return a valid score.
  }
  return '网络乐谱';
}

/// One import attempt. A retry gets a new request and cancellation signal.
class ScoreDownload {
  ScoreDownload(this.uri);

  final Uri uri;
  final _abort = Completer<void>();

  // Closing a browser client alone cannot stop a response after its headers.
  void cancel() {
    if (!_abort.isCompleted) _abort.complete();
  }

  Future<Uint8List> _fetch(http.Client client) async {
    final response = await client.send(
      http.AbortableRequest('GET', uri, abortTrigger: _abort.future),
    );
    if (response.statusCode == 204) {
      throw const FormatException('乐谱内容为空。');
    }
    if (response.statusCode != 200) {
      throw FormatException('下载失败（HTTP ${response.statusCode}）。');
    }
    return readScoreBytes(response.contentLength, () => response.stream);
  }

  Future<Uint8List> read({http.Client? client}) async {
    client ??= http.Client();
    try {
      return await _fetch(client).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const FormatException('下载超时，请重试。');
    } on http.ClientException {
      throw const FormatException(
        kIsWeb ? '下载失败，请检查网络、链接和服务器的跨域设置。' : '下载失败，请检查网络和链接。',
      );
    } finally {
      cancel();
      client.close();
    }
  }
}

Future<Uri?> askScoreLink(BuildContext context) {
  final form = GlobalKey<FormState>();
  Uri? link;
  return showDialog<Uri>(
    context: context,
    builder: (context) {
      void submit() {
        if (form.currentState!.validate()) Navigator.pop(context, link);
      }

      return AlertDialog(
        title: const Text('从链接导入'),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        content: SizedBox(
          width: 440,
          child: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '乐谱链接',
                hintText: 'https://…',
                errorMaxLines: 2,
              ),
              validator: (value) {
                link = scoreLink(value ?? '');
                return link == null ? '请输入有效的 HTTP 或 HTTPS 链接' : null;
              },
              onFieldSubmitted: (_) => submit(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: submit, child: const Text('导入')),
        ],
      );
    },
  );
}
