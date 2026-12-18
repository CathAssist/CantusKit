import 'dart:io';

import 'package:args/args.dart';
import 'package:mxl_audit/batch.dart';
import 'package:mxl_audit/manifest.dart';

void main(List<String> arguments) {
  final parser = ArgParser()
    ..addOption('out', defaultsTo: 'build/audit', help: '报告与断点目录')
    ..addOption('manifest', help: '批次清单 JSON')
    ..addFlag(
      'preflight',
      negatable: false,
      help: '上传前检查，要求批次清单及按整数 ID 命名的 MXL',
    )
    ..addFlag('fresh', negatable: false, help: '忽略已有断点，全部重查')
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    final args = parser.parse(arguments);
    if (args.flag('help') || args.rest.length != 1) {
      stdout.writeln(
        '在 tool/mxl_audit 下执行 dart run bin/audit.dart [选项] 输入目录\n${parser.usage}',
      );
      if (!args.flag('help')) exitCode = 64;
      return;
    }
    final manifest = args.option('manifest');
    final out = Directory(args.option('out')!);
    final rows = scan(
      Directory(args.rest.single),
      out,
      manifest: manifest == null ? null : Manifest.read(File(manifest)),
      fresh: args.flag('fresh'),
      preflight: args.flag('preflight'),
    );
    int count(String status) =>
        rows.where((e) => e.result.status == status).length;
    stdout.writeln(
      '总计 ${rows.length}，复用 ${rows.where((e) => e.cached).length}，'
      'BLOCK ${count("BLOCK")}，REVIEW ${count("REVIEW")}，CHECKED ${count("CHECKED")}。报告目录 ${out.path}',
    );
    exitCode = count('BLOCK') > 0
        ? 2
        : count('REVIEW') > 0
        ? 1
        : 0;
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  } on FileSystemException catch (e) {
    stderr.writeln(e);
    exitCode = 74;
  }
}
