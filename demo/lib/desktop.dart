import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'playback.dart';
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

bool _initialized = false;

/// Use a real local file for native decoders. This also works in the macOS
/// sandbox without running a loopback HTTP server.
Future<LocalUrl> localUrl(Uint8List bytes, String mime) async {
  if (!_initialized) {
    JustAudioMediaKit.title = 'CantusKit';
    JustAudioMediaKit.ensureInitialized(linux: true, windows: true);
    _initialized = true;
  }
  return writeTrack(bytes);
}

Future<LocalUrl> writeTrack(Uint8List bytes) async {
  final dir = await Directory.systemTemp.createTemp('cantus-');
  final file = File.fromUri(dir.uri.resolve('track.wav'));
  try {
    await file.writeAsBytes(bytes);
    return (
      uri: file.uri,
      revoke: () async {
        await dir.delete(recursive: true);
      },
    );
  } catch (_) {
    await dir.delete(recursive: true);
    rethrow;
  }
}
