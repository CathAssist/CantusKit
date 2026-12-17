import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import 'score_file.dart';

const _scores = XTypeGroup(
  label: 'MusicXML',
  extensions: ['musicxml', 'xml', 'mxl'],
);
const _xml = XTypeGroup(label: 'MusicXML', extensions: ['musicxml', 'xml']);
const _pdf = XTypeGroup(label: 'PDF', extensions: ['pdf']);
const _wav = XTypeGroup(label: 'WAV', extensions: ['wav']);

class ScoreFiles {
  ScoreFiles(this.onDrag, this.onOpen);

  final void Function(bool) onDrag;
  final OpenScore onOpen;
  bool _disposed = false;

  Widget dropTarget(Widget child) => DropTarget(
    onDragEntered: (_) => onDrag(true),
    onDragExited: (_) => onDrag(false),
    onDragDone: (details) {
      onDrag(false);
      if (details.files.isNotEmpty) {
        _open(details.files.first, details.files.length);
      }
    },
    child: child,
  );

  Future<void> choose() async {
    final file = await openFile(acceptedTypeGroups: [_scores]);
    if (!_disposed && file != null) _open(file, 1);
  }

  void _open(XFile file, int count) {
    onOpen(file.name, () => readDesktopScore(file, count));
  }

  void dispose() => _disposed = true;
}

Future<Uint8List> readDesktopScore(XFile file, int count) async {
  checkScoreFile(file.name, count);
  // Finder drops may supply a security-scoped bookmark for the macOS sandbox.
  final bookmark = file is DropItem ? file.extraAppleBookmark : null;
  final access =
      bookmark != null &&
      await DesktopDrop.instance.startAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
  try {
    return await readScoreBytes(await file.length(), file.openRead);
  } finally {
    if (access) {
      await DesktopDrop.instance.stopAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
    }
  }
}

Future<void> save(String name, Uint8List bytes, String mime) async {
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: [
      switch (mime) {
        'audio/wav' => _wav,
        'application/pdf' => _pdf,
        _ => _xml,
      },
    ],
  );
  if (location != null) await File(location.path).writeAsBytes(bytes);
}
