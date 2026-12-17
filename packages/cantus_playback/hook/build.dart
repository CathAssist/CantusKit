import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    final apple = os == OS.macOS || os == OS.iOS;
    final desktop = os == OS.windows || os == OS.linux;
    if (!apple && !desktop && os != OS.android) return;
    await CBuilder.library(
      name: input.packageName,
      assetName: 'src/device.dart',
      sources: [desktop ? 'src/desktop.cpp' : 'src/device.c'],
      includes: [if (desktop) 'src/third_party'],
      language: desktop ? Language.cpp : Language.c,
      // Keep miniaudio private if a host loads another version.
      flags: [if (os == OS.linux) '-fvisibility=hidden'],
      frameworks: [if (apple) 'AudioToolbox'],
      libraries: [
        if (os == OS.android || os == OS.linux) 'dl',
        // CBuilder's implicit -lstdc++ precedes the object files. Link it
        // after them too so --as-needed keeps the C++ runtime dependency.
        if (os == OS.linux) ...['pthread', 'm', 'stdc++'],
      ],
      std: desktop ? 'c++14' : 'c11',
    ).run(input: input, output: output);
  });
}
