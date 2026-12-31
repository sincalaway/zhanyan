import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/services/illustration_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('开源许可页包含 TinyASR（Apache-2.0）与 Silero VAD（MIT）', () async {
    registerContentLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    String textOf(String pkg) =>
        entries.firstWhere((e) => e.packages.contains(pkg)).paragraphs.map((p) => p.text).join('\n');
    final tiny = textOf('tinyasr');
    expect(tiny, contains('Apache License'));
    expect(tiny, contains('c2e03f26442ab2e4b9e14c3919a85eede2f86d84'));
    expect(tiny, contains('0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239'));
    expect(textOf('Silero VAD'), contains('MIT License'));
  });
}
