import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'model.dart';
import 'musicxml.dart';

/// Read UTF-8 MusicXML or an MXL container without a filename or any file IO.
/// MXL is limited to 256 entries and 32 MiB total uncompressed size.
Score readMusicXmlBytes(List<int> bytes, {double defaultTempo = 120}) =>
    readMusicXml(_decode(bytes), defaultTempo: defaultTempo);

/// Like [readMusicXmlBytes], also returning the normalized, uncompressed XML.
({Score score, String xml}) readMusicXmlDocumentBytes(
  List<int> bytes, {
  double defaultTempo = 120,
}) => readMusicXmlDocument(_decode(bytes), defaultTempo: defaultTempo);

String _decode(List<int> bytes) {
  if (bytes.length < 2 || bytes[0] != 0x50 || bytes[1] != 0x4b) {
    return utf8.decode(bytes);
  }

  // Iterate the central directory lazily. Never inflate unrelated attachments.
  final entries = <String, ZipFileHeader>{};
  var remaining = 32 * 1024 * 1024;
  final input = InputMemoryStream(bytes);
  for (final header in ZipDirectory().headers(input, verify: true)) {
    if (entries.length >= 256) {
      throw const FormatException('MXL exceeds 256 entries');
    }
    if (header.uncompressedSize < 0 || header.uncompressedSize > remaining) {
      throw const FormatException('MXL exceeds 32 MiB uncompressed');
    }
    remaining -= header.uncompressedSize;
    if (entries.containsKey(header.filename)) {
      throw const FormatException('Duplicate MXL entry');
    }
    entries[header.filename] = header;
  }

  String read(String path) {
    final header = entries[path];
    if (header == null) throw FormatException('Missing MXL entry: $path');
    final file = header.file!
      ..verify = true
      ..throwOnError = true;
    // archive bounds inflation by the entry size and checks its CRC. Ensure
    // the local header/data descriptor hasn't changed the budgeted size.
    if (file.uncompressedSize != header.uncompressedSize ||
        file.flags & 1 != 0 ||
        file.unsupportedMethod != null ||
        (file.compressionMethod != CompressionType.none &&
            file.compressionMethod != CompressionType.deflate)) {
      throw const FormatException('Invalid or unsupported MXL entry');
    }
    return utf8.decode(file.readBytes());
  }

  const manifest = 'META-INF/container.xml';
  if ((entries[manifest]?.uncompressedSize ?? 0) > 256 * 1024) {
    throw const FormatException('MXL container.xml exceeds 256 KiB');
  }
  final container = XmlDocument.parse(read(manifest)).rootElement;
  // Only the first rootfile describes the score. Later ones may be PDFs.
  final path = container
      .getElement('rootfiles')
      ?.getElement('rootfile')
      ?.getAttribute('full-path');
  if (container.name.local != 'container' ||
      path == null ||
      path.contains(RegExp(r'[:\\\x00]')) ||
      path.split('/').any((s) => s.isEmpty || s == '.' || s == '..')) {
    throw const FormatException('Invalid MXL rootfile path');
  }
  return read(path);
}
