/// 拍照识别：拍照或从相册选图，本地识别图中的中英文，然后
/// - 点读：点英文单词查释义（可发音、加生词本），每段可朗读（英文按设置的美音/英音，中文用系统中文语音）；
/// - 翻译：英译中 / 中译英，ML Kit 离线翻译，不可用时用 AI 助手；
/// - 跟读：英文段落按句进入影子跟读；
/// - 识别有误可手动改字，也可复制、AI 讲解。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/providers.dart';
import '../../core/services/audio_service.dart';
import '../../core/widgets/common.dart';
import '../ai_assist/ai_assist.dart';
import '../ai_assist/ai_assist_sheet.dart';
import '../ai_chat/data/models/chat_message.dart';
import '../dictionary/word_result_view.dart';
import '../speech_evaluation/presentation/widgets/shadow_panel.dart';
import 'data/photo_services.dart';
import 'data/photo_text.dart';

class PhotoReadPage extends ConsumerStatefulWidget {
  const PhotoReadPage({super.key});

  @override
  ConsumerState<PhotoReadPage> createState() => _PhotoReadPageState();
}

class _Item {
  _Item(this.block);
  PhotoBlock block;
  String? translation;
  bool translating = false;
}

class _PhotoReadPageState extends ConsumerState<PhotoReadPage> {
  final _ocr = PhotoOcr();
  final _translator = PhotoTranslator();
  final _recognizers = <TapGestureRecognizer>[];
  late final AudioService _audio;

  String? _imagePath;
  bool _busy = false;
  String? _error;
  List<_Item> _items = [];
  int _speaking = -1;

  @override
  void initState() {
    super.initState();
    _audio = ref.read(audioServiceProvider);
    ref.read(dictionaryProvider).ensureLoaded();
  }

  @override
  void dispose() {
    _audio.stop();
    for (final r in _recognizers) {
      r.dispose();
    }
    _ocr.close();
    _translator.close();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 2400, maxHeight: 2400, imageQuality: 92);
      if (f == null) return;
      setState(() {
        _imagePath = f.path;
        _busy = true;
        _error = null;
        _items = [];
      });
      final blocks = await _ocr.recognize(f.path);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _items = [for (final b in blocks) _Item(b)];
        if (blocks.isEmpty) _error = '没有识别到文字。换个角度、拍近一点、光线亮一些再试试。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = source == ImageSource.camera ? '打不开相机或识别失败：$e' : '识别失败：$e';
      });
    }
  }

  Future<void> _speak(int i) async {
    if (_speaking == i) {
      await _audio.stop();
      setState(() => _speaking = -1);
      return;
    }
    setState(() => _speaking = i);
    final b = _items[i].block;
    final s = ref.read(settingsProvider);
    if (b.isChinese) {
      await _audio.speakChinese(b.text);
    } else {
      await _audio.speakText(b.text, s.accent, rate: s.speechRate);
    }
    if (mounted && _speaking == i) setState(() => _speaking = -1);
  }

  /// 翻译模型没下载时先问一次。
  Future<bool> _ensureModel() async {
    if (await _translator.ready()) return true;
    if (!mounted) return false;
    final hasAi = ref.read(aiAssistProvider) != null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('下载离线翻译'),
        content: Text('首次翻译需要下载英文和中文翻译模型（共约 60 MB），之后不联网也能翻译。'
            '${hasAi ? '\n也可以不下载，直接用 AI 助手翻译。' : ''}'),
        actions: [
          if (hasAi) TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('用 AI 翻译')),
          if (!hasAi) TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('下载')),
        ],
      ),
    );
    if (ok != true) return false;
    if (!mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('正在下载翻译模型…'), duration: Duration(seconds: 30)));
    try {
      await _translator.download();
      messenger.hideCurrentSnackBar();
      return true;
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(hasAi ? '模型下载失败，改用 AI 助手翻译' : '模型下载失败，请检查网络后重试')));
      return false;
    }
  }

  Future<void> _translate(List<int> indexes) async {
    final todo = [for (final i in indexes) if (_items[i].translation == null && !_items[i].translating) i];
    if (todo.isEmpty) return;
    final offline = await _ensureModel();
    final ai = ref.read(aiAssistProvider);
    if (!offline && ai == null) return;
    for (final i in todo) {
      if (!mounted) return;
      setState(() => _items[i].translating = true);
      final b = _items[i].block;
      String? out;
      try {
        if (offline) {
          out = await _translator.translate(b.text, fromChinese: b.isChinese);
        } else {
          out = AssistPrompts.clean(await ai!.chat([
            ChatMessage.system(b.isChinese
                ? '把用户给的中文翻译成自然地道的英文。只输出译文。'
                : '把用户给的英文翻译成通顺的简体中文。只输出译文。'),
            ChatMessage.user(b.text),
          ])).trim();
        }
      } catch (_) {
        out = null;
      }
      if (!mounted) return;
      setState(() {
        _items[i].translating = false;
        _items[i].translation = out;
      });
      if (out == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('翻译失败，请重试')));
        return;
      }
    }
  }

  Future<void> _edit(int i) async {
    final c = TextEditingController(text: _items[i].block.text);
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改识别结果'),
        content: TextField(controller: c, maxLines: 8, minLines: 3, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('保存')),
        ],
      ),
    );
    c.dispose();
    if (t == null || t.isEmpty || !mounted) return;
    setState(() => _items[i] = _Item(PhotoBlock(t)));
  }

  void _shadow(PhotoBlock b) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => SentenceShadowSheet(sentences: b.sentences),
      );

  TextSpan _tappable(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    final re = RegExp(r"[A-Za-z][A-Za-z'\-]*");
    var last = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      final token = m.group(0)!;
      final r = TapGestureRecognizer()..onTap = () => showWordLookupSheet(context, ref, token, speak: true);
      _recognizers.add(r);
      spans.add(TextSpan(text: token, recognizer: r));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final theme = Theme.of(context);
    final fontSize = ref.watch(settingsProvider).readingFontSize;
    final textStyle = TextStyle(fontSize: fontSize, height: 1.6, color: theme.colorScheme.onSurface);

    if (!photoReadSupported) {
      return Scaffold(
        appBar: AppBar(title: const Text('拍照识别')),
        body: const EmptyState(emoji: '📷', title: '拍照识别需要在手机 App 里使用', subtitle: '网页版暂不支持'),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('拍照识别'),
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              tooltip: '全部复制',
              icon: const Icon(Icons.copy_all_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _items.map((e) => e.block.text).join('\n\n')));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制全部文字')));
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded),
                label: const Text('拍照'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('相册上传'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (_imagePath == null && !_busy)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Text(
                '拍课本、试卷、菜单、路牌都行。\n识别在手机上完成，中英文都认。\n识别后点单词查释义，每段可以朗读、翻译、跟读。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline, height: 1.8),
              ),
            ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Column(children: [CircularProgressIndicator(), SizedBox(height: 12), Text('正在识别文字…')]),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (_items.isNotEmpty) ...[
            Row(children: [
              Text('识别到 ${_items.length} 段', style: theme.textTheme.titleSmall),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _translate([for (var i = 0; i < _items.length; i++) i]),
                icon: const Icon(Icons.translate_rounded, size: 18),
                label: const Text('全部翻译'),
              ),
            ]),
            for (var i = 0; i < _items.length; i++) _blockCard(i, textStyle, theme),
          ],
        ],
      ),
    );
  }

  Widget _blockCard(int i, TextStyle textStyle, ThemeData theme) {
    final it = _items[i];
    final b = it.block;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: b.isChinese
                  ? SelectableText(b.text, style: textStyle)
                  : Text.rich(_tappable(b.text, textStyle)),
            ),
            if (it.translating)
              const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
            if (it.translation != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: SelectableText(
                  it.translation!,
                  style: textStyle.copyWith(fontSize: textStyle.fontSize! - 3, color: theme.colorScheme.outline),
                ),
              ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: _speaking == i ? '停止' : '朗读',
                  icon: Icon(_speaking == i ? Icons.stop_circle_rounded : Icons.volume_up_rounded, size: 20),
                  onPressed: () => _speak(i),
                ),
                IconButton(
                  tooltip: b.isChinese ? '译成英文' : '译成中文',
                  icon: const Icon(Icons.translate_rounded, size: 20),
                  onPressed: it.translation != null
                      ? () => setState(() => it.translation = null)
                      : () => _translate([i]),
                ),
                if (!b.isChinese)
                  IconButton(
                    tooltip: '跟读',
                    icon: const Icon(Icons.mic_rounded, size: 20),
                    onPressed: () => _shadow(b),
                  ),
                IconButton(
                  tooltip: '复制',
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: b.text));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制')));
                  },
                ),
                IconButton(
                  tooltip: '改字',
                  icon: const Icon(Icons.edit_rounded, size: 20),
                  onPressed: () => _edit(i),
                ),
                if (!b.isChinese)
                  AiAssistButton(
                    label: 'AI 讲解',
                    title: 'AI 讲解',
                    compact: true,
                    messages: () => AssistPrompts.explainSentences(b.text),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
