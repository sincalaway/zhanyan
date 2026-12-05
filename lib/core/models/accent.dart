/// 发音偏好：美音 / 英音。
enum Accent {
  us('美音', 'en-US'),
  uk('英音', 'en-GB');

  const Accent(this.label, this.locale);
  final String label;

  /// TTS 使用的语言代码。
  final String locale;
}
