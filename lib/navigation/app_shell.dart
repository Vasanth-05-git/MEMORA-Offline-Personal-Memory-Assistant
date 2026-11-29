import 'package:flutter/material.dart';

import '../core/widgets/nav_bar.dart';
import '../features/home/home_screen.dart';
import '../features/conversation/conversation_screen.dart';
import '../features/memories/memories_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/settings/settings_screen.dart';

/// Main scaffold with bottom nav bar and page switching.
///
/// Uses [IndexedStack] to preserve screen state when switching tabs.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = 0;

  late final _screens = [
    const HomeScreen(),
    const ConversationScreen(),
    MemoriesScreen(key: MemoriesScreen.globalKey),
    const RemindersScreen(),
    const SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: MemoraNavBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() => _currentIndex = index);
          // Refresh memories list when switching to Memories tab
          if (index == 2) {
            MemoriesScreen.globalKey.currentState?.loadMemories();
          }
        },
      ),
    );
  }
}


