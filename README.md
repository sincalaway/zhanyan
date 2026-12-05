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

## 离线词典与发音

- 查词页 / 阅读点词使用离线词典 `assets/data/dict.tsv`：约 2.7 万词 + 2.7 万词形映射（built → build），
  释义裁剪自 [ECDICT](https://github.com/skywind3000/ECDICT)（MIT），英 / 美音标来自 [ipa-dict](https://github.com/open-dict-data/ipa-dict)（MIT）并经 `tool/ipa_norm.py` 规范为国内词典常见写法，由 `tool/build_dict.py` 生成。
- 英音 / 美音双发音：联网时为有道词典真人发音，预加载 + 播放器池，连续点击不同单词也能即点即播；离线回退系统 TTS。
- Logo 源图 `assets/brand/icon_512.webp`，`python3 tool/build_icons.py` 一键生成 Android / iOS / Web 全套图标与启动图。

## 功能一览

### 1. 图背单词（百词斩灵魂）
- **一词一图**：每个词配插画（离线 emoji 插画 + 按词取色渐变背景；支持 `imageUrl` 网络图，失败自动回退）。
- **图片优先**：先看图 + 例句译文联想，**点击才揭晓**单词、音标、释义、例句、联想记忆、自然拼读拆解。
- **手势友好**：每组 5 词，左右滑动切换；「不认识 / 认识 / **斩**」（斩 = 太简单，直接掌握，不再复习）。
- **五种检验模式自动轮换**：看图选义、听音选义、拼写（可提示字母）、例句填空、看义选图。
- **答错即回看**：立刻弹出单词卡，题目换一种模式排到队尾，直到答对。
- **真人发音**：有网时播放有道真人发音，离线自动回退系统 TTS；美音 / 英音一键切换。

### 2. 科学记忆系统
- 基于**艾宾浩斯遗忘曲线**的 9 级间隔：5 分钟 → 1 → 2 → 4 → 7 → 15 → 30 → 60 → 120 天（见 `core/services/srs_engine.dart`）。
- 答对升级、答错回退 2 级并记遗忘次数；天级复习统一安排在当天凌晨 4 点到期。
- **今日计划** = 当前词书未学新词（按每日目标）+ 所有到期复习词，首页实时刷新。
- 单词状态：**新词 / 学习中 / 熟悉 / 掌握**；词书内可按状态筛选。
- 可视化：本周打卡条、月度打卡日历、连续 / 最长连续天数、掌握率、近 14 天学习量柱状图。

### 3. 自然拼读 + 发音体系
- **音标卡片**：长元音、短元音、双元音、辅音清浊对等核心音标，含发音要领、常见字母组合、可点读示例词。
- **拼读拆解**：任意单词 → 音节着色 + 规则标注（魔术 e、元音组合、r 控制元音、辅音组合、开 / 闭音节、常见后缀），点击音节单独听读。
- 美音 / 英音音标与发音全局切换。

### 4. 无限次口语测评（影子跟读）
- 单词、例句、文章句子都能跟读，**不限次数**。
- 系统语音识别（`speech_to_text`）→ 本地评分算法：词级 LCS 对齐 + 编辑距离相似度，输出总分 / 准确度 / 流利度 / 完整度。
- **高亮薄弱处**：句子按单词、单词按音节着色（红 < 70 ≤ 黄 < 85 ≤ 绿）。
- 设备不支持识别时自动进入**模拟评分**，同样可练习。评测接口 `PronunciationAssessor` 已预留，可直接接入云端引擎。

### 5. 阅读
- **分级阅读**（初级 / 中级 / 高级）、**经典名著节选**（公版：傲慢与偏见、爱丽丝梦游仙境、福尔摩斯）、**每日时文**（静态示例）。
- 舒适排版（限宽、1.7 倍行高）、**字号调节**、**仅英文 / 双语对照**切换。
- **点词查义**：点击任意单词弹出释义卡（自动词形还原），可发音、加入生词本、查看详情。
- **边读边听**：TTS 逐段朗读并高亮当前段落；每段可进入句子跟读；读完打卡计入成就。

### 6. 词库体系
- 内置 **9 本示例词书**：小学、初中、高中、四级、六级、考研、雅思、托福、新概念 1（共 225 个精选词，每词含美/英音标、释义、例句、配图、联想记忆）。
- **生词本**（固定存在）+ **自建词书** + **导入词表**（每行一词，支持空格 / 逗号 / 竖线 / Tab 分隔，内置词自动补全音标例句配图）。
- 词库为本地 JSON，进度存储于 Hive，**完全离线**。

### 7. 其他
- **词汇量测试**：7 个难度层 × 3 题，按层正确率 × 区间宽度估算词汇量，并推荐最适合的词书。
- **成就系统**：12 枚勋章（初出茅庐、斩词如麻、一周坚持、口语达人、书虫……），显示解锁进度。
- **设置**：发音偏好、朗读语速、自动发音、每日目标、学习提醒（时间设置）、浅色 / 深色 / 跟随系统、清空学习记录。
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
| 口语 | speech_to_text | 真实识别 + 本地评分；失败回退模拟评分 |

```
lib/
├── main.dart                     # 入口：打开 Hive、加载内置内容、注入 Provider
├── app.dart                      # MaterialApp.router + 主题
├── core/                         # 公共层（无业务页面）
│   ├── models/                   # Word / WordBook / UserProgress / ReviewPlan / DailyRecord / Article / AppSettings
│   ├── services/
│   │   ├── srs_engine.dart       # ★ 艾宾浩斯间隔复习算法（纯函数，可单测）
│   │   ├── phonics_service.dart  # ★ 自然拼读音节拆分 + 规则标注
│   │   ├── speech_service.dart   # ★ 语音采集 + 发音评测接口与本地实现
│   │   ├── audio_service.dart    # 真人发音 / TTS / 顺序朗读
│   │   └── reminder_service.dart # 学习提醒接口（默认空实现）
│   ├── repositories/             # 内置词书 / 文章 / 音标加载与查词
│   ├── storage/local_store.dart  # Hive 封装
│   ├── providers.dart            # 全局状态：设置、词书、进度、记录、今日计划、统计、成就
│   ├── router/ theme/ utils/ widgets/
└── features/                     # 按功能划分
    ├── home/                     # 首页：今日计划 + 快速入口 + 本周打卡
    ├── learn/                    # ★ 图背单词会话（learn_session.dart 为核心业务）
    ├── wordbook/                 # 词书列表 / 详情 / 新建 / 导入
    ├── word_detail/              # 单词详情 + 跟读
    ├── phonics/                  # 音标卡片 + 拼读拆解
    ├── speaking/                 # 口语跟读页 + 可复用跟读面板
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

---

## 后续可扩展方向

1. **真实发音评测**：实现 `PronunciationAssessor` 接入讯飞 ISE / Azure Pronunciation Assessment / 腾讯 SOE，获得音素级得分与纠音建议。
2. **系统学习提醒**：实现 `ReminderService`（`flutter_local_notifications` + `timezone`）每日定时推送，UI 已就绪。
3. **完整词库**：用同样的 JSON 结构导入完整考纲词表（数千至上万词），配合按需加载与索引；配图可接入插画 CDN（`Word.imageUrl`）。
4. **云端同步**：进度 / 记录 / 自建词书已是 JSON，可接 Supabase / Firebase 做多端同步与账号体系。
5. **更强的记忆算法**：`SrsEngine` 为纯函数，可替换为 SM-2 / FSRS，并用个人作答数据拟合遗忘曲线。
6. **AI 能力**：AI 对话陪练、AI 生成例句与联想记忆、按生词自动生成分级短文、作文批改。
7. **内容运营**：每日时文接入 RSS / 后台；名著扩展为整书阅读与进度书签。
8. **更多学习形式**：词根词缀树、单词 PK、听力精听、错题本。

---

## 许可

代码以 MIT 协议开源。内置名著节选均为公有领域作品；其余示例文章、例句与联想记忆为原创示例内容。
