import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_strings.dart';
import '../../core/models/memory.dart';
import '../../core/services/database_service.dart';
import '../../core/services/hands_free_platform_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass_card.dart';

/// MEMORA Reminders Screen
///
/// Implements Section III-G (Reminders Subsystem) of IEEE Conference Paper.
/// Supports Active vs Completed tabs, due time countdowns, and completion toggles.
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  final DatabaseService _dbService = DatabaseService();
  List<Memory> _allReminders = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addObserver(this);
    _dbService.boxListenable.addListener(_onDatabaseChanged);
    _loadReminders();
  }

  void _onDatabaseChanged() {
    if (mounted) _loadReminders();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadReminders();
    }
  }

  @override
  void dispose() {
    _dbService.boxListenable.removeListener(_onDatabaseChanged);
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    super.dispose();
  }

  void _loadReminders() {
    setState(() {
      _allReminders = _dbService.getReminders();
    });
  }

  List<Memory> get _activeReminders => _allReminders
      .where((r) => r.status == MemoryStatus.active || r.status == MemoryStatus.pending)
      .toList();

  List<Memory> get _completedReminders =>
      _allReminders.where((r) => r.status == MemoryStatus.completed).toList();

  @override
  Widget build(BuildContext context) {
    final activeCount = _activeReminders.length;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.backgroundDark, AppColors.backgroundLight],
        ),
      ),
      child: SafeArea(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _showReminderFormSheet(),
            backgroundColor: AppColors.secondary,
            foregroundColor: AppColors.backgroundDark,
            icon: const Icon(Iconsax.add, size: 20),
            label: const Text(
              'Add Reminder',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          body: Column(
            children: [
              // ── Header ──
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    const Icon(Iconsax.clock, color: AppColors.secondary, size: 24),
                    const SizedBox(width: 12),
                    Text(
                      AppStrings.remindersTitle,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryGlow,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.secondary.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '$activeCount active',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: AppColors.secondary,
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
                      color: AppColors.secondaryGlow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.secondary.withOpacity(0.4),
                      ),
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicatorPadding: const EdgeInsets.all(3),
                    dividerColor: Colors.transparent,
                    labelColor: AppColors.secondary,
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
                      Tab(text: 'Active (${_activeReminders.length})'),
                      Tab(text: 'Completed (${_completedReminders.length})'),
                    ],
                  ),
                ),
              ).animate().fadeIn(delay: 150.ms, duration: 400.ms),

              const SizedBox(height: 8),

              // ── Tab Content ──
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _activeReminders.isEmpty
                        ? _buildEmptyState(
                            title: 'No Active Reminders',
                            subtitle:
                                'Say "Hey Jarvis, remind me tomorrow at 9 AM" or tap the button below.',
                            icon: Iconsax.timer_1,
                          )
                        : _buildRemindersList(_activeReminders, isActive: true),
                    _completedReminders.isEmpty
                        ? _buildEmptyState(
                            title: 'No Completed Reminders',
                            subtitle: 'Reminders you check off will appear here.',
                            icon: Iconsax.task,
                          )
                        : _buildRemindersList(_completedReminders, isActive: false),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRemindersList(List<Memory> list, {required bool isActive}) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 80),
      itemCount: list.length,
      itemBuilder: (context, index) {
        final reminder = list[index];
        return _buildReminderCard(reminder, isActive: isActive, index: index);
      },
    );
  }

  Widget _buildReminderCard(Memory reminder, {required bool isActive, required int index}) {
    final now = DateTime.now();
    final isOverdue = isActive && reminder.dueTime != null && reminder.dueTime!.isBefore(now);
    final dueStr = _formatDueTime(reminder.dueTime);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Dismissible(
        key: Key(reminder.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: AppColors.error.withOpacity(0.2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Iconsax.trash, color: AppColors.error),
        ),
        onDismissed: (_) async {
          await HandsFreePlatformService.cancelNativeReminder(reminder.id);
          await _dbService.deleteMemory(reminder.id);
          _loadReminders();
        },
        child: GlassCard(
          glowColor: isOverdue ? AppColors.error : AppColors.secondary,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Checkbox ──
              InkWell(
                onTap: () async {
                  await _dbService.toggleReminderStatus(reminder.id);
                  _loadReminders();
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 26,
                  height: 26,
                  margin: const EdgeInsets.only(top: 2, right: 12),
                  decoration: BoxDecoration(
                    color: reminder.status == MemoryStatus.completed
                        ? AppColors.success
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: reminder.status == MemoryStatus.completed
                          ? AppColors.success
                          : (isOverdue ? AppColors.error : AppColors.textTertiary),
                      width: 1.6,
                    ),
                  ),
                  child: reminder.status == MemoryStatus.completed
                      ? const Icon(Icons.check, size: 18, color: AppColors.backgroundDark)
                      : null,
                ),
              ),

              // ── Title & Details ──
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reminder.summary.isNotEmpty ? reminder.summary : reminder.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: reminder.status == MemoryStatus.completed
                                ? AppColors.textTertiary
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            decoration: reminder.status == MemoryStatus.completed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        // Due Time Badge
                        if (dueStr != null) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: isOverdue
                                  ? AppColors.error.withOpacity(0.18)
                                  : AppColors.secondary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isOverdue
                                    ? AppColors.error.withOpacity(0.4)
                                    : AppColors.secondary.withOpacity(0.3),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isOverdue ? Iconsax.warning_2 : Iconsax.clock,
                                  size: 12,
                                  color: isOverdue ? AppColors.error : AppColors.secondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  dueStr,
                                  style: TextStyle(
                                    color: isOverdue ? AppColors.error : AppColors.secondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],

                        // Reminder Alert Type Badge
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: reminder.reminderNotifyMode == ReminderNotifyMode.voice
                                ? AppColors.primary.withValues(alpha: 0.14)
                                : AppColors.warning.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                reminder.reminderNotifyMode == ReminderNotifyMode.voice
                                    ? Iconsax.volume_high
                                    : Iconsax.notification_bing,
                                size: 11,
                                color: reminder.reminderNotifyMode == ReminderNotifyMode.voice
                                    ? AppColors.primary
                                    : AppColors.warning,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                reminder.reminderNotifyMode == ReminderNotifyMode.voice
                                    ? 'Voice Alert'
                                    : 'Notification Alert',
                                style: TextStyle(
                                  color: reminder.reminderNotifyMode == ReminderNotifyMode.voice
                                      ? AppColors.primary
                                      : AppColors.warning,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (reminder.recurrenceRule != null &&
                            reminder.recurrenceRule!.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Iconsax.repeat, size: 10, color: AppColors.success),
                                const SizedBox(width: 3),
                                Text(
                                  reminder.recurrenceRule![0].toUpperCase() +
                                      reminder.recurrenceRule!.substring(1),
                                  style: const TextStyle(
                                    color: AppColors.success,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              // Action buttons: Delete first, then Edit immediately to its right
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Delete',
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    padding: const EdgeInsets.all(6),
                    icon: const Icon(Iconsax.trash, size: 18, color: AppColors.textTertiary),
                    onPressed: () async {
                      await HandsFreePlatformService.cancelNativeReminder(reminder.id);
                      await _dbService.deleteMemory(reminder.id);
                      _loadReminders();
                    },
                  ),
                  if (isActive)
                    IconButton(
                      tooltip: 'Edit',
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      padding: const EdgeInsets.all(6),
                      icon: const Icon(Iconsax.edit_2, size: 18, color: AppColors.secondary),
                      onPressed: () => _showReminderFormSheet(existingReminder: reminder),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).animate().fadeIn(
          delay: Duration(milliseconds: 50 * index),
          duration: 350.ms,
        );
  }

  String? _formatDueTime(DateTime? dueTime) {
    if (dueTime == null) return null;
    final now = DateTime.now();

    if (dueTime.isBefore(now)) {
      final diff = now.difference(dueTime);
      if (diff.inHours < 24) {
        return 'Overdue (${diff.inHours}h ago)';
      }
      return 'Overdue';
    }

    final diff = dueTime.difference(now);
    if (diff.inMinutes < 60) {
      return 'in ${diff.inMinutes} mins';
    }

    final isToday = dueTime.year == now.year && dueTime.month == now.month && dueTime.day == now.day;
    final isTomorrow = dueTime.year == now.year && dueTime.month == now.month && dueTime.day == now.day + 1;

    final timeFormatter = DateFormat('h:mm a');
    if (isToday) {
      return 'Today at ${timeFormatter.format(dueTime)}';
    }
    if (isTomorrow) {
      return 'Tomorrow at ${timeFormatter.format(dueTime)}';
    }
    return DateFormat('MMM d, h:mm a').format(dueTime);
  }

  Widget _buildEmptyState({
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.secondary.withOpacity(0.08),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.secondary.withOpacity(0.2),
                  width: 1.5,
                ),
              ),
              child: Icon(icon, color: AppColors.secondary, size: 32),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms);
  }

  void _showReminderFormSheet({Memory? existingReminder}) {
    final isEditing = existingReminder != null;
    final textController = TextEditingController(
      text: existingReminder != null
          ? (existingReminder.summary.isNotEmpty
              ? existingReminder.summary
              : existingReminder.title)
          : '',
    );
    DateTime selectedTime =
        existingReminder?.dueTime ?? DateTime.now().add(const Duration(hours: 1));
    ReminderNotifyMode selectedNotifyMode =
        existingReminder?.reminderNotifyMode ?? ReminderNotifyMode.alarm;
    String selectedRecurrence = existingReminder?.recurrenceRule ?? '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.backgroundLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final dateLabel = DateFormat('EEE, MMM d, yyyy').format(selectedTime);
            final timeLabel = DateFormat('h:mm a').format(selectedTime);

            return SingleChildScrollView(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isEditing ? Iconsax.edit_2 : Iconsax.clock,
                        color: AppColors.secondary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        isEditing ? 'Edit Reminder' : 'New Reminder',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: textController,
                    autofocus: !isEditing,
                    style: const TextStyle(color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'e.g. Call dentist or take medicine',
                      hintStyle: const TextStyle(color: AppColors.textTertiary),
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.surfaceBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.surfaceBorder),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ── Customizable Date & Time Pickers ──
                  const Text(
                    'Date & Time:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final pickedDate = await showDatePicker(
                              context: context,
                              initialDate: selectedTime,
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
                            );
                            if (pickedDate != null) {
                              setModalState(() {
                                selectedTime = DateTime(
                                  pickedDate.year,
                                  pickedDate.month,
                                  pickedDate.day,
                                  selectedTime.hour,
                                  selectedTime.minute,
                                );
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.surfaceBorder),
                            ),
                            child: Row(
                              children: [
                                const Icon(Iconsax.calendar_1, size: 16, color: AppColors.secondary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    dateLabel,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final pickedTime = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay.fromDateTime(selectedTime),
                            );
                            if (pickedTime != null) {
                              setModalState(() {
                                selectedTime = DateTime(
                                  selectedTime.year,
                                  selectedTime.month,
                                  selectedTime.day,
                                  pickedTime.hour,
                                  pickedTime.minute,
                                );
                              });
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.surfaceBorder),
                            ),
                            child: Row(
                              children: [
                                const Icon(Iconsax.clock, size: 16, color: AppColors.secondary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    timeLabel,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ── Quick Presets ──
                  const Text(
                    'Quick Presets:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      _buildPresetChip('In 15 mins', () {
                        setModalState(() {
                          selectedTime = DateTime.now().add(const Duration(minutes: 15));
                        });
                      }),
                      _buildPresetChip('In 1 hour', () {
                        setModalState(() {
                          selectedTime = DateTime.now().add(const Duration(hours: 1));
                        });
                      }),
                      _buildPresetChip('Tonight (8 PM)', () {
                        final now = DateTime.now();
                        setModalState(() {
                          selectedTime = DateTime(now.year, now.month, now.day, 20, 0);
                        });
                      }),
                      _buildPresetChip('Tomorrow (9 AM)', () {
                        final now = DateTime.now();
                        setModalState(() {
                          selectedTime = DateTime(now.year, now.month, now.day + 1, 9, 0);
                        });
                      }),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ── Reminder Alert Type Selector (Voice Alert vs Notification Alert) ──
                  const Text(
                    'Reminder Type:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildNotifyTypeOption(
                          label: 'Notification Alert',
                          icon: Iconsax.notification_bing,
                          isSelected: selectedNotifyMode == ReminderNotifyMode.alarm,
                          activeColor: AppColors.warning,
                          onTap: () {
                            setModalState(() {
                              selectedNotifyMode = ReminderNotifyMode.alarm;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildNotifyTypeOption(
                          label: 'Voice Alert',
                          icon: Iconsax.volume_high,
                          isSelected: selectedNotifyMode == ReminderNotifyMode.voice,
                          activeColor: AppColors.primary,
                          onTap: () {
                            setModalState(() {
                              selectedNotifyMode = ReminderNotifyMode.voice;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ── Repeat / Recurring Schedule (Section III-G) ──
                  const Text(
                    'Repeat:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final opt in [
                        (rule: '', label: 'Once'),
                        (rule: 'daily', label: 'Daily'),
                        (rule: 'weekly', label: 'Weekly'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: opt.rule == 'weekly' ? 0 : 8),
                            child: InkWell(
                              onTap: () => setModalState(() => selectedRecurrence = opt.rule),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 9),
                                decoration: BoxDecoration(
                                  color: selectedRecurrence == opt.rule
                                      ? AppColors.success.withValues(alpha: 0.16)
                                      : AppColors.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selectedRecurrence == opt.rule
                                        ? AppColors.success
                                        : AppColors.surfaceBorder,
                                  ),
                                ),
                                child: Text(
                                  opt.label,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: selectedRecurrence == opt.rule
                                        ? AppColors.success
                                        : AppColors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: selectedRecurrence == opt.rule
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: () async {
                        final text = textController.text.trim();
                        if (text.isEmpty) return;

                        final titleText = text.length > 25 ? '${text.substring(0, 25)}...' : text;

                        if (isEditing) {
                          final updated = existingReminder.copyWith(
                            originalTranscript: text,
                            title: titleText,
                            summary: text,
                            dueTime: selectedTime,
                            reminderNotifyMode: selectedNotifyMode,
                            recurrenceRule: selectedRecurrence.isEmpty ? null : selectedRecurrence,
                            clearRecurrenceRule: selectedRecurrence.isEmpty,
                            updatedAt: DateTime.now(),
                          );
                          await HandsFreePlatformService.cancelNativeReminder(updated.id);
                          await HandsFreePlatformService.scheduleNativeReminder(
                            id: updated.id,
                            title: updated.title,
                            summary: updated.summary,
                            triggerAt: selectedTime,
                            notifyMode: selectedNotifyMode.name,
                            recurrenceRule: selectedRecurrence,
                          );
                          await _dbService.updateMemory(updated);
                        } else {
                          final newReminder = Memory(
                            originalTranscript: text,
                            title: titleText,
                            summary: text,
                            tags: ['reminder', 'task'],
                            type: 'Reminder',
                            memoryType: MemoryType.reminder,
                            category: MemoryCategory.task,
                            status: MemoryStatus.active,
                            decisionAction: DecisionAction.executeReminder,
                            importance: 0.85,
                            relevance: 0.6,
                            temporalSpecificity: 0.9,
                            dueTime: selectedTime,
                            reminderNotifyMode: selectedNotifyMode,
                            source: 'manual',
                            recurrenceRule: selectedRecurrence.isEmpty ? null : selectedRecurrence,
                          );
                          await HandsFreePlatformService.scheduleNativeReminder(
                            id: newReminder.id,
                            title: newReminder.title,
                            summary: newReminder.summary,
                            triggerAt: selectedTime,
                            notifyMode: selectedNotifyMode.name,
                            recurrenceRule: selectedRecurrence,
                          );
                          await _dbService.saveMemory(newReminder);
                        }

                        if (!mounted) return;
                        Navigator.pop(ctx);
                        _loadReminders();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.secondary,
                        foregroundColor: AppColors.backgroundDark,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isEditing ? 'Update Reminder' : 'Save Reminder',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildNotifyTypeOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.16) : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeColor : AppColors.surfaceBorder,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? activeColor : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: isSelected ? activeColor : AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetChip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label),
      labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 11),
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.surfaceBorder),
      onPressed: onTap,
    );
  }
}
