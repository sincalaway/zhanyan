/// 离线语音识别模型（sherpa-onnx）的下载与缓存。
///
/// 模型不打进安装包：首次使用时逐个文件下载到应用私有目录，优先国内可访问的
/// hf-mirror.com，失败再回退 huggingface.co。每个文件先写 `.part`，校验大小后再改名，
/// 中途失败不会留下半截模型。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 一个可下载的流式识别模型。
class AsrModelSpec {
  const AsrModelSpec({
    required this.id,
    required this.title,
    required this.repo,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
    required this.sizes,
    this.modelType = 'zipformer',
    this.folder = 'asr',
    this.fileList,
  });

  final String id;
  final String title;

  /// Hugging Face 仓库名（owner/name）。
  final String repo;
  final String encoder, decoder, joiner, tokens;
  final String modelType;

  /// 文件名 → 字节数（用于进度与完整性校验）。
  final Map<String, int> sizes;

  /// 存放目录（应用私有目录下的子目录名）。
  final String folder;

  /// 非识别模型（如离线朗读音色）直接给出文件清单。
  final List<String>? fileList;

  List<String> get files => fileList ?? [encoder, decoder, joiner, tokens];
  int get totalBytes => sizes.values.fold(0, (a, b) => a + b);
}

/// 默认模型：Kroko 流式英文 zipformer（2025-08-06，约 68 MB，社区版 CC BY-SA）。
///
/// v1.7.2 起替换原来的 streaming zipformer en 20M：实测（24 段含中国口音的英文朗读）
/// 20M 平均只认出 33% 的词、常丢掉整句开头；Kroko 为 99%，小声 / 有噪音时仍在 96% 以上，速度也更快。
const kDefaultAsrModel = AsrModelSpec(
  id: 'kroko-en-2025-08-06',
  title: '英文流式识别 Kroko',
  repo: 'csukuangfj/sherpa-onnx-streaming-zipformer-en-kroko-2025-08-06',
  encoder: 'encoder.onnx',
  decoder: 'decoder.onnx',
  joiner: 'joiner.onnx',
  tokens: 'tokens.txt',
  modelType: '', // 由模型元数据自动识别（zipformer2）
  sizes: {
    'encoder.onnx': 70092599,
    'decoder.onnx': 617488,
    'joiner.onnx': 336817,
    'tokens.txt': 6310,
  },
);

/// 旧版本用过、已被替换的识别模型目录（下载新模型后删除以释放空间）。
const kRetiredAsrModelIds = ['zipformer-en-20M-2023-02-17'];

/// 下载镜像（按顺序尝试）。
const kAsrModelMirrors = ['https://hf-mirror.com', 'https://huggingface.co'];

enum AsrModelStatus { notInstalled, downloading, installed, failed }

@immutable
class AsrModelState {
  const AsrModelState(this.status, {this.received = 0, this.total = 0, this.error});

  final AsrModelStatus status;
  final int received;
  final int total;
  final String? error;

  double get progress => total == 0 ? 0 : (received / total).clamp(0.0, 1.0);
}

class AsrModelManager {
  AsrModelManager({
    required Future<Directory> Function() baseDir,
    this.spec = kDefaultAsrModel,
    http.Client Function()? clientFactory,
    this.mirrors = kAsrModelMirrors,
  })  : _baseDir = baseDir,
        _clientFactory = clientFactory ?? http.Client.new;

  final Future<Directory> Function() _baseDir;
  final http.Client Function() _clientFactory;
  final AsrModelSpec spec;
  final List<String> mirrors;

  final state = ValueNotifier(const AsrModelState(AsrModelStatus.notInstalled));
  bool _cancelled = false;

  Future<Directory> modelDir() async => Directory('${(await _baseDir()).path}/${spec.folder}/${spec.id}');

  Future<String> pathOf(String file) async => '${(await modelDir()).path}/$file';

  /// 检查所有文件是否齐全且大小正确，并刷新 [state]。
  Future<bool> checkInstalled() async {
    if (state.value.status == AsrModelStatus.downloading) return false;
    final dir = await modelDir();
    for (final f in spec.files) {
      final file = File('${dir.path}/$f');
      if (!await file.exists() || await file.length() != spec.sizes[f]) {
        if (state.value.status != AsrModelStatus.failed) {
          state.value = const AsrModelState(AsrModelStatus.notInstalled);
        }
        return false;
      }
    }
    state.value = AsrModelState(AsrModelStatus.installed, received: spec.totalBytes, total: spec.totalBytes);
    return true;
  }

  Future<void> _removeRetired() async {
    if (spec.folder != 'asr') return;
    try {
      final base = await _baseDir();
      for (final id in kRetiredAsrModelIds) {
        final d = Directory('${base.path}/${spec.folder}/$id');
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('remove retired asr model failed: $e');
    }
  }

  /// 下载模型；成功返回 true，失败时 [state] 为 failed 并带错误说明。
  Future<bool> download() async {
    if (state.value.status == AsrModelStatus.downloading) return false;
    if (await checkInstalled()) return true;
    _cancelled = false;
    final dir = await modelDir();
    await dir.create(recursive: true);
    final total = spec.totalBytes;
    var done = 0;
    state.value = AsrModelState(AsrModelStatus.downloading, total: total);
    final client = _clientFactory();
    try {
      for (final f in spec.files) {
        final target = File('${dir.path}/$f');
        final expect = spec.sizes[f]!;
        if (await target.exists() && await target.length() == expect) {
          done += expect;
          continue;
        }
        Object? lastError;
        var ok = false;
        for (final mirror in mirrors) {
          try {
            await _fetch(client, '$mirror/${spec.repo}/resolve/main/$f', target, expect, (n) {
              state.value = AsrModelState(AsrModelStatus.downloading, received: done + n, total: total);
            });
            ok = true;
            break;
          } catch (e) {
            if (_cancelled) rethrow;
            lastError = e;
            debugPrint('asr model download failed ($mirror/$f): $e');
          }
        }
        if (!ok) throw lastError ?? Exception('下载失败');
        done += expect;
      }
      state.value = AsrModelState(AsrModelStatus.installed, received: total, total: total);
      unawaited(_removeRetired());
      return true;
    } catch (e) {
      state.value = AsrModelState(
        AsrModelStatus.failed,
        received: done,
        total: total,
        error: _cancelled ? '已取消下载' : describeError(e),
      );
      return false;
    } finally {
      client.close();
    }
  }

  Future<void> _fetch(http.Client client, String url, File target, int expect, void Function(int) onBytes) async {
    final part = File('${target.path}.part');
    final res = await client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    final sink = part.openWrite();
    var n = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        if (_cancelled) throw const _Cancelled();
        sink.add(chunk);
        n += chunk.length;
        onBytes(n);
      }
    } finally {
      await sink.close();
    }
    if (n != expect) {
      await part.delete();
      throw Exception('文件不完整（$n / $expect 字节）');
    }
    await part.rename(target.path);
  }

  void cancel() => _cancelled = true;

  Future<void> delete() async {
    final dir = await modelDir();
    if (await dir.exists()) await dir.delete(recursive: true);
    state.value = const AsrModelState(AsrModelStatus.notInstalled);
  }

  @visibleForTesting
  static String describeError(Object e) {
    if (e is _Cancelled) return '已取消下载';
    if (e is SocketException || e is TimeoutException || e is http.ClientException) {
      return '网络连接失败，请检查网络后重试';
    }
    if (e is HttpException) return '下载服务器返回错误（${e.message}），请稍后重试';
    if (e is FileSystemException) return '存储空间不足或无法写入文件';
    return '$e';
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
