/// Web 端没有 dart:ffi：TinyASR 不可用，只提供同名占位，供条件导入使用。
library;

import 'asr_model_manager.dart';
import 'speech_recognizer.dart';

bool get tinyAsrAvailable => false;

class TinyAsrSpeechRecognizer implements SpeechRecognizer {
  TinyAsrSpeechRecognizer(this.models);
  final AsrModelManager models;

  @override
  String get name => '离线识别（TinyASR）';

  @override
  Future<void> ensureReady() async => throw const RecognitionException(RecognitionErrorType.notAvailable);

  @override
  Future<String> recognize({
    required String localeId,
    required bool onDevice,
    List<String> hints = const [],
    Duration listenFor = const Duration(seconds: 30),
    void Function(double level)? onLevel,
    void Function(String partial)? onPartial,
  }) async =>
      throw const RecognitionException(RecognitionErrorType.notAvailable);

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}
