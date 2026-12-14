import 'dart:typed_data';

typedef OpenScore = void Function(
  String name,
  Future<Uint8List> Function() read,
);

const maxScoreBytes = 10 * 1024 * 1024;

void checkScoreFile(String name, int count) {
  if (count != 1) throw const FormatException('每次请拖入一份乐谱。');
  if (!RegExp(r'\.(musicxml|xml|mxl)$', caseSensitive: false).hasMatch(name)) {
    throw const FormatException('请选择 .musicxml、.xml 或 .mxl 文件。');
  }
}

Future<Uint8List> readScoreBytes(
  int? length,
  Stream<List<int>> Function() read,
) async {
  const tooLarge = FormatException('演示版支持 10 MiB 以内的乐谱。');
  if (length != null && length > maxScoreBytes) throw tooLarge;
  // Files can change and HTTP responses can omit or understate their length.
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in read()) {
    if (bytes.length + chunk.length > maxScoreBytes) throw tooLarge;
    bytes.add(chunk);
  }
  if (bytes.isEmpty) throw const FormatException('乐谱内容为空。');
  return bytes.takeBytes();
}
