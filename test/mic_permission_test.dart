// 麦克风权限：系统静默拒绝（不弹窗）要按「永久拒绝」处理，引导去系统设置。
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:zhanyan/features/speech_evaluation/data/mic_permission.dart';
import 'package:zhanyan/features/speech_evaluation/data/speech_recognizer.dart';

void main() {
  test('全部允许 → null', () {
    expect(classifyPermissionResult([PermissionStatus.granted, PermissionStatus.granted], Duration.zero), isNull);
  });
  test('用户看到弹窗后拒绝 → 可重新申请', () {
    expect(classifyPermissionResult([PermissionStatus.denied], const Duration(seconds: 2)),
        RecognitionErrorType.permissionDenied);
  });
  test('瞬间被拒（系统不再弹窗）→ 永久拒绝，去系统设置', () {
    expect(classifyPermissionResult([PermissionStatus.denied], const Duration(milliseconds: 40)),
        RecognitionErrorType.permissionPermanentlyDenied);
  });
  test('永久拒绝 / 受限', () {
    expect(classifyPermissionResult([PermissionStatus.granted, PermissionStatus.permanentlyDenied], const Duration(seconds: 3)),
        RecognitionErrorType.permissionPermanentlyDenied);
    expect(classifyPermissionResult([PermissionStatus.restricted], const Duration(seconds: 3)),
        RecognitionErrorType.permissionPermanentlyDenied);
  });
}
