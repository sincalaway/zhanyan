/// 主框架：手机竖屏用底部导航栏，平板 / 横屏（宽度 ≥ 720）用左侧导航栏。
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _items = [
    (Icons.today_outlined, Icons.today_rounded, '今日'),
    (Icons.menu_book_outlined, Icons.menu_book_rounded, '词书'),
    (Icons.auto_stories_outlined, Icons.auto_stories_rounded, '阅读'),
    (Icons.person_outline_rounded, Icons.person_rounded, '我的'),
  ];

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    if (isWide(context)) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              labelType: NavigationRailLabelType.all,
              leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Column(
                  children: [
                    AppLogo(size: 44),
                    SizedBox(height: 6),
                    Text('斩言',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.primary)),
                  ],
                ),
              ),
              destinations: [
                for (final it in _items)
                  NavigationRailDestination(
                    icon: Icon(it.$1),
                    selectedIcon: Icon(it.$2),
                    label: Text(it.$3),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: shell),
          ],
        ),
      );
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: _go,
        destinations: [
          for (final it in _items)
            NavigationDestination(icon: Icon(it.$1), selectedIcon: Icon(it.$2), label: it.$3),
        ],
      ),
    );
  }
}
