/// 网络状态监听（connectivity_plus 封装）。
///
/// 用途：口语评测在无网络时自动降级为离线评测；后续云端同步在恢复网络后自动补传。
/// 注意：有网络连接不代表一定能访问外网，真正的请求仍需处理超时与失败。
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

class ConnectivityService {
  ConnectivityService({Connectivity? connectivity}) : _c = connectivity ?? Connectivity();

  final Connectivity _c;

  /// 当前是否联网（检测失败时乐观地认为在线，由后续请求自行处理失败）。
  Future<bool> isOnline() async {
    try {
      return _online(await _c.checkConnectivity());
    } catch (e) {
      debugPrint('connectivity check failed: $e');
      return true;
    }
  }

  /// 网络状态变化流。
  Stream<bool> get onlineChanges => _c.onConnectivityChanged.map(_online).handleError((_) {}).distinct();

  /// 是否为 Wi-Fi / 有线（为「仅 Wi-Fi 同步」预留）。
  Future<bool> isWifi() async {
    try {
      final r = await _c.checkConnectivity();
      return r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  static bool _online(List<ConnectivityResult> r) => r.any((e) => e != ConnectivityResult.none);
}
