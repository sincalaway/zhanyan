/// 麦克风（及 iOS 语音识别）权限申请。
///
/// 部分 Android 系统（MIUI、ColorOS 等）在用户拒绝过之后会静默拒绝，不再弹窗，
/// 而 permission_handler 仍报告 denied —— 页面上的「重新授权」就会变成点了没反应。
/// 这里把「没弹窗就被拒（返回极快）」也当作永久拒绝，引导用户去系统设置开启。
library;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'speech_recognizer.dart';

/// 小于这个耗时的拒绝视为系统静默拒绝（真人看到弹窗再点「拒绝」不可能这么快）。
const kSilentDenyThreshold = Duration(milliseconds: 350);

/// 判断一次申请结果对应的错误类型；全部允许返回 null。
@visibleForTesting
RecognitionErrorType? classifyPermissionResult(Iterable<PermissionStatus> statuses, Duration elapsed) {
  if (statuses.every((s) => s.isGranted || s.isLimited)) return null;
  if (statuses.any((s) => s.isPermanentlyDenied || s.isRestricted)) {
    return RecognitionErrorType.permissionPermanentlyDenied;
  }
  return elapsed < kSilentDenyThreshold
      ? RecognitionErrorType.permissionPermanentlyDenied
      : RecognitionErrorType.permissionDenied;
}

/// 申请麦克风权限（iOS 同时申请语音识别）；被拒时抛出 [RecognitionException]。
Future<void> requestMicPermission({bool speech = false}) async {
  final perms = [Permission.microphone, if (speech) Permission.speech];
  // 已经允许就不再申请
  try {
    final now = await Future.wait(perms.map((p) => p.status)).timeout(const Duration(seconds: 5));
    if (now.every((s) => s.isGranted)) return;
  } catch (e) {
    debugPrint('permission status failed: $e'); // 查询卡住就直接去申请
  }
  final sw = Stopwatch()..start();
  final Map<Permission, PermissionStatus> result;
  try {
    // 正常情况下用户看到弹窗会很快选择；一直不返回多半是系统没弹窗（后台限制 / 上一次申请卡住）
    result = await perms.request().timeout(const Duration(seconds: 60));
  } catch (e) {
    // 上一次申请还没结束等异常：当作普通拒绝，让用户再点一次
    debugPrint('permission request failed: $e');
    throw const RecognitionException(RecognitionErrorType.permissionDenied);
  }
  final type = classifyPermissionResult(result.values, sw.elapsed);
  if (type != null) throw RecognitionException(type);
}
