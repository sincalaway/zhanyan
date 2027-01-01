/// 拍照识别用到的本地能力：ML Kit 文字识别与离线翻译（仅 Android / iOS）。
///
/// - 文字识别用中文识别器（同时认中文和英文），模型打包在 APK 里，离线可用，
///   不依赖谷歌服务（华为手机也能用）。iOS 目前只认英文。
/// - 翻译用 ML Kit 离线翻译，首次需下载英文/中文模型（各约 30 MB）；
///   下载失败或不可用时，页面会改用已配置的 AI 助手翻译。
library;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import 'photo_text.dart';

bool get photoReadSupported =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class PhotoOcr {
  TextRecognizer? _recognizer;

  Future<List<PhotoBlock>> recognize(String path) async {
    final r = _recognizer ??= TextRecognizer(script: TextRecognitionScript.chinese);
    final result = await r.processImage(InputImage.fromFilePath(path));
    return buildBlocks([
      for (final b in result.blocks) [for (final l in b.lines) l.text],
    ]);
  }

  Future<void> close() async {
    await _recognizer?.close();
    _recognizer = null;
  }
}

class PhotoTranslator {
  final _models = OnDeviceTranslatorModelManager();
  OnDeviceTranslator? _en2zh, _zh2en;

  static final _en = TranslateLanguage.english.bcpCode;
  static final _zh = TranslateLanguage.chinese.bcpCode;

  /// 两个模型是否都已下载。
  Future<bool> ready() async {
    try {
      return await _models.isModelDownloaded(_en) && await _models.isModelDownloaded(_zh);
    } catch (_) {
      return false;
    }
  }

  /// 下载模型（不限 Wi-Fi）。
  Future<void> download() async {
    for (final m in [_en, _zh]) {
      if (!await _models.isModelDownloaded(m)) {
        final ok = await _models.downloadModel(m, isWifiRequired: false);
        if (!ok) throw Exception('翻译模型下载失败');
      }
    }
  }

  Future<String> translate(String text, {required bool fromChinese}) {
    final t = fromChinese
        ? (_zh2en ??= OnDeviceTranslator(
            sourceLanguage: TranslateLanguage.chinese, targetLanguage: TranslateLanguage.english))
        : (_en2zh ??= OnDeviceTranslator(
            sourceLanguage: TranslateLanguage.english, targetLanguage: TranslateLanguage.chinese));
    return t.translateText(text);
  }

  Future<void> close() async {
    await _en2zh?.close();
    await _zh2en?.close();
    _en2zh = _zh2en = null;
  }
}
