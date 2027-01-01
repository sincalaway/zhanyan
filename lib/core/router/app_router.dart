/// 路由表（go_router）。
///
/// - 四个主 Tab（首页 / 词书 / 阅读 / 我的）使用 StatefulShellRoute，切换时保留各自状态；
/// - 背单词、复习、文章、口语等沉浸式页面为全屏路由，覆盖在 Tab 之上。
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/photo_read/photo_read_page.dart';
import '../../features/ai_chat/presentation/pages/ai_chat_home_page.dart';
import '../../features/ai_chat/presentation/pages/ai_chat_page.dart';
import '../../features/ai_chat/presentation/pages/chat_history_page.dart';
import '../../features/ai_assist/ai_assist_settings_page.dart';
import '../../features/ai_chat/presentation/pages/ai_settings_page.dart';
import '../../features/auth/presentation/pages/account_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/dictionary/search_page.dart';
import '../../features/home/home_page.dart';
import '../../features/learn/learn_page.dart';
import '../../features/learn/learn_session.dart';
import '../../features/phonics/phonics_page.dart';
import '../../features/reading/article_page.dart';
import '../../features/reading/reading_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/shell/main_shell.dart';
import '../../features/speaking/speaking_page.dart';
import '../../features/speech_evaluation/presentation/pages/speech_history_page.dart';
import '../../features/stats/me_page.dart';
import '../../features/stats/stats_page.dart';
import '../../features/settings/cloud_config_page.dart';
import '../../features/speech_evaluation/presentation/pages/asr_settings_page.dart';
import '../../features/sync/presentation/pages/sync_page.dart';
import '../../features/vocab_test/vocab_test_page.dart';
import '../../features/word_audio/word_audio_page.dart';
import '../../features/word_detail/word_detail_page.dart';
import '../../features/wordbook/wordbook_detail_page.dart';
import '../../features/wordbook/wordbook_list_page.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => MainShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomePage())]),
        StatefulShellBranch(
            routes: [GoRoute(path: '/books', builder: (_, __) => const WordBookListPage())]),
        StatefulShellBranch(
            routes: [GoRoute(path: '/reading', builder: (_, __) => const ReadingPage())]),
        StatefulShellBranch(routes: [GoRoute(path: '/me', builder: (_, __) => const MePage())]),
      ],
    ),
    GoRoute(
      path: '/learn',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const LearnPage(type: SessionType.learn),
    ),
    GoRoute(
      path: '/review',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const LearnPage(type: SessionType.review),
    ),
    GoRoute(
      path: '/book/:id',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => WordBookDetailPage(bookId: s.pathParameters['id']!),
    ),
    GoRoute(
      path: '/word/:id',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => WordDetailPage(wordId: s.pathParameters['id']!),
    ),
    GoRoute(
      path: '/article/:id',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => ArticlePage(articleId: s.pathParameters['id']!),
    ),
    GoRoute(
      path: '/search',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => SearchPage(initial: s.uri.queryParameters['q']),
    ),
    GoRoute(
      path: '/speaking',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const SpeakingPage(),
    ),
    GoRoute(
      path: '/phonics',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const PhonicsPage(),
    ),
    GoRoute(
      path: '/vocab-test',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const VocabTestPage(),
    ),
    GoRoute(
      path: '/stats',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const StatsPage(),
    ),
    GoRoute(
      path: '/speech-history',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const SpeechHistoryPage(),
    ),
    GoRoute(
      path: '/login',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => LoginPage(register: s.uri.queryParameters['mode'] == 'register'),
    ),
    GoRoute(
      path: '/account',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const AccountPage(),
    ),
    GoRoute(
      path: '/asr-settings',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const AsrSettingsPage(),
    ),
    GoRoute(
      path: '/cloud-config',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const CloudConfigPage(),
    ),
    GoRoute(
      path: '/sync',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const SyncPage(),
    ),
    GoRoute(
      path: '/ai-chat',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const AiChatHomePage(),
      routes: [
        GoRoute(path: 'session', parentNavigatorKey: rootNavigatorKey, builder: (_, __) => const AiChatPage()),
        GoRoute(path: 'history', parentNavigatorKey: rootNavigatorKey, builder: (_, __) => const ChatHistoryPage()),
      ],
    ),
    GoRoute(
      path: '/word-audio',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const WordAudioPage(),
    ),
    GoRoute(
      path: '/ai-assist',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const AiAssistSettingsPage(),
    ),
    GoRoute(
      path: '/ai-settings',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const AiSettingsPage(),
    ),
    GoRoute(
      path: '/photo-read',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const PhotoReadPage(),
    ),
    GoRoute(
      path: '/settings',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, __) => const SettingsPage(),
    ),
  ],
);
