import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/config/app_config.dart';
import 'package:zhanyan/core/services/cloud_config_service.dart';

void main() {
  tearDown(() => AppConfig.applyOverride(null));

  test('App 内配置覆盖编译期值，清除后恢复', () {
    expect(AppConfig.hasOverride, isFalse);
    AppConfig.applyOverride({'url': ' https://a.supabase.co ', 'anon_key': 'k', 'redirect': ''});
    expect(AppConfig.supabaseUrl, 'https://a.supabase.co');
    expect(AppConfig.supabaseAnonKey, 'k');
    expect(AppConfig.cloudEnabled, isTrue);
    expect(AppConfig.hasOverride, isTrue);
    AppConfig.applyOverride(null);
    expect(AppConfig.supabaseUrl, AppConfig.buildSupabaseUrl);
  });

  test('URL 校验', () {
    expect(CloudConfigService.validateUrl('https://a.supabase.co'), isNull);
    expect(CloudConfigService.validateUrl('http://192.168.1.2:54321'), isNull);
    expect(CloudConfigService.validateUrl(''), isNull);
    expect(CloudConfigService.validateUrl('a.supabase.co'), isNotNull);
    expect(CloudConfigService.validateUrl('ftp://x'), isNotNull);
  });
}
