// 插画下载：镜像回退、本机缓存。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/core/services/illustration_service.dart';

void main() {
  test('插画：镜像回退并缓存到本机，第二次不再联网', () async {
    final dir = Directory.systemTemp.createTempSync('illu');
    var calls = 0;
    final svc = IllustrationService(
      disableNetwork: false,
      cacheDir: () async => dir,
      client: MockClient((req) async {
        calls++;
        if (req.url.host == 'cdn.jsdelivr.net') return http.Response('', 503);
        return http.Response.bytes(List.filled(500, 7), 200);
      }),
    );
    final a = await svc.load('howl', IllustrationSize.thumb);
    expect(a!.length, 500);
    expect(calls, 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final b = await svc.load('howl', IllustrationSize.thumb);
    expect(b!.length, 500);
    expect(calls, 2);
    dir.deleteSync(recursive: true);
  });

  test('全部镜像失败返回 null（界面回退 emoji）', () async {
    final svc = IllustrationService(
      disableNetwork: false,
      cacheDir: () async => Directory.systemTemp.createTempSync('illu2'),
      client: MockClient((req) async => http.Response('', 404)),
    );
    expect(await svc.load('nope', IllustrationSize.full), isNull);
  });

}
