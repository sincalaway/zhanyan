/// 同步控制器：决定「什么时候同步」，并把同步状态暴露给 UI。
///
/// 自动同步时机（开启「自动同步」时）：
/// - 登录后 / App 启动后；
/// - 本地数据变更后 5 秒（防抖，连续操作只同步一次）；
/// - 网络从断开恢复时（离线期间的变更自动补传）；
/// - App 打开期间每 10 分钟一次（拉取其它设备的变更）。
///
/// 「仅 Wi-Fi 同步」只限制自动同步；手动点「立即同步」总会执行。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../core/config/app_config.dart';
import '../../core/providers.dart';
import '../../core/services/cloud_config_service.dart';
import '../auth/auth_providers.dart';
import '../speech_evaluation/speech_providers.dart';
import 'data/sync_engine.dart';
import 'data/sync_remote.dart';
import 'domain/sync_models.dart';

/// 云端实现（未配置 Supabase 时为 null）。测试中可 override 为假实现。
final syncRemoteProvider = Provider<SyncRemote?>((ref) {
  ref.watch(cloudConfigVersionProvider);
  if (!AppConfig.cloudEnabled || !CloudConfigService.ready) return null;
  return SupabaseSyncRemote(Supabase.instance.client);
});

final syncEngineProvider = Provider<SyncEngine?>((ref) {
  final remote = ref.watch(syncRemoteProvider);
  if (remote == null) return null;
  final store = ref.watch(localStoreProvider);
  return SyncEngine(
    remote: remote,
    meta: store.meta,
    boxes: {
      SyncEntity.wordProgress: store.progress,
      SyncEntity.dailyRecord: store.records,
      SyncEntity.notebook: store.customBooks,
      SyncEntity.speechRecord: store.speechRecords,
    },
  );
});

class SyncController extends Notifier<SyncState> {
  static const _settingsKey = 'sync_settings';
  static const _lastKey = 'sync_last';
  static const _conflictsKey = 'sync_conflicts';
  static const debounce = Duration(seconds: 5);
  static const periodic = Duration(minutes: 10);

  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _debounce;
  Timer? _periodic;
  bool _running = false;

  Box get _meta => ref.read(localStoreProvider).meta;
  SyncEngine? get _engine => ref.read(syncEngineProvider);
  String? get _userId => ref.read(currentUserProvider)?.id;

  @override
  SyncState build() {
    final engine = ref.watch(syncEngineProvider);
    final user = ref.watch(currentUserProvider);
    ref.onDispose(_dispose);

    final raw = _meta.get(_settingsKey);
    final settings = raw is Map ? SyncSettings.fromJson(raw) : const SyncSettings();
    final last = DateTime.tryParse('${_meta.get(_lastKey)}');
    final conflicts = ((_meta.get(_conflictsKey) as List?) ?? const [])
        .whereType<Map>()
        .map(SyncConflict.fromJson)
        .whereType<SyncConflict>()
        .toList();

    if (engine == null) return SyncState(phase: SyncPhase.unavailable, settings: settings);
    if (user == null) {
      return SyncState(
        phase: SyncPhase.signedOut,
        settings: settings,
        pending: engine.pendingCount(null),
        conflicts: conflicts,
      );
    }

    // 监听本地变更（离线队列）、网络恢复、定时拉取
    for (final box in engine.boxes.values) {
      _subs.add(box.watch().listen((_) => _onLocalChange()));
    }
    _subs.add(ref.read(connectivityProvider).onlineChanges.listen((online) {
      if (online) _autoSync();
    }));
    _periodic = Timer.periodic(periodic, (_) => _autoSync());
    Future.microtask(_autoSync); // 登录后 / 启动后立即同步一次

    return SyncState(
      phase: SyncPhase.idle,
      pending: engine.pendingCount(user.id),
      lastSyncAt: last,
      conflicts: conflicts,
      settings: settings,
    );
  }

  void _dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _debounce?.cancel();
    _periodic?.cancel();
  }

  void _onLocalChange() {
    if (_running) return; // 同步自身写入本地时不再触发
    final engine = _engine;
    if (engine == null) return;
    state = state.copyWith(pending: engine.pendingCount(_userId));
    _debounce?.cancel();
    _debounce = Timer(debounce, () {
      if (state.pending > 0) _autoSync();
    });
  }

  Future<void> _autoSync() async {
    if (!state.settings.autoSync) return;
    await syncNow(manual: false);
  }

  /// 立即同步。返回 null 表示成功，否则为错误信息。
  Future<String?> syncNow({bool manual = true}) async {
    final engine = _engine;
    final userId = _userId;
    if (engine == null) return '云端服务未配置（设置 → 云服务配置）';
    if (userId == null) return '请先登录';
    if (_running) return null;

    final conn = ref.read(connectivityProvider);
    if (!await conn.isOnline()) {
      state = state.copyWith(phase: SyncPhase.offline, pending: engine.pendingCount(userId));
      return '当前没有网络，变更已保存在本机，联网后自动同步';
    }
    if (!manual && state.settings.wifiOnly && !await conn.isWifi()) {
      state = state.copyWith(phase: SyncPhase.waitingWifi, pending: engine.pendingCount(userId));
      return null;
    }

    _running = true;
    state = state.copyWith(phase: SyncPhase.syncing, clearError: true);
    try {
      final report = await engine.sync(userId);
      final now = DateTime.now();
      await _meta.put(_lastKey, now.toIso8601String());
      final conflicts = [...report.conflicts.reversed, ...state.conflicts].take(50).toList();
      if (report.conflicts.isNotEmpty) {
        await _meta.put(_conflictsKey, conflicts.map((c) => c.toJson()).toList());
      }
      if (report.changedLocal) _reloadLocalState();
      state = state.copyWith(
        phase: SyncPhase.success,
        lastSyncAt: now,
        lastReport: report,
        conflicts: conflicts,
        pending: engine.pendingCount(userId),
      );
      return null;
    } catch (e) {
      debugPrint('sync failed: $e');
      final msg = e is SyncRemoteException ? e.message : '同步失败，稍后自动重试';
      state = state.copyWith(phase: SyncPhase.error, error: msg, pending: engine.pendingCount(userId));
      return msg;
    } finally {
      _running = false;
    }
  }

  /// 拉取到云端变更后，让各业务 Notifier 重新从 Hive 读取。
  void _reloadLocalState() {
    ref.invalidate(progressProvider);
    ref.invalidate(recordsProvider);
    ref.invalidate(booksProvider);
    ref.invalidate(speechRecordsProvider);
  }

  Future<void> updateSettings(SyncSettings s) async {
    await _meta.put(_settingsKey, s.toJson());
    state = state.copyWith(settings: s);
    if (s.autoSync && state.pending > 0) unawaited(_autoSync());
  }

  /// 手动处理一条冲突：改用另一版本，或（生词本）合并两版。
  Future<void> resolveConflict(SyncConflict c, {bool merge = false}) async {
    final engine = _engine;
    if (engine == null) return;
    await engine.resolveConflict(c, merge: merge);
    final rest = state.conflicts.where((x) => !identical(x, c)).toList();
    await _meta.put(_conflictsKey, rest.map((x) => x.toJson()).toList());
    _reloadLocalState();
    state = state.copyWith(conflicts: rest, pending: engine.pendingCount(_userId));
  }

  Future<void> clearConflicts() async {
    await _meta.delete(_conflictsKey);
    state = state.copyWith(conflicts: const []);
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncState>(SyncController.new);
