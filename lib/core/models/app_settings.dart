/// 用户设置。
library;

import 'package:flutter/material.dart';

import 'accent.dart';

class AppSettings {
  const AppSettings({
    this.accent = Accent.us,
    this.dailyGoal = 10,
    this.currentBookId = 'cet4',
    this.themeMode = ThemeMode.system,
    this.autoPlay = true,
    this.reminderEnabled = false,
    this.reminderHour = 20,
    this.reminderMinute = 0,
    this.readingFontSize = 18,
    this.speechRate = 0.45,
    this.desiredRetention = 0.9,
  });

  final Accent accent;

  /// 每日新词目标。
  final int dailyGoal;
  final String currentBookId;
  final ThemeMode themeMode;

  /// 出现新单词时自动发音。
  final bool autoPlay;
  final bool reminderEnabled;
  final int reminderHour;
  final int reminderMinute;
  final double readingFontSize;

  /// TTS 语速（0~1）。
  final double speechRate;

  /// FSRS 目标记忆保持率（0.70~0.97，默认 0.9）：越高复习越频繁。
  final double desiredRetention;

  AppSettings copyWith({
    Accent? accent,
    int? dailyGoal,
    String? currentBookId,
    ThemeMode? themeMode,
    bool? autoPlay,
    bool? reminderEnabled,
    int? reminderHour,
    int? reminderMinute,
    double? readingFontSize,
    double? speechRate,
    double? desiredRetention,
  }) =>
      AppSettings(
        accent: accent ?? this.accent,
        dailyGoal: dailyGoal ?? this.dailyGoal,
        currentBookId: currentBookId ?? this.currentBookId,
        themeMode: themeMode ?? this.themeMode,
        autoPlay: autoPlay ?? this.autoPlay,
        reminderEnabled: reminderEnabled ?? this.reminderEnabled,
        reminderHour: reminderHour ?? this.reminderHour,
        reminderMinute: reminderMinute ?? this.reminderMinute,
        readingFontSize: readingFontSize ?? this.readingFontSize,
        speechRate: speechRate ?? this.speechRate,
        desiredRetention: desiredRetention ?? this.desiredRetention,
      );

  factory AppSettings.fromJson(Map<dynamic, dynamic> j) => AppSettings(
        accent: Accent.values.byName((j['accent'] ?? 'us') as String),
        dailyGoal: (j['dailyGoal'] ?? 10) as int,
        currentBookId: (j['currentBookId'] ?? 'cet4') as String,
        themeMode: ThemeMode.values.byName((j['themeMode'] ?? 'system') as String),
        autoPlay: (j['autoPlay'] ?? true) as bool,
        reminderEnabled: (j['reminderEnabled'] ?? false) as bool,
        reminderHour: (j['reminderHour'] ?? 20) as int,
        reminderMinute: (j['reminderMinute'] ?? 0) as int,
        readingFontSize: ((j['readingFontSize'] ?? 18) as num).toDouble(),
        speechRate: ((j['speechRate'] ?? 0.45) as num).toDouble(),
        desiredRetention: ((j['desiredRetention'] ?? 0.9) as num).toDouble().clamp(0.7, 0.97),
      );

  Map<String, dynamic> toJson() => {
        'accent': accent.name,
        'dailyGoal': dailyGoal,
        'currentBookId': currentBookId,
        'themeMode': themeMode.name,
        'autoPlay': autoPlay,
        'reminderEnabled': reminderEnabled,
        'reminderHour': reminderHour,
        'reminderMinute': reminderMinute,
        'readingFontSize': readingFontSize,
        'speechRate': speechRate,
        'desiredRetention': desiredRetention,
      };
}
