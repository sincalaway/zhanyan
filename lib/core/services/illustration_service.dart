/// 单词插画（CozyLingo Open，CC BY 4.0）：按需从 CDN 加载并缓存到本机。
///
/// 插画合计约 550 MB，不打进安装包。[Word.imageUrl] 形如 `cozylingo:<id>`，这里解析成
/// 固定提交的 CDN 地址（jsDelivr → fastly 镜像 → GitHub raw 依次尝试）。
/// - 移动端 / 桌面：下载后存入应用缓存目录，之后离线可看；
/// - Web：交给浏览器 HTTP 缓存。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 插画所在的 CozyLingo 仓库提交（与 tool/build_cozylingo.py 一致）。
const kCozyLingoCommit = 'cff1af9df57d15fb3f7382bdf50376af2216ed7f';
const kCozyLingoScheme = 'cozylingo:';

const kCozyLingoAttribution = '单词插画、记忆法与扩展词库来自 CozyLingo Open（CozyLingo Open contributors — CC BY 4.0，'
    'https://creativecommons.org/licenses/by/4.0/）；词头、音标、释义、例句源自 kylebing/english-vocabulary'
    '（BSD-3-Clause，Copyright (c) 2022-2026 KyleBing）。斩言重排了释义格式、替换了部分音标并重新分组词书；'
    '插画由 AI 生成，仅作词义示意。';

const kTinyAsrAttribution = 'tinyasr — Copyright tinyasr authors (Telegram Messenger / dkaraush). Licensed under the Apache License 2.0.\n'
    'Source: https://github.com/dkaraush/tinyasr (commit c2e03f26442ab2e4b9e14c3919a85eede2f86d84, built as libtinyasr.so; '
    'Zhanyan only adds a cdylib target to Cargo.toml).\n'
    'Model: https://huggingface.co/TelegramMessenger/TinyASR (revision 0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239, en-ru-uk v10), '
    'trained primarily on YODAS v3 (ESPnet, CC BY 3.0). Upstream ships no NOTICE file.';

/// 在 Flutter「开源许可」页登记第三方内容许可（BSD-3-Clause 要求随发行版附带许可全文）。
void registerContentLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['CozyLingo Open (dataset & illustrations)'], kCozyLingoAttribution);
    yield const LicenseEntryWithLineBreaks(['kylebing/english-vocabulary'], _kKylebingLicense);
    // 离线语音识别 TinyASR（Apache-2.0，原生库随 APK 分发）及其使用的 Silero VAD（MIT）
    yield LicenseEntryWithLineBreaks(['tinyasr'], '$kTinyAsrAttribution\n\n${await rootBundle.loadString('assets/licenses/tinyasr-LICENSE')}');
    yield LicenseEntryWithLineBreaks(['Silero VAD'], await rootBundle.loadString('assets/licenses/silero-vad-LICENSE'));
  });
}

const _kKylebingLicense = r'''BSD 3-Clause License

Copyright (c) 2022-2026, KyleBing

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

3. Neither the name of the copyright holder nor the names of its
   contributors may be used to endorse or promote products derived from
   this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''';

enum IllustrationSize {
  /// 512 px，单词卡大图（约 35 KB）。
  full('img'),

  /// 缩略图，列表 / 选项（约 10 KB）。
  thumb('thumb');

  const IllustrationSize(this.dir);
  final String dir;
}

class IllustrationService {
  IllustrationService({http.Client? client, Future<Directory> Function()? cacheDir, bool? disableNetwork})
      : _client = client ?? http.Client(),
        _cacheDir = cacheDir ?? getApplicationCacheDirectory,
        _disabled = disableNetwork ?? _inTest;

  final bool _disabled;

  final http.Client _client;
  final Future<Directory> Function() _cacheDir;
  final _inflight = <String, Future<Uint8List?>>{};

  /// 单元测试环境不发网络请求（直接回退为 emoji 图）。
  static final bool _inTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static bool isCozyLingo(String? url) => url != null && url.startsWith(kCozyLingoScheme);

  static String keyOf(String url) => url.substring(kCozyLingoScheme.length);

  /// 候选地址（按顺序尝试）。
  static List<String> urlsFor(String key, IllustrationSize size) {
    final path = 'public/${size.dir}/${Uri.encodeComponent(key)}.webp';
    return [
      'https://cdn.jsdelivr.net/gh/litchixx-ob/cozylingo-open@$kCozyLingoCommit/$path',
      'https://fastly.jsdelivr.net/gh/litchixx-ob/cozylingo-open@$kCozyLingoCommit/$path',
      'https://raw.githubusercontent.com/litchixx-ob/cozylingo-open/$kCozyLingoCommit/$path',
    ];
  }

  /// 取插画字节：先查本机缓存，再依次尝试镜像；都失败返回 null（界面回退为 emoji）。
  Future<Uint8List?> load(String key, IllustrationSize size) {
    if (_disabled) return Future.value(null);
    final id = '${size.dir}/$key';
    // 注意：whenComplete 的回调不能返回 Future（remove 会返回这个 Future 本身，导致自等待）
    return _inflight[id] ??= _load(key, size).whenComplete(() {
      _inflight.remove(id);
    });
  }

  Future<Uint8List?> _load(String key, IllustrationSize size) async {
    File? file;
    if (!kIsWeb) {
      try {
        final dir = Directory('${(await _cacheDir()).path}/illustrations/${size.dir}');
        file = File('${dir.path}/${key.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.webp');
        if (await file.exists()) return await file.readAsBytes();
        await dir.create(recursive: true);
      } catch (e) {
        debugPrint('illustration cache unavailable: $e');
        file = null;
      }
    }
    for (final url in urlsFor(key, size)) {
      try {
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
        if (res.statusCode == 200 && res.bodyBytes.length > 100) {
          if (file != null) unawaited(file.writeAsBytes(res.bodyBytes).catchError((_) => file!));
          return res.bodyBytes;
        }
      } catch (e) {
        debugPrint('illustration $url failed: $e');
      }
    }
    return null;
  }
}
