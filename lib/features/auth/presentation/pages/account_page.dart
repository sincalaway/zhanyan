/// 账号页：显示当前账号、邮箱确认状态、退出登录。未登录时引导去登录。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/common.dart';
import '../../auth_providers.dart';
import '../../domain/app_user.dart';
import '../../../sync/presentation/widgets/sync_status_chip.dart';
import '../../../sync/sync_controller.dart';

class AccountPage extends ConsumerWidget {
  const AccountPage({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('退出后本机的学习数据仍会保留，重新登录即可继续同步。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('退出')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (context.mounted) context.pop();
    } on AuthFailure catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('账号')),
      body: ContentConstraint(
        maxWidth: 560,
        child: user == null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.account_circle_outlined, size: 64, color: theme.colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('尚未登录'),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => context.push('/login'), child: const Text('登录 / 注册')),
                ]),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(child: Text(user.displayName.characters.first.toUpperCase())),
                      title: Text(user.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(user.email),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(children: [
                      ListTile(
                        leading: Icon(user.emailConfirmed ? Icons.verified_outlined : Icons.mark_email_unread_outlined),
                        title: const Text('邮箱状态'),
                        trailing: Text(user.emailConfirmed ? '已确认' : '待确认'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.sync_rounded),
                        title: const Text('云同步'),
                        subtitle: Align(
                          alignment: Alignment.centerLeft,
                          child: SyncStatusChip(state: ref.watch(syncControllerProvider)),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push('/sync'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton.icon(
                    onPressed: () => _signOut(context, ref),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('退出登录'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
