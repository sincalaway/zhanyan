import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/models/accent.dart';
import 'package:zhanyan/core/network/connectivity_service.dart';
import 'package:zhanyan/features/auth/data/auth_repository.dart';
import 'package:zhanyan/features/auth/domain/app_user.dart';
import 'package:zhanyan/features/speech_evaluation/data/speech_evaluation_service.dart';
import 'package:zhanyan/features/speech_evaluation/data/speech_recognizer.dart';
import 'package:zhanyan/features/speech_evaluation/domain/speech_evaluation_models.dart';
import 'package:zhanyan/features/speech_evaluation/domain/text_scorer.dart';
import 'package:zhanyan/features/speech_evaluation/presentation/evaluation_session.dart';

class FakeRecognizer implements SpeechRecognizer {
  FakeRecognizer({this.text = '', this.readyError, this.onlineError, this.offlineError});
  String text;
  RecognitionErrorType? readyError;
  RecognitionErrorType? onlineError;
  RecognitionErrorType? offlineError;
  final calls = <bool>[];

  @override
  String get name => 'fake';
  bool hang = false;
  @override
  Future<void> ensureReady() async {
    if (hang) return Completer<void>().future; // 模拟系统服务卡死
    if (readyError != null) throw RecognitionException(readyError!);
  }

  @override
  Future<String> recognize({
    required String localeId,
    required bool onDevice,
    List<String> hints = const [],
    Duration listenFor = const Duration(seconds: 30),
    void Function(double level)? onLevel,
    void Function(String partial)? onPartial,
  }) async {
    calls.add(onDevice);
    final err = onDevice ? offlineError : onlineError;
    if (err != null) throw RecognitionException(err);
    onLevel?.call(0.5);
    onPartial?.call(text);
    return text;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> cancel() async {}
}

class FakeConnectivity extends ConnectivityService {
  FakeConnectivity(this.online);
  final bool online;
  @override
  Future<bool> isOnline() async => online;
}

void main() {
  const scorer = TextScorer();
  SpeechEvaluationResult score(String ref, String heard, {int ms = 2000}) => scorer.score(
      reference: ref, recognized: heard, duration: Duration(milliseconds: ms), mode: EvaluationMode.online);

  group('TextScorer 句子', () {
    test('完全一致：高分且无薄弱词', () {
      final r = score('Time is precious.', 'time is precious', ms: 2000);
      expect(r.tokens.every((t) => t.score == 100), isTrue);
      expect(r.completeness, 100);
      expect(r.overall, greaterThanOrEqualTo(90));
    });

    test('结果确定（同样输入同样分数）', () {
      expect(score('I like reading books', 'I like read books').overall,
          score('I like reading books', 'I like read books').overall);
    });

    test('漏读：标记为漏读，完整度下降', () {
      final r = score('Time is precious.', 'time is');
      expect(r.tokens.last.isMissing, isTrue);
      expect(r.tokens.last.isWeak, isTrue);
      expect(r.completeness, lessThan(80));
    });

    test('读错：近似词得中等分，标红或标黄', () {
      final r = score('I like reading books', 'I like read books');
      final t = r.tokens[2];
      expect(t.heard, 'read');
      expect(t.score, inInclusiveRange(50, 88));
      expect(r.tokens[3].score, 100);
    });

    test('同音词容错（their / there，four / for）', () {
      final r = score('Put it over there.', 'put it over their');
      expect(r.tokens.last.score, greaterThanOrEqualTo(90));
      expect(TextScorer.soundKey('write'), TextScorer.soundKey('right'));
      expect(TextScorer.soundKey('four'), TextScorer.soundKey('for'));
    });

    test('数字与缩写规范化', () {
      expect(score('I have two cats', 'I have 2 cats').tokens[2].score, 100);
      expect(score("Don't worry", 'dont worry').tokens.first.score, 100);
    });

    test('多读与填充词降低流利度', () {
      final clean = score('Nice to meet you', 'nice to meet you', ms: 1800);
      final messy = score('Nice to meet you', 'um nice nice to uh meet you you', ms: 1800);
      expect(messy.fluency, lessThan(clean.fluency));
      expect(messy.completeness, 100);
    });

    test('什么都没对上：低分', () {
      final r = score('The weather is lovely today', 'banana');
      expect(r.overall, lessThan(40));
    });

    test('虚词漏读比实词漏读扣分少', () {
      final missFunction = score('I went to the park', 'I went to park');
      final missContent = score('I went to the park', 'I went to the');
      expect(missFunction.completeness, greaterThan(missContent.completeness));
    });
  });

  group('TextScorer 单词', () {
    test('读对：所有音节高分', () {
      final r = score('information', 'information', ms: 1200);
      expect(r.tokens.length, greaterThan(1));
      expect(r.tokens.every((t) => t.score >= 94), isTrue);
      expect(r.overall, greaterThanOrEqualTo(90));
    });

    test('识别拆成两个词也能对上', () {
      final r = score('forget', 'for get', ms: 1200);
      expect(r.accuracy, greaterThanOrEqualTo(94));
    });

    test('读错：按音节标出薄弱处', () {
      final r = score('table', 'tab', ms: 1000);
      expect(r.tokens.first.score, greaterThan(r.tokens.last.score));
    });

    test('没识别到：0 分', () {
      final r = score('apple', '');
      expect(r.overall, 0);
    });
  });

  group('SpeechEvaluationRecord', () {
    test('JSON 往返，带同步字段', () {
      final result = score('Hello world', 'hello world');
      final rec = SpeechEvaluationRecord.fromResult(
          id: 'r1', reference: 'Hello world', accent: Accent.uk, result: result, userId: 'u1');
      final back = SpeechEvaluationRecord.fromJson(rec.toJson());
      expect(back.id, 'r1');
      expect(back.accent, Accent.uk);
      expect(back.userId, 'u1');
      expect(back.overall, result.overall);
      expect(back.needsSync, isTrue);
      expect(back.isDeleted, isFalse);
      final synced = back.copyWith(syncedAt: back.updatedAt.add(const Duration(seconds: 1)));
      expect(synced.needsSync, isFalse);
    });
  });

  group('EvaluationSession', () {
    EvaluationSession session(FakeRecognizer rec, {bool online = true, List<SpeechEvaluationResult>? out}) =>
        EvaluationSession(
          recognizer: rec,
          evaluator: const LocalSpeechEvaluationService(),
          connectivity: FakeConnectivity(online),
          onResult: (_, __, r) => out?.add(r),
        );

    test('准备阶段卡死：超时报错，不会一直停在准备麦克风', () async {
      final old = EvaluationSession.prepareTimeout;
      EvaluationSession.prepareTimeout = const Duration(milliseconds: 50);
      addTearDown(() => EvaluationSession.prepareTimeout = old);
      final s = session(FakeRecognizer()..hang = true);
      await s.start('Good morning', Accent.us);
      expect(s.phase, SessionPhase.error);
      expect(s.errorDetail, 'prepare_timeout');
    });

    test('准备中可以取消', () async {
      final s = session(FakeRecognizer()..hang = true);
      unawaited(s.start('Good morning', Accent.us));
      await Future<void>.delayed(Duration.zero);
      expect(s.phase, SessionPhase.preparing);
      await s.cancel();
      expect(s.phase, SessionPhase.idle);
      expect(s.busy, isFalse);
    });

    test('在线：识别后出分并回调保存', () async {
      final out = <SpeechEvaluationResult>[];
      final s = session(FakeRecognizer(text: 'good morning'), out: out);
      await s.start('Good morning', Accent.us);
      expect(s.phase, SessionPhase.result);
      expect(s.mode, EvaluationMode.online);
      expect(s.result!.overall, greaterThan(80));
      expect(out, hasLength(1));
      expect(s.attempts, 1);
    });

    test('无网络：直接用设备端离线识别', () async {
      final rec = FakeRecognizer(text: 'good morning');
      final s = session(rec, online: false);
      await s.start('Good morning', Accent.us);
      expect(rec.calls, [true]);
      expect(s.result!.mode, EvaluationMode.offline);
    });

    test('在线识别网络失败：自动降级为离线重试', () async {
      final rec = FakeRecognizer(text: 'good morning', onlineError: RecognitionErrorType.network);
      final s = session(rec);
      await s.start('Good morning', Accent.us);
      expect(rec.calls, [false, true]);
      expect(s.phase, SessionPhase.result);
      expect(s.result!.mode, EvaluationMode.offline);
    });

    test('离线也不可用：给出明确错误', () async {
      final rec = FakeRecognizer(offlineError: RecognitionErrorType.offlineUnavailable);
      final s = session(rec, online: false);
      await s.start('Good morning', Accent.us);
      expect(s.phase, SessionPhase.error);
      expect(s.error, RecognitionErrorType.offlineUnavailable);
    });

    test('权限被拒', () async {
      final s = session(FakeRecognizer(readyError: RecognitionErrorType.permissionDenied));
      await s.start('Good morning', Accent.us);
      expect(s.error, RecognitionErrorType.permissionDenied);
    });

    test('没听到声音：noMatch', () async {
      final s = session(FakeRecognizer(text: '  '));
      await s.start('Good morning', Accent.us);
      expect(s.error, RecognitionErrorType.noMatch);
    });
  });

  group('Auth', () {
    test('邮箱与密码校验', () {
      expect(AuthValidators.email('a@b.com'), isNull);
      expect(AuthValidators.email('abc'), isNotNull);
      expect(AuthValidators.password('short1'), isNotNull);
      expect(AuthValidators.password('longpassword'), isNotNull);
      expect(AuthValidators.password('abcd1234'), isNull);
    });

    test('未配置云端时为本地模式，操作给出中文提示', () async {
      const repo = UnconfiguredAuthRepository();
      expect(repo.isConfigured, isFalse);
      expect(repo.currentUser, isNull);
      await expectLater(repo.signInWithEmail('a@b.com', 'abcd1234'),
          throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('本地模式'))));
    });

    test('AppUser 昵称取邮箱前缀', () {
      expect(const AppUser(id: '1', email: 'lily@example.com').displayName, 'lily');
    });
  });
}
