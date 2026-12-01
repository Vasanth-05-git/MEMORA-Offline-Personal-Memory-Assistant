import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_strings.dart';
import '../../core/models/memory.dart';
import '../../core/services/database_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass_card.dart';

/// MEMORA Memories Screen
///
/// Browse stored memories with partitioned Long-term / Temporary tabs
/// according to IEEE Conference Paper (Section III-F).
class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({super.key});

  static final GlobalKey<_MemoriesScreenState> globalKey = GlobalKey<_MemoriesScreenState>();

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  final DatabaseService _dbService = DatabaseService();
  final TtsService _ttsService = TtsService();

  List<Memory> _longTermMemories = [];
  List<Memory> _temporaryMemories = [];
  String? _currentlySpeakingId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addObserver(this);
    _dbService.boxListenable.addListener(_onDatabaseChanged);
    loadMemories();
  }

  void _onDatabaseChanged() {
    if (mounted) loadMemories();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      loadMemories();
    }
  }

  void loadMemories() {
    setState(() {
      _longTermMemories = _dbService.getLongTermMemories();
      _temporaryMemories = _dbService.getTemporaryMemories();
    });
  }

  @override
  void dispose() {
    _dbService.boxListenable.removeListener(_onDatabaseChanged);
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalCount = _longTermMemories.length + _temporaryMemories.length;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.backgroundDark, AppColors.backgroundLight],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // ── Header ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  const Icon(Iconsax.cpu_charge, color: AppColors.primary, size: 24),
                  const SizedBox(width: 12),
                  Text(
                    AppStrings.memoriesTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primarySubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withOpacity(0.3),
                      ),
                    ),
                    child: Text(
                      '$totalCount total',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                ],
              ),
            ).animate().fadeIn(duration: 400.ms),

            // ── Tab Bar ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.surfaceBorder),
                ),
                child: TabBar(
                  controller: _tabController,
                  indicator: BoxDecoration(
                    color: AppColors.primarySubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primary.withOpacity(0.4)),
                  ),
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicatorPadding: const EdgeInsets.all(3),
                  dividerColor: Colors.transparent,
                  labelColor: AppColors.primary,
                  unselectedLabelColor: AppColors.textSecondary,
                  labelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                  tabs: [
                    Tab(text: '${AppStrings.longTerm} (${_longTermMemories.length})'),
                    Tab(text: '${AppStrings.temporary} (${_temporaryMemories.length})'),
                  ],
                ),
              ),
            ).animate().fadeIn(delay: 150.ms, duration: 400.ms),

            const SizedBox(height: 8),

            // ── Tab Views ──
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // Tab 1: Long-term
                  _longTermMemories.isEmpty
                      ? _buildEmptyState(
                          context,
                          title: 'No Long-Term Memories',
                          desc: 'Vital facts, personal preferences, and permanent notes will appear here.',
                        )
                      : _buildMemoriesList(_longTermMemories, isTemporary: false),

                  // Tab 2: Temporary
                  _temporaryMemories.isEmpty
                      ? _buildEmptyState(
                          context,
                          title: 'No Temporary Notes',
                          desc: 'Transient information like parking slots or daily errands will appear here with auto-expiry.',
                        )
                      : _buildMemoriesList(_temporaryMemories, isTemporary: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMemoriesList(List<Memory> memories, {required bool isTemporary}) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100, top: 8),
      itemCount: memories.length,
      itemBuilder: (context, index) {
        return _buildMemoryCard(context, memories[index], index, isTemporary: isTemporary);
      },
    );
  }

  Widget _buildMemoryCard(BuildContext context, Memory memory, int index, {required bool isTemporary}) {
    final isSpeaking = _currentlySpeakingId == memory.id;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: GlassCard(
        glowColor: isTemporary ? AppColors.secondary : AppColors.primary,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Category + Type + Score + Date
            Row(
              children: [
                // Category Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primarySubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    memory.category.name.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // Decision Action Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isTemporary
                        ? AppColors.secondary.withOpacity(0.18)
                        : AppColors.primary.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isTemporary
                          ? AppColors.secondary.withOpacity(0.3)
                          : AppColors.primary.withOpacity(0.3),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    isTemporary ? 'TEMPORARY' : 'LONG-TERM',
                    style: TextStyle(
                      color: isTemporary ? AppColors.secondary : AppColors.primary,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // Score M
                Text(
                  'M: ${memory.decisionScore.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: AppColors.textTertiary,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const Spacer(),

                // Date
                Text(
                  DateFormat('MMM d, h:mm a').format(memory.createdAt),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textTertiary,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Title
            Text(
              memory.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
            ),
            const SizedBox(height: 6),

            // Summary
            Text(
              memory.summary,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
            ),

            // Expiration Pill if Temporary
            if (isTemporary && memory.expiresAt != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.secondary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.secondary.withOpacity(0.2)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Iconsax.timer_1, size: 12, color: AppColors.secondary),
                    const SizedBox(width: 4),
                    Text(
                      _formatExpiry(memory.expiresAt!),
                      style: const TextStyle(
                        color: AppColors.secondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Bottom bar: Tags + Actions (Speak & Delete)
            Row(
              children: [
                // Tags
                if (memory.tags.isNotEmpty)
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: memory.tags.take(3).map((tag) {
                        return Text(
                          '#$tag',
                          style: const TextStyle(
                            color: AppColors.textTertiary,
                            fontSize: 11,
                          ),
                        );
                      }).toList(),
                    ),
                  ),

                // TTS Read Aloud Button
                IconButton(
                  icon: Icon(
                    isSpeaking ? Iconsax.volume_high : Iconsax.volume_low,
                    color: isSpeaking ? AppColors.primary : AppColors.textTertiary,
                    size: 18,
                  ),
                  onPressed: () async {
                    if (isSpeaking) {
                      await _ttsService.stop();
                      setState(() => _currentlySpeakingId = null);
                    } else {
                      setState(() => _currentlySpeakingId = memory.id);
                      await _ttsService.speak(memory.naturalSpokenResponse);
                      if (mounted) setState(() => _currentlySpeakingId = null);
                    }
                  },
                ),

                // Delete Button
                IconButton(
                  icon: const Icon(Iconsax.trash, size: 18, color: AppColors.textTertiary),
                  onPressed: () async {
                    await _dbService.deleteMemory(memory.id);
                    loadMemories();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 350.ms, delay: (index * 60).ms);
  }

  String _formatExpiry(DateTime expiresAt) {
    final now = DateTime.now();
    if (expiresAt.isBefore(now)) return 'Expired';
    final diff = expiresAt.difference(now);
    if (diff.inHours > 0) {
      return 'Expires in ${diff.inHours}h';
    }
    return 'Expires in ${diff.inMinutes}m';
  }

  Widget _buildEmptyState(BuildContext context, {required String title, required String desc}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primarySubtle,
                border: Border.all(color: AppColors.primary.withOpacity(0.2)),
              ),
              child: const Icon(
                Iconsax.cpu_charge,
                color: AppColors.primary,
                size: 38,
              ),
            ).animate().fadeIn(duration: 400.ms).scaleXY(begin: 0.8, end: 1),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              desc,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
