/// 学习提醒服务（接口 + 默认实现）。
///
/// 当前默认实现只记录设置，不发送系统通知 —— 这样 MVP 不需要额外的原生配置。
/// 接入真实通知时：添加 `flutter_local_notifications` + `timezone`，实现
/// [ReminderService.apply]，在其中按 `reminderHour:reminderMinute` 调用
/// `zonedSchedule(..., matchDateTimeComponents: DateTimeComponents.time)`
/// 安排每日重复通知，并在 `reminderEnabled == false` 时 `cancelAll()`；
/// 然后在 providers 中替换 [reminderServiceProvider] 的实现即可，UI 无需改动。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_settings.dart';

abstract class ReminderService {
  Future<void> apply(AppSettings settings);
}

class NoopReminderService implements ReminderService {
  @override
  Future<void> apply(AppSettings settings) async {
    debugPrint('Reminder ${settings.reminderEnabled ? 'on' : 'off'} '
        '${settings.reminderHour}:${settings.reminderMinute}');
  }
}

final reminderServiceProvider = Provider<ReminderService>((ref) => NoopReminderService());
