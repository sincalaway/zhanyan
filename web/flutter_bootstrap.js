{{flutter_js}}
{{flutter_build_config}}

// 不使用 Flutter（已弃用的）Service Worker，避免更新后仍加载旧版本；
// 同时注销旧版本遗留的 Service Worker 并清除其缓存。
if ('serviceWorker' in navigator) {
  navigator.serviceWorker.getRegistrations().then(function (regs) {
    regs.forEach(function (r) { r.unregister(); });
  });
  if (window.caches) {
    caches.keys().then(function (keys) { keys.forEach(function (k) { caches.delete(k); }); });
  }
}

_flutter.loader.load();
