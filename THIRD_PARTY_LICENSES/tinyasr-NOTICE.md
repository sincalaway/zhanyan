# TinyASR（离线语音识别）

- 名称：tinyasr（原生库 libtinyasr.so，随 Android APK 分发）+ 模型 tinyasr-en-ru-uk v10（首次使用时下载）
- 版权方：tinyasr authors — Telegram Messenger（https://huggingface.co/TelegramMessenger）/ dkaraush（https://github.com/dkaraush）
- 源码版本：dkaraush/tinyasr commit c2e03f26442ab2e4b9e14c3919a85eede2f86d84（C API 版本 10，Cargo 0.1.0），斩言为编出 Android 动态库在 Cargo.toml 加了 cdylib（tool/build_tinyasr_android.sh），未改其他源码
- 模型版本：huggingface.co/TelegramMessenger/TinyASR revision 0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239，文件 models/en-ru-uk.tzf.gz、models/silero_vad.onnx.gz
- 许可：Apache License 2.0，全文见 `tinyasr-LICENSE`（与上游 LICENSE 逐字相同）
- 上游 NOTICE 文件：无（源码与模型仓库在上述版本均没有 NOTICE）
- 训练数据：主要为 YODAS v3（ESPnet，CC BY 3.0）；语音活动检测 Silero VAD（MIT，Copyright (c) 2020-present Silero Team，全文见 `silero-vad-LICENSE`）

## 核实记录（2026-12-30）
- 源码锁定版本 LICENSE（Apache-2.0）：https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/LICENSE
- 源码 README 许可声明（"tinyasr, including the model files in models/, is licensed under the Apache License 2.0"）：https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/README.md#license
- Cargo.toml `license = "Apache-2.0"`：https://github.com/dkaraush/tinyasr/blob/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/Cargo.toml
- 许可变更提交 ded454f「License update from GPL-v3 to Apache 2.0」（2026-12-29）：https://github.com/dkaraush/tinyasr/commit/ded454f
- 模型锁定版本 LICENSE（Apache-2.0）与模型卡 `license: apache-2.0`：https://huggingface.co/TelegramMessenger/TinyASR/blob/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/LICENSE ，https://huggingface.co/TelegramMessenger/TinyASR/blob/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/README.md
- 当前主分支 LICENSE 同为 Apache-2.0：https://github.com/dkaraush/tinyasr/blob/main/LICENSE
