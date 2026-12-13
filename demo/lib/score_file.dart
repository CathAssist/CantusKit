import 'dart:convert';

typedef OpenScore = void Function(String name, Future<String> Function() read);

const maxScoreBytes = 10 * 1024 * 1024;

void checkScoreFile(String name, int count) {
  if (count != 1) throw const FormatException('每次请拖入一份乐谱。');
  if (!RegExp(r'\.(musicxml|xml)$', caseSensitive: false).hasMatch(name)) {
    throw const FormatException('请选择未压缩的 .musicxml 或 .xml 文件，不支持 .mxl。');
  }
}

Future<String> readScoreBytes(
  int length,
  Stream<List<int>> Function() read,
) async {
  const tooLarge = FormatException('演示版支持 10 MiB 以内的乐谱。');
  if (length > maxScoreBytes) throw tooLarge;
  // A desktop file can change between the size check and the last read.
  var remaining = maxScoreBytes;
  final chunks = read().map((chunk) {
    remaining -= chunk.length;
    if (remaining < 0) throw tooLarge;
    return chunk;
  });
  return utf8.decoder.bind(chunks).join();
}
