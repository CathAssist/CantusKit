import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.macOS || os == OS.iOS;
    if (!apple && os != OS.android) return;
    await CBuilder.library(
      name: input.packageName,
      assetName: 'src/device.dart',
      sources: ['src/device.c'],
      frameworks: [if (apple) 'AudioToolbox'],
      libraries: [if (os == OS.android) 'dl'],
      std: 'c11',
    ).run(input: input, output: output);
  });
}
