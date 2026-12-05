/// 发音评测服务（统一接口，方便切换服务商）。
///
/// | 实现                              | 说明                                             |
/// |-----------------------------------|--------------------------------------------------|
/// | [LocalSpeechEvaluationService]    | 默认。识别文本 + 本地对齐评分，在线 / 离线通用     |
/// | （预留）讯飞 ISE / 腾讯 SOE / 阿里 | 上传录音返回音素级评分；实现本接口并在 provider 切换 |
///
/// 云端评测引擎需要原始音频，接入时在 [SpeechEvaluationRequest] 中补充 `audioBytes`
/// （用 record 插件录制 16k PCM），并在无网络 / 请求失败时回退到本地实现。
library;

import '../domain/speech_evaluation_models.dart';
import '../domain/text_scorer.dart';

class SpeechEvaluationRequest {
  const SpeechEvaluationRequest({
    required this.reference,
    required this.recognized,
    required this.duration,
    required this.mode,
  });

  final String reference;
  final String recognized;
  final Duration duration;
  final EvaluationMode mode;
}

abstract class SpeechEvaluationService {
  /// 引擎名称（写入评测记录）。
  String get name;

  Future<SpeechEvaluationResult> evaluate(SpeechEvaluationRequest request);
}

class LocalSpeechEvaluationService implements SpeechEvaluationService {
  const LocalSpeechEvaluationService({this.scorer = const TextScorer()});

  final TextScorer scorer;

  @override
  String get name => 'local-text';

  @override
  Future<SpeechEvaluationResult> evaluate(SpeechEvaluationRequest r) async => scorer.score(
        reference: r.reference,
        recognized: r.recognized,
        duration: r.duration,
        mode: r.mode,
        engine: name,
      );
}
