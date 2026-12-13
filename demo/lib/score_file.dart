import 'dart:convert';
import 'dart:typed_data';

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
  Future<Uint8List> Function() read,
) async {
  if (length > maxScoreBytes) {
    throw const FormatException('演示版支持 10 MiB 以内的乐谱。');
  }
  return utf8.decode(await read());
}
