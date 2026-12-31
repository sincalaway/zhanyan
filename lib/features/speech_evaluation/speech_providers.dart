/// 口语评测相关 Provider（服务可在测试中 override 替换）。
library;

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/models/accent.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/providers.dart';
import '../auth/auth_providers.dart';
import 'data/offline_voice.dart';
import 'data/asr_model_manager.dart';
import 'data/auto_speech_recognizer.dart';
import 'data/sherpa_speech_recognizer.dart';
import 'data/tinyasr_speech_recognizer.dart' if (dart.library.js_interop) 'data/tinyasr_stub.dart';
import 'data/speech_evaluation_service.dart';
import 'data/speech_recognizer.dart';
import 'data/speech_record_repository.dart';
import 'domain/speech_evaluation_models.dart';
import 'presentation/evaluation_session.dart';

final connectivityProvider = Provider<ConnectivityService>((ref) => ConnectivityService());

/// 当前网络状态（用于界面上的「离线评测模式」提示）。
final onlineProvider = StreamProvider<bool>((ref) async* {
  final c = ref.watch(connectivityProvider);
  yield await c.isOnline();
  yield* c.onlineChanges;
});

/// 离线识别模型管理器：下载、校验、删除。
/// 有 TinyASR 原生库时用 TinyASR（约 34 MB），否则退回 sherpa-onnx + Kroko。
final asrModelManagerProvider = Provider<AsrModelManager>((ref) {
  final m = AsrModelManager(
    baseDir: getApplicationSupportDirectory,
    spec: tinyAsrAvailable ? kTinyAsrModel : kDefaultAsrModel,
  );
  ref.onDispose(m.state.dispose);
  return m;
});

/// 离线朗读音色（Android）：下载管理 + 合成；创建时挂到 AudioService 上。
final offlineVoiceProvider = Provider<OfflineVoice?>((ref) {
  if (!asrEngineSelectable) return null;
  final m = AsrModelManager(baseDir: getApplicationSupportDirectory, spec: kOfflineVoiceModel);
  final v = OfflineVoice(m, ref.watch(localStoreProvider).meta, cacheDir: getTemporaryDirectory);
  ref.read(audioServiceProvider).offlineVoice = v;
  ref.onDispose(() {
    v.dispose();
    m.state.dispose();
  });
  return v;
});

/// 识别引擎选择（本机设置，存在 meta 盒子，不参与同步）。
class AsrEngineNotifier extends Notifier<AsrEngine> {
  static const key = 'asr_engine';

  @override
  AsrEngine build() => AsrEngine.parse(ref.read(localStoreProvider).meta.get(key));

  Future<void> set(AsrEngine e) async {
    await ref.read(localStoreProvider).meta.put(key, e.name);
    state = e;
  }
}

final asrEngineProvider = NotifierProvider<AsrEngineNotifier, AsrEngine>(AsrEngineNotifier.new);

/// 自动检测结果：true = 系统（谷歌）识别可用，false = 不可用，null = 尚未检测。
/// 持久保存，避免每次启动都重新在不支持英语的系统识别上浪费两次。
class SystemAsrAvailable extends Notifier<bool?> {
  static const key = 'asr_system_available';

  @override
  bool? build() => ref.read(localStoreProvider).meta.get(key) as bool?;

  void report(bool v) {
    if (state == v) return;
    state = v;
    ref.read(localStoreProvider).meta.put(key, v);
  }

  /// 重新检测（设置页「重新检测」或改选引擎时）。
  void reset() {
    state = null;
    ref.read(localStoreProvider).meta.delete(key);
  }
}

final systemAsrAvailableProvider = NotifierProvider<SystemAsrAvailable, bool?>(SystemAsrAvailable.new);

/// 只有 Android 提供引擎选择；iOS / Web 始终使用系统识别。
bool get asrEngineSelectable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

final speechRecognizerProvider = Provider<SpeechRecognizer>((ref) {
  final system = SttSpeechRecognizer();
  if (!asrEngineSelectable) return system;
  final models = ref.watch(asrModelManagerProvider);
  final SpeechRecognizer offline =
      models.spec.id == kTinyAsrModel.id ? TinyAsrSpeechRecognizer(models) : SherpaSpeechRecognizer(models);
  return switch (ref.watch(asrEngineProvider)) {
    AsrEngine.google => system,
    AsrEngine.offline => offline,
    AsrEngine.auto => AutoSpeechRecognizer(
        system: system,
        offline: offline,
        offlineInstalled: models.checkInstalled,
        systemAvailable: ref.read(systemAsrAvailableProvider),
        onDetected: (v) => Future.microtask(() => ref.read(systemAsrAvailableProvider.notifier).report(v)),
      ),
  };
});

/// 切换评测服务商（讯飞 / 腾讯 / 阿里）时替换这里。
final speechEvaluationServiceProvider =
    Provider<SpeechEvaluationService>((ref) => const LocalSpeechEvaluationService());

final speechRecordRepositoryProvider =
    Provider<SpeechRecordRepository>((ref) => SpeechRecordRepository(ref.watch(localStoreProvider).speechRecords));

class SpeechRecordsNotifier extends Notifier<List<SpeechEvaluationRecord>> {
  final _rand = Random();

  SpeechRecordRepository get _repo => ref.read(speechRecordRepositoryProvider);

  @override
  List<SpeechEvaluationRecord> build() {
    // 登录后把本机未归属的记录挂到该账号下，便于之后同步
    ref.listen(currentUserProvider, (prev, next) {
      if (next != null && prev?.id != next.id) {
        _repo.claimForUser(next.id).then((_) => state = _repo.all());
      }
    });
    return _repo.all();
  }

  Future<void> add(String reference, Accent accent, SpeechEvaluationResult result) async {
    final id = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 20).toRadixString(36)}';
    final record = SpeechEvaluationRecord.fromResult(
      id: id,
      reference: reference,
      accent: accent,
      result: result,
      userId: ref.read(currentUserProvider)?.id,
    );
    await _repo.save(record);
    state = [record, ...state];
  }

  Future<void> delete(String id) async {
    await _repo.softDelete(id);
    state = state.where((r) => r.id != id).toList();
  }
}

final speechRecordsProvider =
    NotifierProvider<SpeechRecordsNotifier, List<SpeechEvaluationRecord>>(SpeechRecordsNotifier.new);

/// 为每个跟读面板创建一个评测会话。
EvaluationSession createEvaluationSession(WidgetRef ref) => EvaluationSession(
      recognizer: ref.read(speechRecognizerProvider),
      evaluator: ref.read(speechEvaluationServiceProvider),
      connectivity: ref.read(connectivityProvider),
      onResult: (reference, accent, result) {
        ref.read(speechRecordsProvider.notifier).add(reference, accent, result);
        ref.read(recordsProvider.notifier).addSpeaking();
      },
    );
