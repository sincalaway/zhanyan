# 斩言 Zhanyan

> 图背单词 × 自然拼读 × 无限次口语测评 × 分级阅读
> 「百词斩」的趣味图背 + 「多言同学」的拼读、口语与阅读 —— **完全免费、无广告、无内购、核心功能离线可用。**

<p align="center">
  <img src="docs/screenshots/home.png" width="200"/>
  <img src="docs/screenshots/learn_image_first.png" width="200"/>
  <img src="docs/screenshots/learn_revealed.png" width="200"/>
  <img src="docs/screenshots/learn_quiz.png" width="200"/>
</p>
<p align="center">
  <img src="docs/screenshots/article_g4.png" width="200"/>
  <img src="docs/screenshots/word_detail.png" width="200"/>
  <img src="docs/screenshots/phonics.png" width="200"/>
  <img src="docs/screenshots/stats.png" width="200"/>
</p>
<p align="center">
  <img src="docs/screenshots/tablet_learn.png" width="820"/>
</p>

---

## 快速开始

```bash
# 需要 Flutter 3.35+（已在 Flutter 3.50.2 / Dart 3.14 上验证）
git clone https://github.com/sincalaway/zhanyan.git
cd zhanyan
flutter pub get
flutter run            # 连接 Android / iOS 设备或模拟器
```

常用命令：

| 命令 | 说明 |
|------|------|
| `flutter test` | 运行单元测试 + 端到端冒烟测试（手机 / 平板两种尺寸） |
| `flutter analyze` | 静态检查（当前 0 issue） |
| `python3 tool/build_wordbooks.py` | 修改 `tool/words_src.txt` 后重新生成词书 JSON |
| `python3 tool/articles_src.py` | 重新生成阅读文章 JSON |
| `ZHANYAN_FONTS=<字体目录> flutter test test/screenshots_test.dart --update-goldens` | 重新生成 README 截图 |

权限：Android 已声明 `INTERNET`、`RECORD_AUDIO` 及 TTS / 语音识别 `<queries>`；iOS 已添加麦克风与语音识别用途说明。

---


## 在线体验（Web 版）

https://sincalaway.github.io/zhanyan/ （由 `tool/deploy_web.sh` 构建发布到 gh-pages）

## Android 安装包

到 [Releases](https://github.com/sincalaway/zhanyan/releases) 下载最新 APK：大多数手机选 `arm64-v8a`，不确定就选 `universal`。

APK 由 GitHub Actions（`.github/workflows/android.yml`）在云端构建：
- 推送 `v*` 标签（如 `git tag v1.1.0 && git push origin v1.1.0`）自动构建并发布到 Releases；
- 也可在 Actions 页手动运行，产物在该次运行的 Artifacts 里；
- 在仓库 Settings → Secrets 配置 `SUPABASE_URL`、`SUPABASE_ANON_KEY`（可选 `AUTH_REDIRECT_URL`）后，APK 会内置云服务配置；不配也行，装好后在「设置 → 云服务配置」里填写即可；
- 从 v1.2.0 起使用固定的 release 签名，新版可直接覆盖安装。证书 SHA-256：`02:B4:57:F3:94:F8:58:55:20:EB:14:96:FA:4F:18:53:9D:44:31:C7:97:FF:CC:52:04:3D:B5:DD:42:68:2F:BF`（有效期至 2056 年）。
- 签名密钥不在仓库里：CI 从 Secrets `ANDROID_KEYSTORE_BASE64` / `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS` / `ANDROID_KEY_PASSWORD` 还原到 `android/key.properties` + `android/release.jks`（均已 gitignore）；本地没有 `key.properties` 时自动退回 debug 签名。
- 旧版（v1.1.x 及之前，debug 签名）升级到 v1.2.0 需卸载一次：先在「设置 → 导出数据」保存 JSON，装新版后「导入数据」。

## 离线词典与发音

- 查词页 / 阅读点词使用离线词典 `assets/data/dict.tsv`：约 2.7 万词 + 2.7 万词形映射（built → build），
  释义裁剪自 [ECDICT](https://github.com/skywind3000/ECDICT)（MIT），英 / 美音标来自 [ipa-dict](https://github.com/open-dict-data/ipa-dict)（MIT）并经 `tool/ipa_norm.py` 规范为国内词典常见写法，由 `tool/build_dict.py` 生成。
- 英音 / 美音双发音：联网时为有道词典真人发音，预加载 + 播放器池，连续点击不同单词也能即点即播；离线回退系统 TTS。
- Logo 源图 `assets/brand/icon_512.webp`，`python3 tool/build_icons.py` 一键生成 Android / iOS / Web 全套图标与启动图。

## 云端账号配置（Supabase，可选）

1. 在 [supabase.com](https://supabase.com) 新建项目（免费额度足够个人使用）；
2. SQL Editor 中执行 `supabase/schema.sql`；
3. Authentication › URL Configuration 中把 Site URL 设为 Web 版地址（邮件确认链接会跳回这里）；
4. 复制 `env/example.json` 为 `env/dev.json`，填入 Project URL 和 anon key（该文件已加入 .gitignore，**不要提交密钥**）；
5. 运行：`flutter run --dart-define-from-file=env/dev.json`（打包同理）。
6. 或者不改打包参数，直接在 App「设置 → 云服务配置」填写 URL 与 anon key：保存在本机、立即重连，优先于打包时的值，不随备份导出；切换项目会重置同步游标。

不配置时 App 以本地模式运行，学习数据保存在本机。

### 云同步怎么工作
- **本地优先**：所有读写都在本机 Hive 完成，离线照常学习；每条可同步数据带 `user_id / updated_at / synced_at / is_deleted`。
- **离线队列**：`updated_at > synced_at` 的记录就是待上传队列，联网后自动补传。
- **增量同步**：先按服务端时间游标拉取云端变更，再批量 upsert 本地变更（`SyncEngine`）。
- **冲突**：两端都改过同一条记录时以 `updated_at` 最新者为准（客户端 + 数据库触发器双重保证），并在「云同步」页列出冲突记录。
- **自动同步时机**：登录后、本地变更 5 秒后（防抖）、网络恢复时、App 打开期间每 10 分钟；可关闭自动同步或设为「仅 Wi-Fi」，手动「立即同步」随时可用。
- 同步范围：单词进度（含复习计划）、打卡与学习时长、生词本与自建词书、口语测评记录。

## AI 对话陪练配置

「我的 › AI 对话陪练」或「设置 › AI 模型配置」：选择后端，填写 Base URL、API Key、模型名，点「测试连接」。
API Key 保存在系统安全存储（`flutter_secure_storage`），不会写进代码或上传。

| 服务商 | Base URL | 模型示例 |
|--------|----------|----------|
| DeepSeek | `https://api.deepseek.com/v1` | `deepseek-chat` |
| 通义千问 | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `qwen-plus` |
| 智谱 GLM | `https://open.bigmodel.cn/api/paas/v4` | `glm-4-flash`（免费） |
| 硅基流动 | `https://api.siliconflow.cn/v1` | `Qwen/Qwen2.5-7B-Instruct` |

> 网页版受浏览器跨域限制，部分服务商的接口可能无法直接调用，建议在 App 中使用；网页版流式输出会在回复完成后一次性显示。
### 本地模型（完全免费、离线）

**Ollama**
```bash
ollama pull qwen2.5:7b          # 中文与英语都不错；配置低可用 qwen2.5:3b
OLLAMA_HOST=0.0.0.0 OLLAMA_ORIGINS=* ollama serve   # 手机 / 网页访问电脑时需要
```
App 里选「Ollama」，地址填 `http://电脑局域网IP:11434`（本机用 `http://localhost:11434`），点「获取模型」选择后测试连接。

**llama.cpp**
```bash
llama-server -m qwen2.5-3b-instruct-q4_k_m.gguf -c 4096 --host 0.0.0.0 --port 8080
```
App 里选「llama.cpp」，填地址、模型路径（用于展示）与上下文长度；App 会按上下文长度自动控制携带的历史条数，并开启 `cache_prompt` 复用 KV 缓存。

切换后端即时生效（Riverpod 热切换），正在进行的对话下一句就会用新后端。


## 口语评测说明

| 平台 | 在线识别 | 离线识别 |
|------|----------|----------|
| Android | 系统语音服务（Google） | 需在系统设置中下载英语离线语音包 |
| iOS | SFSpeechRecognizer | iOS 13+，需已下载英语听写模型 |
| Web | Chrome / Edge（Web Speech API） | 不支持 |

权限：Android `RECORD_AUDIO`，iOS `NSMicrophoneUsageDescription` + `NSSpeechRecognitionUsageDescription`，均已配置。

## 功能一览

> **拍照识别**（v1.8.8，首页「拍照识别」）：拍照或从相册上传，ML Kit 在手机本地识别中英文（模型打包进 APK，无需谷歌服务）；点英文单词查释义，每段可朗读（中文用系统中文语音）、英⇄中翻译（ML Kit 离线翻译，首次下载模型；不可用时用 AI 助手）、按句跟读、改字、复制、AI 讲解。仅 Android / iOS（iOS 暂只认英文）。

### 1. 图背单词（百词斩灵魂）
- **一词一图**：每个词配插画（离线 emoji 插画 + 按词取色渐变背景；支持 `imageUrl` 网络图，失败自动回退）。
- **图片优先**：先看图 + 例句译文联想，**点击才揭晓**单词、音标、释义、例句、联想记忆、自然拼读拆解。
- **手势友好**：每组 5 词，左右滑动切换；「不认识 / 认识 / **斩**」（斩 = 太简单，直接掌握，不再复习）。
- **五种检验模式自动轮换**：看图选义、听音选义、拼写（可提示字母）、例句填空、看义选图。
- **答错即回看**：立刻弹出单词卡，题目换一种模式排到队尾，直到答对。
- **真人发音**：有网时播放有道真人发音，离线自动回退系统 TTS；美音 / 英音一键切换。

### 2. 科学记忆系统
- 复习排期使用 **FSRS**（官方 Dart 包 `fsrs`，见 `core/services/srs_engine.dart`）：每个词一张卡片（stability / difficulty / due），随进度存入 Hive 并参与云同步；作答映射 Again（答错）/ Hard（慢）/ Good / Easy（3 秒内答对）；「设置 → 目标记忆保持率」默认 90%。
- 旧版九档艾宾浩斯进度在启动时一次性、确定性地换算为 FSRS 卡片：保留原到期时间（不会突然一批到期），按原排定间隔推 stability、按遗忘次数和错题率推 difficulty；可重入，不刷新 updated_at，多设备各自迁移结果一致。
- 统计页「复习预测」显示今天起 7 天每天到期的单词数。
- 天级复习统一对齐到到期日当地凌晨 4 点；fsrs 内部一律用 UTC，展示时转本地。
- **今日计划** = 当前词书未学新词（按每日目标）+ 所有到期复习词，首页实时刷新。
- 单词状态：**新词 / 学习中 / 熟悉 / 掌握**；词书内可按状态筛选。
- 可视化：本周打卡条、月度打卡日历、连续 / 最长连续天数、掌握率、近 14 天学习量柱状图。

### 3. 自然拼读 + 发音体系
- **音标卡片**：长元音、短元音、双元音、辅音清浊对等核心音标，含发音要领、常见字母组合、可点读示例词。
- **拼读拆解**：任意单词 → 音节着色 + 规则标注（魔术 e、元音组合、r 控制元音、辅音组合、开 / 闭音节、常见后缀），点击音节单独听读。
- 美音 / 英音音标与发音全局切换。

### 4. 真实语音识别与口语评测（影子跟读）
- 单词、例句、文章句子都能跟读，**不限次数**；录音时显示实时波形和识别中的文字。
- 统一接口 `SpeechEvaluationService`（默认 `LocalSpeechEvaluationService`），识别层 `SpeechRecognizer`（默认系统语音识别 `speech_to_text`），都可替换为讯飞 / 腾讯 / 阿里等云端引擎。
- **无谷歌服务的手机（华为、小米等）**：Android 端内置 sherpa-onnx 离线英文识别（`SherpaSpeechRecognizer`）。「自动」模式下检测到系统识别不可用就切到离线识别；断网且没有系统离线语言包时也会改用它。模型（Kroko 流式英文 zipformer 2025-08-06，约 68 MB，社区版 CC BY-SA；v1.7.2 起替换准确率很低的 zipformer en 20M）不打进安装包，首次使用时从 hf-mirror.com 下载（失败回退 huggingface.co），有进度与失败提示。设置 › 语音识别引擎 可手动选择 自动 / 谷歌 / 离线，并管理模型。
- 评分算法 `TextScorer`（纯函数、结果确定）：加权编辑距离词级对齐（能区分漏读 / 多读 / 读错）+ 同音容错（their/there）+ 数字与缩写规范化 + 虚词降权；输出总分与**准确度 / 流利度 / 完整度**。
- **错误高亮**：句子按单词、单词按音节着色（红 < 70 ≤ 黄 < 85 ≤ 绿），漏读加删除线，点按查看得分和听到的内容。
- **美音 / 英音切换**：同时影响标准发音和识别语言；提供「再读一次」「标准发音」。
- **单词发音离线包（App）**：设置 › 发音 › 单词发音离线包，美音 / 英音各约 130 MB（CozyLingo Open v0.2.0 Release 附件 audio-us.zip / audio-uk.zip，Edge TTS 预生成，CC BY 4.0），支持断点续传。下载后不解压：读 zip 中央目录建索引，播放时只解出该词的 mp3（`core/services/word_audio_pack.dart`）。单词发音顺序：在线真人发音 → 离线包（所选口音没有时用另一口音）→ 系统 TTS；检测到断网时跳过在线发音。
- **离线句子朗读（Android）**：设置 › 语音识别与离线朗读 › 下载音色（Piper VITS en_US amy-low，约 63 MB，hf-mirror.com 下载）。下载后例句、跟读原句、文章段落都由 sherpa-onnx 在本机合成（后台 Isolate，按句切块边合成边播放，结果缓存）；sherpa-onnx 2.x 不再内置 espeak-ng，音素来自内置发音词典 `assets/tts/lexicon-en-us.txt`（16.8 万词，来自 sherpa-onnx tts-models 发布），数字自动转成英文单词，词典外的词会跳过。未下载或合成失败时依次回退在线朗读、系统 TTS。
- **离线降级**：无网络时自动改用设备端离线识别并提示「离线评测模式」；在线识别遇到网络错误自动降级重试。
- 完整的状态处理：准备中、评分中、权限被拒（可重新授权 / 跳转系统设置）、设备不支持、离线包缺失、没听清。
- 每次评测保存为 `SpeechEvaluationRecord`（含 `user_id / updated_at / synced_at / is_deleted`），「我的 › 测评记录」可查看历史、平均分并再次跟读。

### 4.2 AI 场景对话陪练
- **9 个场景**：自由聊天、餐厅点餐、机场值机、酒店入住、求职面试、问路、看病、购物退换、交朋友；每个场景有角色设定、开场白和推荐表达。
- **流式打字效果**、停止生成、出错重试；按词汇量测试结果自动调整难度。
- **实时纠错卡片**：语法纠错、更地道的说法、重点词汇（AI 按约定格式输出，前端解析渲染）。
- **语音输入**：说英语自动转文字（复用口语评测的语音识别），确认后发送；AI 回复可朗读。
- **对话总结**：结束后生成总体评价、得分、做得好的地方、错误回顾、推荐词汇，一键加入生词本。
- **历史对话**：本机保存最近 100 个会话，可继续聊或回看总结。
- **三种后端**：云端 API（DeepSeek / 通义千问 / 智谱 / 硅基流动 / OpenAI 等 OpenAI 兼容接口）、本地 Ollama、本地 llama.cpp。

### 4.1 账号体系（邮箱登录 / 注册）
- `AuthRepository` 统一接口，默认 Supabase 实现；预留微信、Apple 登录扩展位。
- 登录、注册（含邮箱确认流程）、忘记密码、退出登录，错误信息全部中文化。
- **未配置云端时为本地模式**：所有学习功能照常使用，账号入口提示「云端服务未配置」。

### 5. 阅读
- **分级阅读**（初级 / 中级 / 高级）、**经典名著节选**（公版：傲慢与偏见、爱丽丝梦游仙境、福尔摩斯）、**每日时文**（静态示例）。
- 舒适排版（限宽、1.7 倍行高）、**字号调节**、**仅英文 / 双语对照**切换。
- **点词查义**：点击任意单词弹出释义卡（自动词形还原），可发音、加入生词本、查看详情。
- **边读边听**：TTS 逐段朗读并高亮当前段落；每段可进入句子跟读；读完打卡计入成就。

### 6. 词库体系
- 内置 **14 本词书**：小学（人教 PEP 三~六年级）、初中、高中、四级、六级、考研、雅思、托福、SAT、GRE、新概念 1~4。225 个精选词（emoji 配图、联想记忆）+ [CozyLingo Open](https://github.com/litchixx-ob/cozylingo-open) 词库（每词原创插画、记忆法、英美音标、例句，CC BY 4.0）。
- 插画约 550 MB，不打进安装包：首次看到时从 jsDelivr（固定提交，失败回退 fastly / GitHub raw）下载并缓存到本机，之后离线可看；没网时显示 emoji 回退图。数据由 `python3 tool/build_cozylingo.py <words.json>` 生成到 `assets/data/cozylingo/`。
- **生词本**（固定存在）+ **自建词书** + **导入词表**（每行一词，支持空格 / 逗号 / 竖线 / Tab 分隔，内置词自动补全音标例句配图）。
- 词库为本地 JSON，进度存储于 Hive，**完全离线**。

### 7. 其他
- **词汇量测试**：7 个难度层 × 3 题，按层正确率 × 区间宽度估算词汇量，并推荐最适合的词书。
- **成就系统**：12 枚勋章（初出茅庐、斩词如麻、一周坚持、口语达人、书虫……），显示解锁进度。
- **设置**：发音偏好、朗读语速、自动发音、每日目标、学习提醒（时间设置）、浅色 / 深色 / 跟随系统、账号、云同步、AI 模型配置、清空学习记录。
- **数据导出 / 导入**：全部学习数据导出为 JSON（手机弹出分享面板，网页版直接下载），导入时逐条比较修改时间合并，较新的保留。
- **云同步冲突**：自动按「最后修改为准」处理，并保留被覆盖的版本；在「云同步」页可改用另一版本，生词本可合并两版单词。
- **平板适配**：宽度 ≥ 720 时切换为左侧导航栏，背单词 / 检验 / 单词详情 / 统计 / 口语均为左右分栏布局，横竖屏自适应。

---

## 技术架构

| 领域 | 选型 | 说明 |
|------|------|------|
| 框架 | Flutter 3.35+ / Dart 3.6+ | iOS + Android + 平板 |
| 状态管理 | flutter_riverpod 3 | `Notifier` + 派生 `Provider`，无代码生成 |
| 路由 | go_router | `StatefulShellRoute` 保留 Tab 状态，沉浸式页面全屏覆盖 |
| 存储 | Hive | 纯 Dart、零原生依赖、无需代码生成；模型层 JSON 化，可平滑迁移 Isar / SQLite |
| 发音 | just_audio + flutter_tts | 在线真人音频优先，离线 TTS 兜底 |
| 口语 | speech_to_text + sherpa_onnx（离线）+ record + permission_handler | 真实识别 + 本地对齐评分；无网络降级为设备端离线识别 |
| 网络 | connectivity_plus | 网络状态监听，驱动离线降级（及后续同步） |
| 账号 / 同步 | supabase_flutter | 邮箱登录 / 注册、增量同步；`--dart-define` 注入配置，未配置时本地模式 |
| AI | http + flutter_secure_storage | OpenAI 兼容 SSE 流式；统一超时与重试（`core/network/http_policy.dart`）；Key 安全存储 |

```
lib/
├── main.dart                     # 入口：打开 Hive、加载内置内容、注入 Provider
├── app.dart                      # MaterialApp.router + 主题
├── core/                         # 公共层（无业务页面）
│   ├── models/                   # Word / WordBook / UserProgress / ReviewPlan / DailyRecord / Article / AppSettings
│   ├── services/
│   │   ├── srs_engine.dart       # ★ FSRS 复习排期 + 旧进度迁移（纯函数，可单测）
│   │   ├── phonics_service.dart  # ★ 自然拼读音节拆分 + 规则标注
│   │   ├── audio_service.dart    # 真人发音 / TTS / 顺序朗读
│   │   └── reminder_service.dart # 学习提醒接口（默认空实现）
│   ├── repositories/             # 内置词书 / 文章 / 音标加载与查词
│   ├── storage/local_store.dart  # Hive 封装
│   ├── config/app_config.dart    # 编译期配置（Supabase 地址 / key，不硬编码）
│   ├── network/                  # 网络状态监听
│   ├── providers.dart            # 全局状态：设置、词书、进度、记录、今日计划、统计、成就
│   ├── router/ theme/ utils/ widgets/
└── features/                     # 按功能划分
    ├── home/                     # 首页：今日计划 + 快速入口 + 本周打卡
    ├── learn/                    # ★ 图背单词会话（learn_session.dart 为核心业务）
    ├── wordbook/                 # 词书列表 / 详情 / 新建 / 导入
    ├── word_detail/              # 单词详情 + 跟读
    ├── phonics/                  # 音标卡片 + 拼读拆解
    ├── speaking/                 # 口语跟读素材页
    ├── speech_evaluation/        # ★ 语音识别与口语评测
    │   ├── domain/               #   评分模型、TextScorer 对齐评分算法
    │   ├── data/                 #   SpeechRecognizer、SpeechEvaluationService、测评记录仓库
    │   └── presentation/         #   评测状态机、跟读面板（波形 / 评分卡 / 错误态）、测评记录页
    ├── auth/                     # 账号：AuthRepository（Supabase / 本地模式）、登录注册页、账号页
    ├── sync/                     # ★ 云同步：SyncEngine（增量 + 冲突）、SyncRemote（Supabase）、SyncController（触发时机）、同步页
    ├── ai_chat/                  # ★ AI 对话：AIProvider 抽象 + Api / Ollama / LlamaCpp 三种实现、场景、外教 Prompt、总结、历史、配置页
    ├── reading/                  # 阅读列表 + 文章页
    ├── stats/                    # 我的 + 学习数据 & 成就
    ├── vocab_test/               # 词汇量测试
    ├── settings/                 # 设置
    └── shell/                    # 底部导航 / 平板侧边导航
assets/data/                      # 词书 JSON、文章 JSON、音标卡片 JSON
tool/                             # 数据源与生成脚本
test/                             # 单元测试 + 端到端冒烟测试 + 截图生成
```

### 核心业务流程：一次背单词会话

```
今日计划(新词) ─► 分组(5 词) ─► 浏览：图片优先 → 揭晓 → 认识 / 不认识 / 斩
                                   │
                                   ▼
                     检验：五种题型轮换（每词一题）
                     ├─ 答对 ─► 写入进度（一次过 stage 1，出过错 stage 0）
                     └─ 答错 ─► 回看单词卡 → 换题型排到队尾
                                   │
                     本组完成 ─► 下一组 … ─► 总结（学会 / 斩掉 / 正确率）
```

---

## 开发进度

| 阶段 | 内容 | 状态 |
|------|------|------|
| 1 | 项目骨架、核心数据模型、9 本示例词书 + 15 篇文章 + 音标卡片 | ✅ |
| 2 | 图背单词完整流程（浏览 / 斩 / 五种检验 / 答错回看 / 总结） | ✅ |
| 3 | 艾宾浩斯复习系统、今日计划、首页 | ✅ |
| 4 | 阅读（分级 / 名著 / 时文、点词查义、边读边听）+ 口语跟读测评 | ✅ |
| 5 | 设置、数据统计、成就、词汇量测试、平板适配 | ✅ |
| 6 | 测试：13 个单元测试 + 6 个端到端测试（手机 / 平板全页面渲染、五种题型 UI 作答） | ✅ |
| 7 | 扩展第一阶段：真实语音识别与口语评测（含离线降级、测评记录）+ 邮箱账号体系 | ✅ |
| 8 | 扩展第二阶段：云端同步 + 同步状态 UI；AI 对话（AIProvider 抽象 + 云端 API 流式） | ✅ |
| 9 | 扩展第三阶段：Ollama / llama.cpp、AI 场景对话（语音输入 / 总结 / 历史）、冲突手动处理、JSON 导出导入 | ✅ |

---

## 后续可扩展方向

1. **音素级发音评测**：实现 `SpeechEvaluationService` 接入讯飞 ISE / Azure Pronunciation Assessment / 腾讯 SOE，获得音素级得分与纠音建议。
2. **系统学习提醒**：实现 `ReminderService`（`flutter_local_notifications` + `timezone`）每日定时推送，UI 已就绪。
3. **离线插画包**：可提供「一键下载某本词书全部插画」以便完全离线。
4. **云端同步**：已完成增量同步与冲突处理；后续可加实时订阅（Supabase Realtime）、AI 对话历史上云。
5. **个性化记忆参数**：已切换到 FSRS，下一步可用个人复习记录优化 FSRS 参数。
6. **AI 能力**：AI 对话陪练已完成；后续可做 AI 生成例句与联想记忆、按生词自动生成分级短文、作文批改，以及在手机上直接运行小模型（llama.cpp 移动端绑定）。
7. **内容运营**：每日时文接入 RSS / 后台；名著扩展为整书阅读与进度书签。
8. **更多学习形式**：词根词缀树、单词 PK、听力精听、错题本。

---

## 致谢与第三方内容

- 离线语音识别（v1.8.0 起默认）：**TinyASR — tinyasr authors（Telegram Messenger / dkaraush），Apache-2.0**。源码 https://github.com/dkaraush/tinyasr 锁定 commit `c2e03f2`（C API 10），模型 https://huggingface.co/TelegramMessenger/TinyASR 锁定 revision `0b8ad96`（en-ru-uk v10）；两者在该版本的 LICENSE 均为 Apache-2.0（上游 2026-12-29 由 GPL-3.0 改为 Apache-2.0），上游无 NOTICE 文件。模型主要用 YODAS v3（CC BY 3.0）训练，语音活动检测为 Silero VAD（MIT，Copyright (c) 2020-present Silero Team）。原生库由 CI 从源码编译（tool/build_tinyasr_android.sh，仅增加 cdylib），模型首次使用时下载。许可全文与核实链接见 `THIRD_PARTY_LICENSES/tinyasr-LICENSE`、`THIRD_PARTY_LICENSES/tinyasr-NOTICE.md`、`THIRD_PARTY_LICENSES/silero-vad-LICENSE`，App 内「开源许可」页同步列出。
- 词库扩展与单词插画：**CozyLingo Open contributors — CC BY 4.0**（https://github.com/litchixx-ob/cozylingo-open ，许可 https://creativecommons.org/licenses/by/4.0/ ）。斩言对其做了修改：重排释义格式、用斩言词典替换部分音标、按 libs / tags 重新分组词书；插画未修改，由 AI 生成，仅作词义示意。
- 其中词头、音标、释义、例句源自 [kylebing/english-vocabulary](https://github.com/kylebing/english-vocabulary)：BSD-3-Clause，Copyright (c) 2022-2026 KyleBing，许可全文见 `THIRD_PARTY_LICENSES/`。
- 小学词书来自 kylebing/english-vocabulary 人教小学三~六年级（BSD-3-Clause）；新概念 1~4 词书只参考 qwerty-learner 词表的词头与顺序，释义/音标来自 CozyLingo Open 与 ECDICT，由 `python3 tool/build_extra_books.py <src>` 生成到 `assets/data/extra/`。
- 离线词典：ECDICT（MIT）、ipa-dict（MIT）、CMUdict。

## 许可

代码以 MIT 协议开源。内置名著节选均为公有领域作品；其余示例文章、例句与联想记忆为原创示例内容。
