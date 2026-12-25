/// 单词发音离线包（CozyLingo Open v0.2.0 Release 附件，Edge TTS 预生成，CC BY 4.0）。
///
/// - 美音 audio-us.zip / 英音 audio-uk.zip 各约 130 MB、12,594 段，按需下载；支持断点续传；
/// - 下载后**不解压**：读 zip 中央目录建立「单词 → 偏移」索引，播放时只解出一段 mp3 到缓存，
///   省一倍空间；
/// - 在线真人发音不可用（断网 / 超时）时，单词发音先用离线包，再回退系统 TTS。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/accent.dart';

const kWordAudioRelease = 'https://github.com/litchixx-ob/cozylingo-open/releases/download/v0.2.0';

class WordAudioPackSpec {
  const WordAudioPackSpec(this.accent, this.file, this.bytes, this.voice);
  final Accent accent;
  final String file;
  final int bytes;
  final String voice;
  String get url => '$kWordAudioRelease/$file';
}

const kWordAudioPacks = {
  Accent.us: WordAudioPackSpec(Accent.us, 'audio-us.zip', 136770743, 'en-US-AriaNeural'),
  Accent.uk: WordAudioPackSpec(Accent.uk, 'audio-uk.zip', 135893868, 'en-GB-SoniaNeural'),
};

enum PackStatus { notInstalled, downloading, installed, failed }

@immutable
class PackState {
  const PackState(this.status, {this.received = 0, this.total = 0, this.error});
  final PackStatus status;
  final int received, total;
  final String? error;
  double get progress => total == 0 ? 0 : (received / total).clamp(0.0, 1.0);
}

/// zip 中一段音频的位置。
@immutable
class ZipEntry {
  const ZipEntry(this.offset, this.compressedSize, this.size, this.method);
  final int offset, compressedSize, size, method;
}

/// 解析 zip 中央目录（不支持 zip64，附件远小于 4 GB）。返回 `文件名 → 位置`。
@visibleForTesting
Map<String, ZipEntry> parseCentralDirectory(Uint8List tail, int tailStart) {
  final bd = ByteData.sublistView(tail);
  var eocd = -1;
  for (var i = tail.length - 22; i >= 0 && i >= tail.length - 22 - 65535; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('不是有效的 zip 文件');
  final count = bd.getUint16(eocd + 10, Endian.little);
  final cdOffset = bd.getUint32(eocd + 16, Endian.little);
  var p = cdOffset - tailStart;
  if (p < 0) throw const FormatException('zip 目录超出读取范围');
  final out = <String, ZipEntry>{};
  for (var k = 0; k < count; k++) {
    if (bd.getUint32(p, Endian.little) != 0x02014b50) throw const FormatException('zip 目录损坏');
    final method = bd.getUint16(p + 10, Endian.little);
    final csize = bd.getUint32(p + 20, Endian.little);
    final size = bd.getUint32(p + 24, Endian.little);
    final nameLen = bd.getUint16(p + 28, Endian.little);
    final extraLen = bd.getUint16(p + 30, Endian.little);
    final commentLen = bd.getUint16(p + 32, Endian.little);
    final local = bd.getUint32(p + 42, Endian.little);
    final name = utf8.decode(tail.sublist(p + 46, p + 46 + nameLen), allowMalformed: true);
    if (!name.endsWith('/')) out[name] = ZipEntry(local, csize, size, method);
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

/// 包内文件名 → 查词用的键（`us/ice cream.mp3` → `ice cream`）。
@visibleForTesting
String? keyOfEntry(String name) {
  final slash = name.lastIndexOf('/');
  if (!name.endsWith('.mp3')) return null;
  return name.substring(slash + 1, name.length - 4).toLowerCase();
}

class WordAudioPack {
  WordAudioPack(this.spec, {required Future<Directory> Function() baseDir, http.Client Function()? clientFactory})
      : _baseDir = baseDir,
        _clientFactory = clientFactory ?? http.Client.new;

  final WordAudioPackSpec spec;
  final Future<Directory> Function() _baseDir;
  final http.Client Function() _clientFactory;
  final state = ValueNotifier(const PackState(PackStatus.notInstalled));
  Map<String, ZipEntry>? _index;
  Future<Map<String, ZipEntry>?>? _loading;
  bool _cancelled = false;

  Future<File> _zip() async => File('${(await _baseDir()).path}/word_audio/${spec.file}');

  bool get installed => state.value.status == PackStatus.installed;

  Future<bool> checkInstalled() async {
    if (state.value.status == PackStatus.downloading) return false;
    final f = await _zip();
    if (await f.exists() && await f.length() == spec.bytes) {
      state.value = PackState(PackStatus.installed, received: spec.bytes, total: spec.bytes);
      return true;
    }
    final part = File('${f.path}.part');
    final got = await part.exists() ? await part.length() : 0;
    if (state.value.status != PackStatus.failed) {
      state.value = PackState(PackStatus.notInstalled, received: got, total: spec.bytes);
    }
    return false;
  }

  /// 下载（断点续传：已下载的 .part 用 Range 接着下）。
  Future<bool> download() async {
    if (state.value.status == PackStatus.downloading) return false;
    if (await checkInstalled()) return true;
    _cancelled = false;
    final f = await _zip();
    await f.parent.create(recursive: true);
    final part = File('${f.path}.part');
    var have = await part.exists() ? await part.length() : 0;
    if (have > spec.bytes) {
      await part.delete();
      have = 0;
    }
    state.value = PackState(PackStatus.downloading, received: have, total: spec.bytes);
    final client = _clientFactory();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(spec.url));
      if (have > 0) req.headers['Range'] = 'bytes=$have-';
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && have > 0) {
        have = 0; // 服务器不支持续传：从头下
      } else if (res.statusCode != 200 && res.statusCode != 206) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var n = have;
      var lastTick = 0;
      await for (final chunk in res.stream.timeout(const Duration(seconds: 40))) {
        if (_cancelled) throw const _Cancelled();
        sink.add(chunk);
        n += chunk.length;
        if (n - lastTick > 256 * 1024) {
          lastTick = n;
          state.value = PackState(PackStatus.downloading, received: n, total: spec.bytes);
        }
      }
      await sink.close();
      sink = null;
      if (n != spec.bytes) throw Exception('文件不完整（$n / ${spec.bytes} 字节），可再点下载继续');
      await part.rename(f.path);
      _index = null;
      _loading = null;
      if (await _loadIndex() == null) {
        await f.delete();
        throw const FormatException('离线包损坏，请重新下载');
      }
      state.value = PackState(PackStatus.installed, received: spec.bytes, total: spec.bytes);
      return true;
    } catch (e) {
      await sink?.close();
      final got = await part.exists() ? await part.length() : 0;
      state.value = PackState(PackStatus.failed, received: got, total: spec.bytes, error: describeError(e));
      return false;
    } finally {
      client.close();
    }
  }

  void cancel() => _cancelled = true;

  Future<void> delete() async {
    final f = await _zip();
    for (final x in [f, File('${f.path}.part')]) {
      if (await x.exists()) await x.delete();
    }
    final cache = await _cacheDir();
    if (await cache.exists()) await cache.delete(recursive: true);
    _index = null;
    _loading = null;
    state.value = const PackState(PackStatus.notInstalled);
  }

  Future<Directory> _cacheDir() async => Directory('${(await _baseDir()).path}/word_audio/cache_${spec.accent.name}');

  Future<Map<String, ZipEntry>?> _loadIndex() {
    if (_index != null) return Future.value(_index);
    return _loading ??= () async {
      try {
        final f = await _zip();
        final raf = await f.open();
        try {
          final len = await raf.length();
          final start = len > 4 * 1024 * 1024 ? len - 4 * 1024 * 1024 : 0;
          await raf.setPosition(start);
          final tail = await raf.read(len - start);
          final raw = parseCentralDirectory(tail, start);
          final idx = <String, ZipEntry>{};
          raw.forEach((name, e) {
            final k = keyOfEntry(name);
            if (k != null) idx[k] = e;
          });
          return _index = idx;
        } finally {
          await raf.close();
        }
      } catch (e) {
        debugPrint('word audio index failed: $e');
        _loading = null;
        return null;
      }
    }();
  }

  /// 离线包里有这个词时，解出 mp3 并返回文件路径；没有或未安装返回 null。
  Future<String?> fileFor(String word) async {
    if (!installed) return null;
    var key = word.trim().toLowerCase();
    if (key.isEmpty || key.contains('/') || key.contains('..')) return null;
    final idx = await _loadIndex();
    // 包里的词组用连字符（used-to / account-for）
    final hit = [key, key.replaceAll(RegExp(r'\s+'), '-')].firstWhere((k) => idx?[k] != null, orElse: () => '');
    if (hit.isEmpty) return null;
    final e = idx![hit]!;
    key = hit;
    final dir = await _cacheDir();
    final out = File('${dir.path}/$key.mp3');
    if (await out.exists() && await out.length() == e.size) return out.path;
    final raf = await (await _zip()).open();
    try {
      await raf.setPosition(e.offset);
      final h = ByteData.sublistView(await raf.read(30));
      if (h.getUint32(0, Endian.little) != 0x04034b50) return null;
      final dataStart = e.offset + 30 + h.getUint16(26, Endian.little) + h.getUint16(28, Endian.little);
      await raf.setPosition(dataStart);
      final data = await raf.read(e.compressedSize);
      final bytes = switch (e.method) {
        0 => data,
        8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(data)),
        _ => null,
      };
      if (bytes == null || bytes.length != e.size) return null;
      await dir.create(recursive: true);
      await out.writeAsBytes(bytes, flush: true);
      return out.path;
    } catch (err) {
      debugPrint('word audio extract failed: $err');
      return null;
    } finally {
      await raf.close();
    }
  }

  @visibleForTesting
  static String describeError(Object e) {
    if (e is _Cancelled) return '已暂停，再点下载可继续';
    if (e is SocketException || e is TimeoutException || e is http.ClientException) {
      return '网络连接失败，再点下载可从断点继续';
    }
    if (e is HttpException) return '下载服务器返回错误（${e.message}）';
    if (e is FileSystemException) return '存储空间不足或无法写入文件';
    if (e is FormatException) return e.message;
    return '$e';
  }

  void dispose() => state.dispose();
}

class _Cancelled implements Exception {
  const _Cancelled();
}
