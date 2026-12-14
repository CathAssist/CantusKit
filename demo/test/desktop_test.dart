import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cantus_demo/desktop.dart';
import 'package:cantus_demo/score.dart';
import 'package:cantus_demo/score_file.dart';
import 'package:cantus_demo/studio.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a desktop drop opens a local score and clears the overlay', () async {
    final drag = <bool>[];
    late Future<Uint8List> opened;
    final files = ScoreFiles(drag.add, (name, read) {
      expect(name, 'choir.musicxml');
      opened = read();
    });
    addTearDown(files.dispose);
    final target = files.dropTarget(const SizedBox.expand()) as DropTarget;
    target.onDragDone!(
      DropDoneDetails(
        files: [DropItemFile(fixtureFile('choir').absolute.path)],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    expect(drag.last, isFalse);
    expect(
      Document.readBytes('choir.musicxml', await opened).voices,
      hasLength(4),
    );
  });

  test(
    'drop validation rejects multiple, unsupported and oversized scores',
    () async {
      checkScoreFile('四部合唱.MUSICXML', 1);
      checkScoreFile('合唱.MXL', 1);
      await expectLater(
        readDesktopScore(DropItemFile('bad.zip'), 1),
        throwsFormatException,
      );
      await expectLater(
        readDesktopScore(DropItemFile('ok.xml'), 2),
        throwsFormatException,
      );
      await expectLater(
        readScoreBytes(
          maxScoreBytes + 1,
          () => fail('oversized file was read'),
        ),
        throwsFormatException,
      );
    },
  );

  test('a file that grows after the length check is still bounded', () async {
    final file = DropItemFile.fromData(
      Uint8List(maxScoreBytes + 1),
      path: 'growing.xml',
      length: 1,
    );
    await expectLater(
      readDesktopScore(file, 1).then((text) => text.length),
      throwsFormatException,
    );
  });

  test(
    'streaming a score preserves lyrics split inside a UTF-8 character',
    () async {
      const lyric = '<text>晨光</text>';
      final bytes = utf8.encode(lyric);
      final score = await readScoreBytes(bytes.length, () async* {
        yield bytes.sublist(0, 7);
        yield bytes.sublist(7);
      });
      expect(utf8.decode(score), lyric);
    },
  );

  test(
    'closing during a WAV write waits for the file and removes it',
    () async {
      final doc = Document.read('choir.xml', fixture('choir'));
      final writing = Completer<void>();
      final resume = Completer<void>();
      late File track;
      final s = Studio(doc, (bytes, mime) async {
        expect(mime, 'audio/wav');
        writing.complete();
        await resume.future;
        final source = await writeTrack(bytes);
        track = File.fromUri(source.uri);
        expect(track.lengthSync(), bytes.length);
        expect(track.readAsBytesSync().take(4), 'RIFF'.codeUnits);
        return source;
      });
      addTearDown(s.dispose);
      final preparing = s.player.prepare();
      await writing.future;
      final closing = s.player.close();
      resume.complete();
      await closing;
      await preparing;
      expect(track.parent.existsSync(), isFalse);
      expect(s.player.ready, isFalse);
      expect(s.player.error, isNull);
    },
  );
}
