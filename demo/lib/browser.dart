// All file IO stays in the browser. MusicXML files never leave the page.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'playback.dart';
import 'score_file.dart';

class ScoreFiles {
  ScoreFiles(this.onDrag, this.onOpen) {
    for (final type in _events) {
      web.window.addEventListener(type, _listener, true.toJS);
    }
    _input.hidden = true.toJS;
    web.document.body!.appendChild(_input);
    _change = _input.onChange.listen((_) => _read(_input.files));
  }

  final void Function(bool) onDrag;
  final OpenScore onOpen;
  final _input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.musicxml,.xml,.mxl';
  late final StreamSubscription<web.Event> _change;
  static const _events = ['dragenter', 'dragover', 'dragleave', 'drop'];
  late final _listener = _handle.toJS;

  Widget dropTarget(Widget child) => child;

  Future<void> choose() async {
    _input.value = '';
    _input.click();
  }

  void _handle(web.DragEvent event) {
    // desktop_drop also registers a window handler on web. Consume the drop
    // here so browsers without filesystem entries can use FileList directly.
    event.stopImmediatePropagation();
    // Browsers can clear the drag data before reporting a cancelled drag.
    if (event.type == 'dragleave') {
      if (event.relatedTarget == null) onDrag(false);
      return;
    }
    if (event.type == 'drop') onDrag(false);
    final data = event.dataTransfer;
    if (data == null || !data.types.toDart.any((t) => t.toDart == 'Files')) {
      return;
    }
    event.preventDefault();
    switch (event.type) {
      case 'dragenter':
      case 'dragover':
        data.dropEffect = 'copy';
        onDrag(true);
      case 'drop':
        _read(data.files);
    }
  }

  void _read(web.FileList? files) {
    if (files == null || files.length == 0) return;
    // Capture the File synchronously, before the drop event's data expires.
    final file = files.item(0)!;
    final count = files.length;
    onOpen(file.name, () async {
      checkScoreFile(file.name, count);
      return readScoreBytes(file.size, () async* {
        yield (await file.arrayBuffer().toDart).toDart.asUint8List();
      });
    });
  }

  void dispose() {
    _change.cancel();
    _input.remove();
    for (final type in _events) {
      web.window.removeEventListener(type, _listener, true.toJS);
    }
  }
}

LocalUrl localUrl(Uint8List bytes, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  return (
    uri: Uri.parse(url),
    revoke: () async => web.URL.revokeObjectURL(url),
  );
}

Future<void> save(String name, Uint8List bytes, String mime) async {
  final url = localUrl(bytes, mime);
  (web.HTMLAnchorElement()
        ..href = url.uri.toString()
        ..download = name)
      .click();
  Future.delayed(const Duration(seconds: 1), url.revoke);
}
