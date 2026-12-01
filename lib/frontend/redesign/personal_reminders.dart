import 'package:flutter/material.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz_data;
import '../../backend/services/personal_reminder_service.dart';
import '../../backend/services/personal_reminder_notification_service.dart';
import '../design/components.dart';
import '../design/tokens.dart';
import '../theme/app_theme.dart';
import 'personal_reminder_form.dart';
import 'ui.dart';

class PersonalRemindersPage extends StatefulWidget {
  const PersonalRemindersPage({super.key});

  @override
  State<PersonalRemindersPage> createState() =>
      _PersonalRemindersPageState();
}

class _PersonalRemindersPageState
    extends State<PersonalRemindersPage> {

  // App colours (design/tokens.dart), like the rest of the app.
  static const _accent = MaakColors.ink;
  static const _softPink = MaakColors.blush;
  static const _dot = MaakColors.coralDeep; // a reminder on the calendar

  late Future<List<Map<String, dynamic>>> _future;

  bool _showCompleted = false;
  bool _busy = false;
  bool _calendarView = false;
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    tz_data.initializeTimeZones();
    _future = PersonalReminderService.getReminders();
  }

  // Refresh reminders
  Future<void> _refresh() async {
    if (!mounted) return;

    final future = PersonalReminderService.getReminders();

    setState(() {
      _future = future;
    });

    try {
      await future;
    } catch (_) {
      // Error is displayed by FutureBuilder.
    }
  }

  // Display feedback message
  void _message(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Open Add or Edit form
  Future<void> _openForm({
    Map<String, dynamic>? reminder,
  }) async {
    if (_busy) return;

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PersonalReminderForm(
          reminder: reminder,
          initialDate: reminder == null && _calendarView
              ? _selectedDay
              : null,
        ),
      ),
    );

    if (!mounted) return;

    if (saved == true) {
      if (reminder == null) {
        setState(() {
          _showCompleted = false;
        });
      }

      await _refresh();

      _message(
        reminder == null
            ? 'Reminder added successfully'
            : 'Reminder updated successfully',
      );
    }
  }

  // Complete or restore reminder
  Future<void> _toggleCompleted(
      Map<String, dynamic> reminder,
      ) async {
    if (_busy) return;

    final completed = reminder['is_completed'] == true;

    setState(() {
      _busy = true;
    });

    try {
      Map<String, dynamic>? nextReminder;
      if (completed) {
        await PersonalReminderService.setCompleted(
          id: reminder['id'] as String,
          isCompleted: false,
        );
      } else {
        final result = await PersonalReminderService.completeReminder(
          reminder['id'] as String,
        );
        final next = result['next_reminder'];
        if (next is Map) {
          nextReminder = Map<String, dynamic>.from(next);
        }
      }

      String? notificationWarning;
      try {
        if (completed) {
          final scheduled = await PersonalReminderNotificationService
              .scheduleReminder({...reminder, 'is_completed': false});
          if (!scheduled) {
            notificationWarning = 'Reminder restored, but no notification was scheduled.';
          }
        } else {
          await PersonalReminderNotificationService.cancelReminder(
            reminder['id'] as String,
          );
          if (nextReminder != null) {
            final scheduled = await PersonalReminderNotificationService
                .scheduleReminder(nextReminder);
            if (!scheduled) {
              notificationWarning = 'Next reminder saved, but no notification was scheduled.';
            }
          }
        }
      } catch (e) {
        debugPrint('Reminder notification error: $e');
        notificationWarning = 'Reminder updated, but notification update failed.';
      }

      await _refresh();

      _message(
        notificationWarning ?? (completed
            ? 'Reminder restored'
            : nextReminder != null
            ? 'Completed. Next reminder added.'
            : 'Reminder marked as completed'),
      );
    } catch (_) {
      _message('Could not update reminder.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  // Delete reminder or recurring series
  Future<void> _deleteReminder(
      Map<String, dynamic> reminder,
      ) async {
    if (_busy) return;

    final recurring = reminder['repeat_type'] != 'none' ||
        reminder['series_id'] != null;
    String selectedScope = 'single';

    final scope = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(recurring
              ? 'Delete recurring reminder?'
              : 'Delete reminder?'),
          content: recurring
              ? SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Choose which occurrences to delete.'),
                for (final option in const [
                  ['single', 'This occurrence only',
                    'Delete this reminder and keep the recurrence.'],
                  ['future', 'This and future occurrences',
                    'Stop future reminders and keep previous history.'],
                  ['all', 'All occurrences',
                    'Delete the entire series, including its history.'],
                ])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      selectedScope == option[0]
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: selectedScope == option[0]
                          ? MaakColors.ink
                          : MaakColors.muted,
                    ),
                    title: Text(option[1]),
                    subtitle: Text(option[2]),
                    onTap: () => setDialogState(() {
                      selectedScope = option[0];
                    }),
                  ),
              ],
            ),
          )
              : const Text(
            'This reminder and its personal notes '
                'will be permanently deleted.',
          ),
          // Same layout as the app's other confirmations: Cancel and the
          // red action side by side on one line.
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Cancel', maxLines: 1),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('reminder_delete_confirm'),
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(selectedScope),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.error,
                    ),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Delete', maxLines: 1),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (scope == null || !mounted || _busy) return;
    setState(() => _busy = true);

    try {
      final result = await PersonalReminderService.deleteReminder(
        reminder['id'] as String,
        scope: scope,
      );

      String? notificationWarning;
      final deletedIds = result['deleted_ids'] as List;
      for (final id in deletedIds) {
        try {
          await PersonalReminderNotificationService.cancelReminder(id as String);
        } catch (e) {
          debugPrint('Reminder notification cancellation error: $e');
          notificationWarning = 'Deleted, but some notifications could not be cancelled.';
        }
      }

      final next = result['next_reminder'];
      if (next is Map) {
        try {
          final scheduled = await PersonalReminderNotificationService
              .scheduleReminder(Map<String, dynamic>.from(next));
          if (!scheduled) {
            notificationWarning = 'Deleted, but notification update was incomplete.';
          }
        } catch (e) {
          debugPrint('Next reminder notification error: $e');
          notificationWarning = 'Deleted, but notification update was incomplete.';
        }
      }

      await _refresh();
      _message(notificationWarning ?? (scope == 'all'
          ? 'Recurring series deleted'
          : scope == 'future'
          ? 'This and future reminders deleted'
          : next is Map
          ? 'Reminder deleted. Next reminder added.'
          : 'Reminder deleted'));
    } catch (e) {
      debugPrint('Reminder deletion error: $e');
      _message('Could not delete reminder.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // Reminder type label
  String _typeLabel(String type) {
    switch (type) {
      case 'medication':
        return 'Medication';

      case 'doctor_appointment':
        return 'Doctor appointment';

      case 'medical_test':
        return 'Medical test';

      default:
        return 'Other';
    }
  }

  // Reminder type icon
  IconData _typeIcon(String type) {
    switch (type) {
      case 'medication':
        return Icons.medication_outlined;

      case 'doctor_appointment':
        return Icons.medical_services_outlined;

      case 'medical_test':
        return Icons.science_outlined;

      default:
        return Icons.event_note_outlined;
    }
  }

  // Repeat label
  String _repeatLabel(String repeat) {
    switch (repeat) {
      case 'daily':
        return 'Daily';

      case 'weekly':
        return 'Weekly';

      case 'monthly':
        return 'Monthly';

      default:
        return 'Does not repeat';
    }
  }

  // Notification preference label
  String _notificationLabel(int minutes) {
    switch (minutes) {
      case 0:
        return 'At scheduled time';

      case 60:
        return '1 hour before';

      case 1440:
        return '1 day before';

      default:
        return '$minutes minutes before';
    }
  }

  // Format date and time
  String _dateTimeLabel(DateTime date) {
    final localizations = MaterialLocalizations.of(context);

    final dateText = localizations.formatMediumDate(date);

    final timeText = TimeOfDay.fromDateTime(date)
        .format(context);

    return '$dateText · $timeText';
  }

  // Two-option switch in the app's filter style (segmented, black when
  // selected), used for List / Calendar and Upcoming / Completed.
  Widget _segments<T>({
    required Key key,
    required Map<T, (String, IconData?)> options,
    required T selected,
    required ValueChanged<T> onChanged,
  }) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<T>(
      key: key,
      showSelectedIcon: false,
      segments: [
        for (final entry in options.entries)
          ButtonSegment(
            value: entry.key,
            icon: entry.value.$2 == null ? null : Icon(entry.value.$2),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(entry.value.$1, maxLines: 1),
            ),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (value) => onChanged(value.first),
    ),
  );

  // Empty state
  Widget _emptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 8),
      child: Column(
        children: [
          IconBadge(
            _showCompleted ? Icons.task_alt : Icons.event_note_outlined,
            size: 64,
          ),
          const SizedBox(height: 16),
          Text(
            _showCompleted ? 'No completed reminders' : 'No reminders yet',
            textAlign: TextAlign.center,
            style: MaakText.itemTitle.copyWith(fontSize: 17),
          ),
          const SizedBox(height: 8),
          Text(
            _showCompleted
                ? 'Your completed reminders will appear here.'
                : 'Add your first appointment or medication '
                      'reminder to stay organized.',
            textAlign: TextAlign.center,
            style: MaakText.body,
          ),
          if (!_showCompleted) ...[
            const SizedBox(height: 18),
            PillButton(
              'Add your first reminder',
              icon: Icons.add,
              outlined: true,
              onPressed: _busy ? null : () => _openForm(),
            ),
          ],
        ],
      ),
    );
  }

  // Reminder card
  Widget _reminderCard(Map<String, dynamic> reminder) {
    final type = reminder['type'] as String;

    final notes = reminder['notes'] as String? ?? '';

    final completed = reminder['is_completed'] == true;

    final repeat =
        reminder['repeat_type'] as String? ?? 'none';
    final recurringHistory = completed &&
        (repeat != 'none' || reminder['series_id'] != null);

    final remindBefore =
        (reminder['remind_before_minutes'] as num?)
            ?.toInt() ??
            0;

    final scheduledAt = DateTime.parse(
      reminder['scheduled_at'] as String,
    ).toLocal();

    final overdue =
        !completed && scheduledAt.isBefore(DateTime.now());

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
      flat: completed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(_typeIcon(type), size: 46),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Text(
                      _typeLabel(type),
                      style: MaakText.caption.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      reminder['title'] as String,
                      style: MaakText.itemTitle.copyWith(
                        fontSize: 16,
                        decoration: completed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      _dateTimeLabel(scheduledAt),
                      style: MaakText.caption,
                    ),
                  ],
                ),
              ),

              PopupMenuButton<String>(
                enabled: !_busy,
                onSelected: (value) {
                  if (value == 'edit') {
                    _openForm(reminder: reminder);
                  } else if (value == 'delete') {
                    _deleteReminder(reminder);
                  }
                },
                itemBuilder: (_) => [
                  if (!recurringHistory)
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit'),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Delete',
                      style: TextStyle(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ],
          ),

          if (overdue) ...[
            const SizedBox(height: 10),
            const StatusPill(
              label: 'Overdue',
              icon: Icons.schedule,
              color: Color(0xFFFAC9C9),
            ),
          ],

          const SizedBox(height: 14),

          if (repeat != 'none') ...[
            Row(
              children: [
                const Icon(
                  Icons.repeat,
                  size: 17,
                  color: _accent,
                ),
                const SizedBox(width: 7),
                Text(
                  _repeatLabel(repeat),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),

            const SizedBox(height: 8),
          ],

          Row(
            children: [
              const Icon(
                Icons.notifications_none,
                size: 17,
                color: _accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Reminder preference: '
                      '${_notificationLabel(remindBefore)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),

          if (notes.trim().isNotEmpty) ...[
            const Divider(height: 26),

            const Text(
              'Notes & questions',
              style: TextStyle(
                color: MaakColors.ink,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),

            const SizedBox(height: 8),

            Text(notes, style: MaakText.body.copyWith(fontSize: 13)),
          ],

          const Divider(height: 26, color: MaakColors.border),

          InkWell(
            onTap: _busy || recurringHistory
                ? null
                : () => _toggleCompleted(reminder),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 4,
              ),
              child: Row(
                children: [
                  Icon(
                    completed
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: completed ? MaakColors.success : MaakColors.icon,
                    size: 22,
                  ),

                  const SizedBox(width: 8),

                  Text(
                    completed
                        ? (recurringHistory ? 'Completed' : 'Completed · Mark as incomplete')
                        : 'Mark as completed',
                    style: TextStyle(
                      color: completed ? MaakColors.success : MaakColors.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _viewToggle() => _segments<bool>(
    key: const ValueKey('planner_view'),
    options: const {
      false: ('List', Icons.view_list),
      true: ('Calendar', Icons.calendar_month),
    },
    selected: _calendarView,
    onChanged: (calendar) => setState(() => _calendarView = calendar),
  );

  void _changeMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selectedDay = _month;
    });
  }

  // Project future occurrences for display only, using Riyadh recurrence dates.
  List<Map<String, dynamic>> _monthEvents(List<Map<String, dynamic>> rows) {
    final events = <Map<String, dynamic>>[];
    final end = DateTime(_month.year, _month.month + 1);
    final location = tz.getLocation('Asia/Riyadh');
    bool inMonth(DateTime d) => !d.isBefore(_month) && d.isBefore(end);
    for (final row in rows) {
      final original = DateTime.parse(row['scheduled_at'].toString());
      if (inMonth(original.toLocal())) events.add(row);
      final repeat = row['repeat_type'];
      if (row['is_completed'] == true || repeat == 'none') continue;
      final base = tz.TZDateTime.from(original, location);
      final anchor = (row['anchor_day'] as num?)?.toInt() ?? base.day;
      // Only the displayed month is expanded; no database writes.
      final monthDelta = (_month.year - base.year) * 12 + _month.month - base.month;
      final interval = repeat == 'weekly' ? 7 : 1;
      final days = _month.difference(base.toLocal()).inDays;
      int n = repeat == 'monthly' ? monthDelta - 1 : days ~/ interval - 2;
      if (n < 1) n = 1;
      for (int i = 0; i < 40; i++, n++) {
        late final tz.TZDateTime next;
        if (repeat == 'monthly') {
          final target = DateTime(base.year, base.month + n);
          final last = DateUtils.getDaysInMonth(target.year, target.month);
          next = tz.TZDateTime(location, target.year, target.month,
              anchor.clamp(1, last).toInt(), base.hour, base.minute, base.second);
        } else if (repeat == 'daily' || repeat == 'weekly') {
          next = base.add(Duration(days: n * interval));
        } else {
          break;
        }
        final local = next.toLocal();
        if (!local.isBefore(end)) break;
        if (inMonth(local)) {
          events.add({...row, 'scheduled_at': next.toUtc().toIso8601String(),
            '_projected': true});
        }
      }
    }
    events.sort((a, b) => DateTime.parse(a['scheduled_at'].toString())
        .compareTo(DateTime.parse(b['scheduled_at'].toString())));
    return events;
  }

  Widget _calendar(List<Map<String, dynamic>> reminders) {
    final events = _monthEvents(reminders);
    final byDay = <int, List<Map<String, dynamic>>>{};
    for (final event in events) {
      final day = DateTime.parse(event['scheduled_at'].toString()).toLocal().day;
      (byDay[day] ??= []).add(event);
    }
    final selected = byDay[_selectedDay.day] ?? [];
    final offset = _month.weekday % 7;
    final count = DateUtils.getDaysInMonth(_month.year, _month.month);
    final cells = ((offset + count + 6) ~/ 7) * 7;
    final l10n = MaterialLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SoftCard(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            IconButton(tooltip: 'Previous month', onPressed: () => _changeMonth(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(child: Text(l10n.formatMonthYear(_month), textAlign: TextAlign.center,
                style: MaakText.itemTitle)),
            IconButton(tooltip: 'Next month', onPressed: () => _changeMonth(1), icon: const Icon(Icons.chevron_right)),
          ]),
          Row(children: [for (final day in const ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'])
            Expanded(child: Text(day, textAlign: TextAlign.center, style: MaakText.caption.copyWith(fontSize: 11)))]),
          const SizedBox(height: 8),
          for (int week = 0; week < cells ~/ 7; week++)
            Row(children: [for (int col = 0; col < 7; col++)
              Expanded(child: _calendarCell(week * 7 + col - offset + 1, count, byDay))]),
          TextButton(onPressed: () => setState(() {
            _selectedDay = DateUtils.dateOnly(DateTime.now());
            _month = DateTime(_selectedDay.year, _selectedDay.month);
          }), child: const Text('Today')),
          Text('Pink: reminder · Green: completed · Grey: future occurrence',
              textAlign: TextAlign.center, style: MaakText.caption.copyWith(fontSize: 11)),
        ]),
      ),
      const SizedBox(height: 20),
      Text(l10n.formatFullDate(_selectedDay), style: MaakText.section),
      const SizedBox(height: 12),
      if (selected.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: Text('No reminders on this day', style: MaakText.body))),
      for (final event in selected)
        if (event['_projected'] == true) _projectedCard(event) else _reminderCard(event),
    ]);
  }

  Widget _calendarCell(int day, int count, Map<int, List<Map<String, dynamic>>> byDay) {
    if (day < 1 || day > count) return const SizedBox(height: 44);
    final date = DateTime(_month.year, _month.month, day);
    final selected = DateUtils.isSameDay(date, _selectedDay);
    final today = DateUtils.isSameDay(date, DateTime.now());
    final events = byDay[day] ?? [];
    return Semantics(selected: selected, button: true, label: '${MaterialLocalizations.of(context).formatFullDate(date)}, ${events.length} reminders',
      child: InkWell(onTap: () => setState(() => _selectedDay = date),
        borderRadius: BorderRadius.circular(10),
        child: Container(height: 44, margin: const EdgeInsets.all(1),
          decoration: BoxDecoration(color: selected ? MaakColors.button : today ? _softPink : null,
              borderRadius: BorderRadius.circular(10)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('$day', style: TextStyle(color: selected ? Colors.white : MaakColors.ink,
                fontWeight: today || selected ? FontWeight.bold : FontWeight.normal)),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final color in <Color>{
                for (final event in events) event['_projected'] == true ? MaakColors.muted : event['is_completed'] == true ? MaakColors.success : _dot,
              }) Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(color: selected ? Colors.white : color, shape: BoxShape.circle)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _projectedCard(Map<String, dynamic> event) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SoftCard(
      flat: true,
      color: MaakColors.warmWhite,
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: IconBadge(_typeIcon(event['type'] as String)),
        title: Text(event['title'] as String, style: MaakText.itemTitle),
        subtitle: Text(
          '${_dateTimeLabel(DateTime.parse(event['scheduled_at'].toString()).toLocal())} · ${_repeatLabel(event['repeat_type'] as String)}\nFuture occurrence · Preview only',
          style: MaakText.caption,
        ),
        trailing: const Icon(Icons.repeat, color: MaakColors.muted),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return BotanicalScaffold(
      appBar: AppBar(
        title: const Text('My health planner'),
        actions: [
          IconButton(
            tooltip: 'Refresh reminders',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                20, 12, 20, 16,
              ),
              child: Column(
                crossAxisAlignment:
                CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your health, your schedule',
                    style: MaakText.pageTitle,
                  ),

                  const SizedBox(height: 6),

                  const Text(
                    'Keep track of your personal appointments '
                        'and health reminders.',
                    style: MaakText.body,
                  ),

                  const SizedBox(height: 16),

                  // Same full-width black button as "Add a time slot".
                  PillButton(
                    'Add reminder',
                    key: const ValueKey('planner_add_reminder'),
                    icon: Icons.add,
                    expand: true,
                    onPressed: _busy ? null : () => _openForm(),
                  ),

                  const SizedBox(height: 12),

                  _viewToggle(),
                  if (!_calendarView) const SizedBox(height: 10),
                  if (!_calendarView)
                    _segments<bool>(
                      key: const ValueKey('planner_filter'),
                      options: const {
                        false: ('Upcoming', null),
                        true: ('Completed', null),
                      },
                      selected: _showCompleted,
                      onChanged: (completed) =>
                          setState(() => _showCompleted = completed),
                    ),
                ],
              ),
            ),

            if (_busy) const LinearProgressIndicator(minHeight: 2),

            Expanded(
              child: FutureBuilder<
                  List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState ==
                      ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  if (snapshot.hasError) {
                    return EmptyState(
                      'Could not load reminders',
                      'Check your connection and try again.',
                      retry: _refresh,
                    );
                  }

                  final reminders = (snapshot.data ?? [])
                      .where(
                        (item) =>
                    _calendarView || item['is_completed'] ==
                        _showCompleted,
                  )
                      .toList();

                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      physics:
                      const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        20, 4, 20, 32,
                      ),
                      children: [
                        if (_calendarView)
                          _calendar(reminders)
                        else if (reminders.isEmpty)
                          _emptyState()
                        else
                          ...reminders.map(_reminderCard),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
