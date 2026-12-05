/// 网络请求统一的超时与重试策略。
///
/// - 建连 / 首字节超时 [connectTimeout]；流式响应两段数据之间的空闲超时 [idleTimeout]；
/// - 只对「可重试」的失败重试：网络异常、超时、HTTP 408 / 429 / 5xx；
/// - 指数退避：1s、2s、4s…，最多 [maxRetries] 次；
/// - 流式请求只在收到第一个字节之前重试，避免重复输出。
library;

import 'dart:async';
import 'dart:math';

class HttpPolicy {
  const HttpPolicy({
    this.connectTimeout = const Duration(seconds: 30),
    this.idleTimeout = const Duration(seconds: 60),
    this.maxRetries = 2,
    this.baseDelay = const Duration(seconds: 1),
  });

  final Duration connectTimeout;
  final Duration idleTimeout;
  final int maxRetries;
  final Duration baseDelay;

  static const standard = HttpPolicy();

  static bool isRetryableStatus(int code) => code == 408 || code == 429 || code >= 500;

  Duration delayFor(int attempt) => baseDelay * pow(2, attempt).toInt();

  /// 执行 [run]，失败且 [shouldRetry] 为真时按退避重试。
  Future<T> retry<T>(Future<T> Function(int attempt) run, {required bool Function(Object error) shouldRetry}) async {
    var attempt = 0;
    while (true) {
      try {
        return await run(attempt);
      } catch (e) {
        if (attempt >= maxRetries || !shouldRetry(e)) rethrow;
        await Future<void>.delayed(delayFor(attempt));
        attempt++;
      }
    }
  }
}
