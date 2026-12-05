/// 口语评测相关 Provider（服务可在测试中 override 替换）。
library;

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/accent.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/providers.dart';
import '../auth/auth_providers.dart';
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

final speechRecognizerProvider = Provider<SpeechRecognizer>((ref) => SttSpeechRecognizer());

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
