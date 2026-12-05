/// 词书相关对话框：新建词书、导入词表。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// 新建词书，返回新词书 id（取消返回 null）。
Future<String?> showCreateBookDialog(BuildContext context, WidgetRef ref) async {
  final name = TextEditingController();
  final desc = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('新建词书'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: name, autofocus: true, decoration: const InputDecoration(hintText: '词书名称，如「雅思写作高频」')),
          const SizedBox(height: 12),
          TextField(controller: desc, decoration: const InputDecoration(hintText: '描述（可选）')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('创建')),
      ],
    ),
  );
  if (ok != true || name.text.trim().isEmpty) return null;
  return ref.read(booksProvider.notifier).createBook(name.text.trim(), description: desc.text.trim());
}

/// 导入词表到指定词书，返回导入数量。
Future<int> showImportDialog(BuildContext context, WidgetRef ref, String bookId) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('导入词表'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('每行一个单词，可附带释义，支持空格 / 逗号 / 竖线 / Tab 分隔。'
                '内置词库收录的单词会自动补全音标、例句与配图。'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 10,
              minLines: 6,
              decoration: const InputDecoration(hintText: 'abandon 放弃\nconsume, 消耗\nwisdom|n. 智慧\nglacier'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入')),
      ],
    ),
  );
  if (ok != true) return 0;
  return ref.read(booksProvider.notifier).importText(bookId, ctrl.text);
}
