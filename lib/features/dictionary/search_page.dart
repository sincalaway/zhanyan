/// 查词页：输入任意英文单词，离线查音标 / 释义，英美双发音。
///
/// - 输入时实时前缀联想（离线词典 2.7 万词，变形词如 went 会把原形 go 排在最前）；
/// - 回车或点击联想项显示完整结果（[WordResultView]）；
/// - 宽屏（平板横屏 / 桌面）左右分栏：左侧联想列表，右侧结果。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/word.dart';
import '../../core/providers.dart';
import '../../core/services/dictionary_service.dart';
import '../../core/widgets/common.dart';
import 'word_result_view.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initial});
  final String? initial;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<DictEntry> _suggestions = const [];
  String? _query;
  ({Word? word, DictEntry? entry})? _result;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // 进入页面就开始加载词典，减少首次输入的等待
    ref.read(dictionaryProvider).ensureLoaded();
    final init = widget.initial;
    if (init != null && init.isNotEmpty) {
      _ctrl.text = init;
      WidgetsBinding.instance.addPostFrameCallback((_) => _submit(init));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      final list = await ref.read(dictionaryProvider).suggest(v);
      if (mounted && _ctrl.text == v) setState(() => _suggestions = list);
    });
    if (v.trim().isEmpty) setState(() => _result = null);
  }

  Future<void> _submit(String q) async {
    final text = q.trim();
    if (text.isEmpty) return;
    setState(() {
      _loading = true;
      _query = text;
    });
    final r = await ref.read(resolveWordProvider)(text);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _result = r;
    });
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 840;

    final field = TextField(
      controller: _ctrl,
      focusNode: _focus,
      autofocus: widget.initial == null,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      onChanged: _onChanged,
      onSubmitted: _submit,
      decoration: InputDecoration(
        hintText: '输入英文单词，如 apple / went / beautiful',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _ctrl.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _ctrl.clear();
                  setState(() {
                    _suggestions = const [];
                    _result = null;
                  });
                  _focus.requestFocus();
                },
              ),
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );

    final list = ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _suggestions.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (_, i) {
        final e = _suggestions[i];
        return ListTile(
          title: Row(children: [
            Text(e.word, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (e.phoneticLabel.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(e.phoneticLabel,
                    overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.colorScheme.outline, fontSize: 13)),
              ),
            ],
          ]),
          subtitle: Text(e.shortMeaning, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: SpeakButton(text: e.word, size: 20),
          onTap: () {
            _ctrl.text = e.word;
            _submit(e.word);
          },
        );
      },
    );

    Widget resultPane() {
      if (_loading) return const Center(child: CircularProgressIndicator());
      final r = _result;
      if (r == null) {
        return const EmptyState(emoji: '🔎', title: '查任意单词', subtitle: '离线词典收录 2.7 万词，支持词形还原\n英音 / 美音真人发音，离线时自动用系统语音');
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: WordResultView(key: ValueKey(_query), query: _query!, word: r.word, entry: r.entry),
      );
    }

    final showList = _suggestions.isNotEmpty && (_result == null || _focus.hasFocus);

    return Scaffold(
      appBar: AppBar(title: const Text('查单词')),
      body: SafeArea(
        child: ContentConstraint(
          maxWidth: 1100,
          child: Column(
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: field),
              Expanded(
                child: wide
                    ? Row(children: [
                        SizedBox(width: 360, child: list),
                        const VerticalDivider(width: 1),
                        Expanded(child: resultPane()),
                      ])
                    : (showList ? list : resultPane()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
