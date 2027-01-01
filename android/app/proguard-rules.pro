# 拍照识别只打包了中文（含拉丁）文字识别模型；插件引用的其他文字脚本类不存在，忽略之。
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# ML Kit 靠反射注册组件（ComponentRegistrar），被 R8 改名/裁掉会在初始化时空指针（v1.8.8 真机：识别失败 NullPointerException getClass()）
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_bundled_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_translate.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google_mlkit_** { *; }
-keep class com.google_mlkit_commons.** { *; }
-dontwarn com.google.android.gms.**
