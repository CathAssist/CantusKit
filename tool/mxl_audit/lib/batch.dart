import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'inspect.dart';
import 'manifest.dart';

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

// The package version can remain unchanged across different main revisions.
String engineKey() {
  final inputs = <String>['pubspec.lock', 'pubspec.yaml'];
  for (final path in ['bin', 'lib', '../../packages/cantus_core/lib']) {
    inputs.addAll(
      Directory(path)
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .map((f) => f.path)
          .where((s) => s.endsWith('.dart')),
    );
  }
  inputs.sort();
  return _digest(
    jsonEncode([
      Platform.version,
      for (final path in inputs)
        [path, sha256.convert(File(path).readAsBytesSync()).toString()],
    ]),
  );
}

void _atomic(File file, String content) {
  final temp = File('${file.path}.$pid.tmp');
  temp.writeAsStringSync(content, flush: true);
  temp.renameSync(file.path);
}

class Entry {
  final String path;
  final Track? track;
  final Inspection result;
  final String sha;
  final bool cached;
  Entry(
    this.path,
    this.track,
    this.result, {
    this.sha = '',
    this.cached = false,
  });
}

class _Cache {
  final Directory dir;
  final String engine;
  final bool fresh;
  _Cache(this.dir, this.engine, this.fresh);

  (Inspection, bool) inspectFile(
    List<int> bytes,
    String hash,
    List<String> verses,
  ) {
    final key = _digest(jsonEncode([engine, hash, verses]));
    final file = File(p.join(dir.path, '$key.json'));
    if (!fresh && file.existsSync()) {
      try {
        final data = jsonDecode(file.readAsStringSync());
        final payload = data['result'];
        if (data['check'] == _digest(key + jsonEncode(payload))) {
          return (Inspection.fromJson(payload), true);
        }
      } catch (_) {
        // An unreadable checkpoint is a cache miss, never a successful audit.
      }
    }
    final result = inspect(bytes, verses: verses);
    // Only immutable, path-independent evidence belongs in the checkpoint.
    final payload = result.toJson();
    _atomic(
      file,
      jsonEncode({
        'check': _digest(key + jsonEncode(payload)),
        'result': payload,
      }),
    );
    return (result, false);
  }
}

Entry _read(String path, File? file, Track? track, _Cache cache) {
  Entry failed(String code, String message) =>
      Entry(path, track, Inspection()..add(Level.block, code, message));
  if (file == null) return failed('missing-file', '清单列出的文件未找到或不是可扫描的普通文件');
  final List<int> bytes;
  try {
    if (file.lengthSync() > 32 * 1024 * 1024) {
      return failed('too-large', '输入文件超过本工具的 32 MiB 限制');
    }
    bytes = file.readAsBytesSync();
  } on FileSystemException catch (e) {
    return failed('read-error', e.message);
  }
  final sha = sha256.convert(bytes).toString();
  final (r, hit) = cache.inspectFile(bytes, sha, track?.verses ?? const []);
  if (path.toLowerCase().endsWith('.mxl') &&
      (bytes.length < 2 || bytes[0] != 0x50 || bytes[1] != 0x4b)) {
    r.add(Level.block, 'not-mxl', '扩展名为 MXL，但没有 ZIP 容器');
  }
  track?.compare(r, sha, bytes.length);
  return Entry(path, track, r, sha: sha, cached: hit);
}

void _duplicates(List<Entry> rows) {
  void group(
    String code,
    String Function(Entry) key, {
    Level level = Level.review,
  }) {
    final groups = <String, List<Entry>>{};
    for (final row in rows) {
      final k = key(row);
      if (k.isNotEmpty) (groups[k] ??= []).add(row);
    }
    for (final matches in groups.values) {
      if (matches.length < 2) continue;
      if (code == 'same-pattern' &&
          matches.every((e) => e.sha == matches.first.sha)) {
        continue;
      }
      for (final row in matches) {
        final other = matches.first == row ? matches[1] : matches.first;
        row.result.add(level, code, '同组 ${matches.length} 份，参照 ${other.path}');
      }
    }
  }

  group('same-id', (e) => e.track?.id ?? '', level: Level.block);
  group('same-bytes', (e) => e.sha);
  group('same-source', (e) => e.track?.source ?? '');
  group('same-pattern', (e) => e.result.facts['pattern'] ?? '');
}

String _cell(Object? value) {
  var s = value is List ? jsonEncode(value) : value?.toString() ?? '';
  // Keep filenames, lyrics and error strings as data in spreadsheets.
  if (RegExp(r'^[\s\u0000-\u001f\uFEFF]*[=+@\-]').hasMatch(s) ||
      s.startsWith('\t') ||
      s.startsWith('\r') ||
      s.startsWith('\n')) {
    s = "'$s";
  }
  return '"${s.replaceAll('"', '""')}"';
}

void _csv(Directory out, String name, Iterable<List<Object?>> rows) {
  final buffer = StringBuffer('\uFEFF');
  for (final row in rows) {
    buffer.write(row.map(_cell).join(','));
    buffer.write('\r\n');
  }
  _atomic(File(p.join(out.path, name)), buffer.toString());
}

Iterable<List<Object?>> _barRows(List<Entry> entries) sync* {
  yield [
    'id',
    'file',
    'bar',
    'ppq',
    'ticks',
    'lead',
    'lineOrder',
    'lyrics',
    'harmonies',
  ];
  for (final e in entries) {
    final f = e.result.facts;
    if (f['lengths'] == null) continue;
    for (var i = 0; i < f['measures']; i++) {
      yield [
        e.track?.id,
        e.path,
        i + 1,
        f['ppq'],
        f['lengths'][i],
        f['lead'],
        f['lineOrder'],
        f['words'][i],
        f['chords'][i],
      ];
    }
  }
}

void _reports(Directory out, String batch, String engine, List<Entry> entries) {
  const facts = [
    'title',
    'measures',
    'voices',
    'ppq',
    'pickupTicks',
    'notes',
    'harmonies',
    'midBarHarmonies',
    'lines',
    'verses',
    'lyricEvents',
    'diagnostics',
    'events',
    'attacks',
    'durationUs',
    'beats',
    'firstBeatUs',
    'route',
    'pattern',
  ];
  _csv(out, 'bars.csv', _barRows(entries));
  _csv(out, 'scores.csv', [
    [
      'batch',
      'id',
      'file',
      'status',
      'issues',
      'sha256',
      'sourceSha256',
      ...facts,
      'engineKey',
    ],
    for (final e in entries)
      [
        batch,
        e.track?.id,
        e.path,
        e.result.status,
        e.result.issues.map((i) => i.code).toSet().join('|'),
        e.sha,
        e.track?.source,
        for (final k in facts) e.result.facts[k],
        engine,
      ],
  ]);
  _csv(out, 'issues.csv', [
    ['batch', 'id', 'file', 'level', 'code', 'part', 'bar', 'detail'],
    for (final e in entries)
      for (final i in e.result.issues)
        [
          batch,
          e.track?.id,
          e.path,
          i.level.name.toUpperCase(),
          i.code,
          i.part,
          i.bar,
          i.detail,
        ],
  ]);
}

List<Entry> scan(
  Directory input,
  Directory out, {
  Manifest? manifest,
  bool fresh = false,
  bool preflight = false,
}) {
  if (preflight && (manifest == null || manifest.batch.trim().isEmpty)) {
    throw const FormatException('--preflight 需要包含 batch 的批次清单');
  }
  if (!input.existsSync()) throw const FormatException('输入目录不存在');
  final files = <String, File>{};
  for (final f
      in input
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()) {
    if (![
      '.mxl',
      '.xml',
      '.musicxml',
    ].contains(p.extension(f.path).toLowerCase())) {
      continue;
    }
    final rel = p.split(p.relative(f.path, from: input.path)).join('/');
    files[rel] = f;
  }
  final paths = {...files.keys, ...?manifest?.tracks.keys}.toList()..sort();
  if (paths.isEmpty) throw const FormatException('未找到乐谱文件');
  final engine = engineKey();
  final dir = Directory(p.join(out.path, 'cache'))..createSync(recursive: true);
  final lock = File(
    p.join(out.path, '.audit.lock'),
  ).openSync(mode: FileMode.append);
  try {
    lock.lockSync(FileLock.exclusive);
    // Old CSVs can survive an interrupted run. Only publish the marker last.
    final marker = File(p.join(out.path, 'complete.json'));
    if (marker.existsSync()) marker.deleteSync();
    final cache = _Cache(dir, engine, fresh);
    final rows = <Entry>[];
    for (final path in paths) {
      final track = manifest?.tracks[path];
      final row = _read(path, files[path], track, cache);
      if (preflight &&
          (track == null ||
              track.data['id'] is! int ||
              p.posix.basename(path) != '${track.id}.mxl')) {
        row.result.add(
          Level.block,
          'candidate-id',
          '待上传文件必须列入清单，且文件名与整数 ID 一致',
        );
      } else if (manifest != null && track == null) {
        row.result.add(Level.review, 'unlisted', '文件不在批次清单中');
      }
      rows.add(row);
    }
    _duplicates(rows);
    _reports(out, manifest?.batch ?? '', engine, rows);
    _atomic(
      marker,
      const JsonEncoder.withIndent('  ').convert({
        'batch': manifest?.batch,
        if (preflight)
          'candidates': [
            for (final e in rows)
              {
                'id': e.track?.data['id'],
                'file': e.path,
                'sha256': e.sha,
                'status': e.result.status,
                'issues': e.result.issues.map((i) => i.code).toSet().toList(),
              },
          ],
        'engineKey': engine,
        'files': rows.length,
        'cached': rows.where((e) => e.cached).length,
        for (final status in ['BLOCK', 'REVIEW', 'CHECKED'])
          status: rows.where((e) => e.result.status == status).length,
        'sha256': {
          for (final name in ['scores.csv', 'issues.csv', 'bars.csv'])
            name: sha256
                .convert(File(p.join(out.path, name)).readAsBytesSync())
                .toString(),
        },
      }),
    );
    return rows;
  } finally {
    lock.closeSync();
  }
}
