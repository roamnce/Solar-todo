import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

import 'package:pomodoist/domain/models/planning/quick_add_parser.dart';
import 'package:pomodoist/domain/models/tasks/project_colors.dart';
import 'package:pomodoist/domain/models/tasks/task_focus_estimate.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/localization/app_date_formatter.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_details_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_metadata_edit.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_text_controller.dart';
import 'package:pomodoist/ui/tasks/widgets/project_localizations.dart';
import 'package:pomodoist/ui/tasks/widgets/project_color_picker.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_focus_estimate.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_time_wheel_dialog.dart';

enum CompactQuickAddTray { date, project, priority, focus, comment }

bool hasCompactQuickAddTitle(
  WidgetRef ref,
  String text, {
  required DateTime? defaultDate,
}) {
  final details = ref.read(quickAddDetailsViewModelProvider.notifier);
  final analysis = details.analyze(
    text,
    now: details.now(),
    defaultDate: defaultDate,
  );
  return analysis.parsed.content.trim().isNotEmpty;
}

class QuickAddCompactPanel extends ConsumerStatefulWidget {
  const QuickAddCompactPanel({
    required this.controller,
    required this.header,
    required this.input,
    required this.comment,
    required this.commentExpanded,
    required this.commentHasContent,
    required this.enabled,
    required this.defaultDate,
    required this.defaultPriority,
    required this.projectId,
    required this.kanbanStatusId,
    required this.onChanged,
    required this.onCommentToggle,
    required this.onKanbanStatusChanged,
    this.onTrayDockChanged,
    this.onClearDefaultDate,
    required this.submit,
    this.expanded = false,
    super.key,
  });

  final QuickAddTextController controller;
  final Widget header;
  final Widget input;
  final Widget? comment;
  final bool commentExpanded;
  final bool commentHasContent;
  final bool enabled;
  final DateTime? defaultDate;
  final int? defaultPriority;
  final String? projectId;
  final String? kanbanStatusId;
  final VoidCallback onChanged;
  final VoidCallback onCommentToggle;
  final ValueChanged<String?> onKanbanStatusChanged;
  final ValueChanged<bool>? onTrayDockChanged;
  final VoidCallback? onClearDefaultDate;
  final Widget submit;
  final bool expanded;

  @override
  ConsumerState<QuickAddCompactPanel> createState() =>
      _QuickAddCompactPanelState();
}

class _QuickAddCompactPanelState extends ConsumerState<QuickAddCompactPanel> {
  CompactQuickAddTray? _tray;
  DateTime? _visibleMonth;
  DateTime? _lastScheduleMonth;
  String? _lastProjectId;
  bool _projectSelectionInitialized = false;

  TimeOfDay _timeDraft = const TimeOfDay(hour: 12, minute: 0);
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openTray(CompactQuickAddTray tray) {
    if (!widget.enabled) return;
    final next = _tray == tray ? null : tray;
    widget.onTrayDockChanged?.call(next != null);
    FocusScope.of(context).unfocus();
    setState(() => _tray = next);
  }

  @override
  Widget build(BuildContext context) {
    final viewState = ref.watch(quickAddDetailsViewModelProvider);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final details = ref.read(quickAddDetailsViewModelProvider.notifier);
        final analysis = details.analyze(
          value.text,
          now: details.now(),
          defaultDate: widget.defaultDate,
        );
        final parsed = analysis.parsed;
        final schedule = parsed.schedule;
        final date = schedule?.displayDate;
        final month = date == null ? null : DateTime(date.year, date.month);
        if (_lastScheduleMonth != month) {
          _lastScheduleMonth = month;
          _visibleMonth = month;
        }
        if (schedule?.start case final start?) {
          _timeDraft = TimeOfDay.fromDateTime(start.toLocal());
        }
        final selectedProject = _selectedProject(
          viewState.allProjects,
          parsed.project,
        );
        final selectedProjectId = selectedProject?.id;
        if (!_projectSelectionInitialized) {
          // Wait for the project stream before establishing the initial
          // selection, so async project loading cannot clear the caller's group.
          if (viewState.allProjects.isNotEmpty) {
            _projectSelectionInitialized = true;
            _lastProjectId = selectedProjectId;
          }
        } else if (_lastProjectId != selectedProjectId) {
          _lastProjectId = selectedProjectId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && widget.kanbanStatusId != null) {
              widget.onKanbanStatusChanged(null);
            }
          });
        }
        final estimate = estimateFocusIntervalsForTaskDuration(
          schedule: schedule,
          durationSeconds: null,
          explicitEstimate: parsed.estimatedFocusIntervals,
          isFocusEstimateManual: parsed.estimatedFocusIntervals != null,
          preset: viewState.focusPreset,
        );
        final priority = parsed.priority ?? widget.defaultPriority ?? 4;
        Widget panel(KanbanBoardSnapshot? snapshot) => _buildPanelContent(
          context,
          details,
          parsed,
          schedule,
          selectedProject,
          snapshot,
          estimate,
          priority,
          viewState,
        );
        return Consumer(
          builder: (context, ref, _) {
            if (selectedProject == null ||
                selectedProject.id == inboxProjectId ||
                (_tray != CompactQuickAddTray.project &&
                    widget.kanbanStatusId == null)) {
              return panel(null);
            }
            final board = ref.watch(
              kanbanScreenBoardProvider(selectedProject.id),
            ).value;
            return panel(
              board == null
                  ? null
                  : projectKanbanSnapshot(board, selectedProject.id),
            );
          },
        );
      },
    );
  }

  Widget _buildPanelContent(
    BuildContext context,
    QuickAddDetailsViewModel details,
    ParsedQuickAdd parsed,
    TaskSchedule? schedule,
    ProjectItem? selectedProject,
    KanbanBoardSnapshot? snapshot,
    int? estimate,
    int priority,
    QuickAddDetailsState viewState,
  ) {
    final projectLabel = _projectLabel(
      context,
      selectedProject,
      snapshot,
      widget.kanbanStatusId,
    );
    final draft = SingleChildScrollView(
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                widget.input,
                if (widget.commentExpanded && widget.comment != null)
                  widget.comment!,
              ],
            ),
          ),
          _chips(
            context,
            schedule: schedule,
            now: details.now(),
            projectLabel: projectLabel,
            selectedProject: selectedProject,
            hasProjectSelection: widget.controller.text.trim().isNotEmpty ||
                (selectedProject != null &&
                    (selectedProject.id != inboxProjectId ||
                        widget.projectId != null)),
            priority: priority,
            estimate: estimate,
          ),
        ],
      ),
    );
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep the header (48) and toolbar (44 + padding + divider) pinned.
        // Bound a long draft separately so a tray always has room to scroll.
        final available = math.max(0.0, constraints.maxHeight - 48 - 63);
        // Keep the 36 px search field and its 12 px top inset above the IME.
        final draftFloor = _tray == CompactQuickAddTray.project ? 68.0 : 88.0;
        final trayReserve = _tray == null
            ? 0.0
            : math.min(88.0, math.max(0.0, available - draftFloor));
        return Column(
          mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.header,
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: available - trayReserve),
              child: draft,
            ),
            if (widget.expanded && _tray == null) const Spacer(),
            _toolbar(
              context,
              schedule: schedule,
              projectLabel: projectLabel,
              priority: priority,
              estimate: estimate,
            ),
            if (_tray != null)
              Flexible(
                fit: widget.expanded ? FlexFit.tight : FlexFit.loose,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    border: Border(top: BorderSide(color: colors.border)),
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey(_tray),
                    primary: false,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                    child: Focus(
                      canRequestFocus: false,
                      onFocusChange: (focused) {
                        // Search and numeric entry need the tray above the IME.
                        if (focused &&
                            (_tray == CompactQuickAddTray.project ||
                                _tray == CompactQuickAddTray.focus)) {
                          widget.onTrayDockChanged?.call(false);
                        }
                      },
                      child: _trayContent(
                        context,
                        details,
                        parsed,
                        schedule,
                        selectedProject,
                        snapshot,
                        priority,
                        estimate,
                        viewState,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  ProjectItem? _selectedProject(
    List<ProjectItem> projects,
    String? parsedName,
  ) {
    final id = widget.projectId;
    if (parsedName != null) {
      for (final project in projects) {
        if (project.name.toLowerCase() == parsedName.toLowerCase()) return project;
      }
    }
    if (id != null) {
      for (final project in projects) {
        if (project.id == id) return project;
      }
    }
    return projects.where((project) => project.id == inboxProjectId).firstOrNull;
  }

  String _projectLabel(
    BuildContext context,
    ProjectItem? project,
    KanbanBoardSnapshot? snapshot,
    String? statusId,
  ) {
    final name = project?.displayName(context.l10n) ?? context.l10n.navInbox;
    if (snapshot == null ||
        statusId == null ||
        statusId.startsWith(projectKanbanUnassignedStatusPrefix)) {
      return name;
    }
    for (final status in snapshot.statuses) {
      if (status.id == statusId) return '$name · ${_statusName(context, status)}';
    }
    return name;
  }

  String _statusName(BuildContext context, KanbanStatus status) {
    if (status.id.startsWith(projectKanbanUnassignedStatusPrefix)) {
      return Localizations.localeOf(context).languageCode == 'zh'
          ? '未分组'
          : 'Unassigned';
    }
    return status.name;
  }

  Widget _chips(
    BuildContext context, {
    required TaskSchedule? schedule,
    required DateTime now,
    required String projectLabel,
    required ProjectItem? selectedProject,
    required bool hasProjectSelection,
    required int priority,
    required int? estimate,
  }) {
    final colors = context.appColors;
    final chips = <Widget>[
      if (schedule != null)
        _chip(
          context,
          _scheduleLabel(context, schedule, now),
          CompactQuickAddTray.date,
          colors.success,
          leading: const Icon(LucideIcons.calendar, size: 14),
        ),
      if (hasProjectSelection)
        _chip(
          context,
          projectLabel,
          CompactQuickAddTray.project,
          colors.info,
          leading: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: selectedProject == null
                  ? colors.info
                  : projectColorValue(effectiveProjectColor(selectedProject)),
              shape: BoxShape.circle,
            ),
          ),
        ),
      if (priority < 4)
        _chip(
          context,
          'P$priority',
          CompactQuickAddTray.priority,
          colors.quickAddTokenColor(
            QuickAddTokenKind.priority,
            priority: priority,
          ),
        ),
      if (estimate != null && estimate > 0)
        _chip(
          context,
          context.l10n.quickAddEstimatedPomodoros(estimate),
          CompactQuickAddTray.focus,
          colors.accent,
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
      child: Wrap(spacing: 6, runSpacing: 6, children: chips),
    );
  }

  Widget _chip(
    BuildContext context,
    String label,
    CompactQuickAddTray tray,
    Color color, {
    Widget? leading,
  }) {
    final colors = context.appColors;
    final foreground = colors.quickAddStyle(color).color ?? color;
    return Tooltip(
      message: label,
      child: InkWell(
        key: Key('quick-add-chip-${tray.name}'),
        borderRadius: BorderRadius.circular(8),
        onTap: widget.enabled ? () => _openTray(tray) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: tray == CompactQuickAddTray.focus
                ? colors.accentTint
                : colors.quickAddBackground(color),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: foreground),
                  child: leading,
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(
    BuildContext context, {
    required TaskSchedule? schedule,
    required String projectLabel,
    required int priority,
    required int? estimate,
  }) {
    final colors = context.appColors;
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _toolButton(
                    context,
                    CompactQuickAddTray.date,
                    LucideIcons.calendar,
                    l10n.taskSchedule,
                    dot: schedule != null,
                  ),
                  _toolButton(
                    context,
                    CompactQuickAddTray.project,
                    LucideIcons.folder,
                    '${l10n.kanbanProjectField}: $projectLabel',
                  ),
                  _toolButton(
                    context,
                    CompactQuickAddTray.priority,
                    LucideIcons.flag,
                    l10n.priority(priority),
                    color: colors.quickAddTokenColor(
                      QuickAddTokenKind.priority,
                      priority: priority,
                    ),
                  ),
                  _toolButton(
                    context,
                    CompactQuickAddTray.focus,
                    LucideIcons.timer,
                    l10n.quickAddFocusEstimate,
                    dot: (estimate ?? 0) > 0,
                  ),
                  _toolButton(
                    context,
                    CompactQuickAddTray.comment,
                    LucideIcons.messageSquare,
                    l10n.taskComment,
                    dot: widget.commentHasContent,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          widget.submit,
        ],
      ),
    );
  }

  Widget _toolButton(
    BuildContext context,
    CompactQuickAddTray tray,
    IconData icon,
    String label, {
    bool dot = false,
    Color? color,
  }) {
    final colors = context.appColors;
    final comment = tray == CompactQuickAddTray.comment;
    final active = comment ? widget.commentExpanded : _tray == tray;
    final glyph = Icon(
      icon,
      size: 21,
      color: active ? colors.accent : color ?? colors.secondaryText,
    );
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: active,
        child: InkWell(
          key: comment
              ? const Key('quick-add-comment-toggle')
              : Key('quick-add-compact-${tray.name}'),
          borderRadius: BorderRadius.circular(10),
          onTap: !widget.enabled
              ? null
              : comment
              ? widget.onCommentToggle
              : () => _openTray(tray),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? colors.accentTint : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: dot
                  ? Badge(
                      backgroundColor: colors.accent,
                      smallSize: 6,
                      child: glyph,
                    )
                  : glyph,
            ),
          ),
        ),
      ),
    );
  }

  Widget _trayContent(
    BuildContext context,
    QuickAddDetailsViewModel details,
    ParsedQuickAdd parsed,
    TaskSchedule? schedule,
    ProjectItem? selectedProject,
    KanbanBoardSnapshot? snapshot,
    int priority,
    int? estimate,
    QuickAddDetailsState viewState,
  ) {
    return switch (_tray!) {
      CompactQuickAddTray.date => _dateTray(context, details, schedule),
      CompactQuickAddTray.project => _projectTray(
        context,
        details,
        selectedProject,
        snapshot,
        viewState.projects,
      ),
      CompactQuickAddTray.priority => _priorityTray(context, priority),
      CompactQuickAddTray.focus => QuickAddFocusEstimateChip(
        estimate: estimate,
        manual: parsed.estimatedFocusIntervals != null,
        workSeconds: viewState.focusPreset?.workSeconds,
        enabled: widget.enabled,
        touchTargets: true,
        forceExpanded: true,
        onChanged: (count) => _edit(
          details,
          {QuickAddTokenKind.focusEstimate},
          count == null ? null : '${count}p',
        ),
      ),
      CompactQuickAddTray.comment => const SizedBox.shrink(),
    };
  }

  Widget _dateTray(
    BuildContext context,
    QuickAddDetailsViewModel details,
    TaskSchedule? schedule,
  ) {
    final colors = context.appColors;
    final now = details.now().toLocal();
    final month = _visibleMonth ?? DateTime(now.year, now.month);
    final offset = month.weekday % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final locale = context.l10n.localeName;
    final title = month.year == now.year
        ? _zhOrEnglish(
            context,
            '${month.month}月',
            DateFormat.MMM(locale).format(month),
          )
        : _zhOrEnglish(
            context,
            '${month.year}年 ${month.month}月',
            DateFormat.yMMM(locale).format(month),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.primaryText,
                ),
              ),
            ),
            _monthButton(context, month, -1),
            const SizedBox(width: 6),
            _monthButton(context, month, 1),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          key: const Key('quick-add-weekdays'),
          children: [
            for (final label in _weekLabels(context))
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: colors.mutedText),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var start = 1 - offset; start <= days; start += 7)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                for (var day = start; day < start + 7; day++)
                  Expanded(
                    child: day < 1 || day > days
                        ? const SizedBox.shrink()
                        : _calendarDay(
                            context,
                            DateTime(month.year, month.month, day),
                            now,
                            details,
                            schedule,
                          ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        _timeCard(context, details, schedule),
        if (schedule != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: widget.enabled
                ? () {
                    if (!widget.controller.value.composing.isCollapsed) return;
                    if (widget.defaultDate != null) {
                      widget.onClearDefaultDate?.call();
                    }
                    _edit(details, quickAddSchedulingKinds, null);
                  }
                : null,
            child: Text(context.l10n.clearDate),
          ),
      ],
    );
  }

  Widget _monthButton(BuildContext context, DateTime month, int step) {
    final colors = context.appColors;
    return Tooltip(
      message: step < 0 ? context.l10n.previousMonth : context.l10n.nextMonth,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: widget.enabled
            ? () => setState(
                () => _visibleMonth = DateTime(month.year, month.month + step),
              )
            : null,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            step < 0 ? LucideIcons.chevronLeft : LucideIcons.chevronRight,
            size: 16,
            color: colors.secondaryText,
          ),
        ),
      ),
    );
  }

  List<String> _weekLabels(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    return [for (var i = 0; i < 7; i++) material.narrowWeekdays[i]];
  }

  Widget _calendarDay(
    BuildContext context,
    DateTime date,
    DateTime now,
    QuickAddDetailsViewModel details,
    TaskSchedule? schedule,
  ) {
    final colors = context.appColors;
    final selected = DateUtils.isSameDay(schedule?.displayDate, date);
    final today = DateUtils.isSameDay(now, date);
    return Semantics(
      selected: selected,
      button: true,
      label: MaterialLocalizations.of(context).formatFullDate(date),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: widget.enabled
            ? () => _setSchedule(
                details,
                date,
                schedule?.isTimed == true ? _timeDraft : null,
                schedule?.duration,
              )
            : null,
        child: Center(
          child: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? colors.accentFill : Colors.transparent,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: today || selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? colors.onAccent
                      : today
                      ? colors.accent
                      : colors.primaryText,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _setSchedule(
    QuickAddDetailsViewModel details,
    DateTime date,
    TimeOfDay? time,
    Duration? duration,
  ) {
    final start = time == null
        ? null
        : DateTime(date.year, date.month, date.day, time.hour, time.minute);
    final schedule = start == null
        ? TaskSchedule.allDay(date)
        : TaskSchedule.timed(
            start: start,
            end: start.add(duration ?? details.defaultTimedBlockDuration),
          );
    _edit(details, quickAddSchedulingKinds, quickAddScheduleToken(schedule));
  }

  Widget _timeCard(
    BuildContext context,
    QuickAddDetailsViewModel details,
    TaskSchedule? schedule,
  ) {
    final colors = context.appColors;
    final timed = schedule?.isTimed == true;
    final allDay = Localizations.localeOf(context).languageCode == 'en'
        ? 'All day'
        : context.l10n.allDay;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        key: const Key('quick-add-time-card'),
        borderRadius: BorderRadius.circular(14),
        onTap: widget.enabled
            ? () async {
                final time = await showCompactTimeWheelDialog(
                  context,
                  initialTime: _timeDraft,
                );
                if (!mounted || time == null) return;
                _setSchedule(
                  details,
                  schedule?.displayDate ?? details.now().toLocal(),
                  time,
                  schedule?.duration,
                );
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                LucideIcons.clock,
                size: 18,
                color: timed ? colors.accent : colors.secondaryText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  compactTimeLabel(context),
                  style: TextStyle(
                    color: timed ? colors.accent : colors.primaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    timed ? compactTimeText(_timeDraft) : allDay,
                    style: TextStyle(
                      color: timed ? colors.accent : colors.secondaryText,
                      fontSize: 14,
                      fontWeight: timed ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              if (schedule != null && schedule.isTimed)
                IconButton(
                  tooltip: allDay,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  padding: EdgeInsets.zero,
                  onPressed: widget.enabled
                      ? () => _setSchedule(
                          details,
                          schedule.displayDate,
                          null,
                          null,
                        )
                      : null,
                  icon: Icon(LucideIcons.x, size: 16, color: colors.secondaryText),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _scheduleLabel(
    BuildContext context,
    TaskSchedule schedule,
    DateTime now,
  ) {
    final day = schedule.displayDate;
    final today = now.toLocal();
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final locale = context.l10n.localeName;
    final date = DateUtils.isSameDay(day, today)
        ? context.l10n.today
        : DateUtils.isSameDay(day, tomorrow)
        ? context.l10n.tomorrow
        : AppDateFormatter.of(context).format(
            day,
            automatic: () => DateFormat(
              _zhOrEnglish(
                context,
                day.year == today.year ? 'M月d日 E' : 'y年M月d日 E',
                day.year == today.year ? 'MMM d E' : 'MMM d y E',
              ),
              locale,
            ).format(day),
          );
    return schedule.isTimed ? '$date ${compactTimeText(_timeDraft)}' : date;
  }

  Widget _projectTray(
    BuildContext context,
    QuickAddDetailsViewModel details,
    ProjectItem? selectedProject,
    KanbanBoardSnapshot? snapshot,
    List<ProjectItem> projects,
  ) {
    final colors = context.appColors;
    final l10n = context.l10n;
    final matches = quickAddProjectOptions(
      projects,
      _search.text,
      displayName: (project) => project.displayName(l10n),
    );
    void choose(ProjectItem project, String token) {
      if (!_search.value.composing.isCollapsed ||
          !widget.controller.value.composing.isCollapsed) {
        return;
      }
      _edit(details, {QuickAddTokenKind.project}, token);
      if (project.id != selectedProject?.id) widget.onKanbanStatusChanged(null);
    }

    OutlineInputBorder outline(Color color) => OutlineInputBorder(
      borderSide: BorderSide(color: color),
      borderRadius: BorderRadius.circular(9),
    );
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent || !_search.value.composing.isCollapsed) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _openTray(CompactQuickAddTray.project);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          node.enclosingScope?.nextFocus();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          node.enclosingScope?.previousFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: math.max(36, MediaQuery.textScalerOf(context).scale(13) + 12),
            child: TextField(
              key: const Key('quick-add-project-search'),
              controller: _search,
              enabled: widget.enabled,
              style: TextStyle(fontSize: 13, color: colors.primaryText),
              decoration: InputDecoration(
                hintText: l10n.searchProjects,
                isDense: true,
                filled: true,
                fillColor: colors.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                enabledBorder: outline(colors.border),
                focusedBorder: outline(colors.accent),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                for (final project in matches) {
                  final token = details.projectToken(project.name);
                  if (token != null) {
                    choose(project, token);
                    break;
                  }
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 158),
            child: SingleChildScrollView(
              key: const Key('quick-add-project-list'),
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (matches.isEmpty)
                    Text(l10n.noProjects, style: TextStyle(color: colors.mutedText)),
                  for (final project in matches) ...[
                    if (project != matches.first) const SizedBox(height: 3),
                    _projectRow(
                      context,
                      project,
                      project.id == selectedProject?.id,
                      details.projectToken(project.name),
                      choose,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (snapshot != null) ...[
            const SizedBox(height: 10),
            Text(
              _zhOrEnglish(context, '所属分组（可选）', 'Group (optional)'),
              style: TextStyle(fontSize: 12, color: colors.secondaryText),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final status in snapshot.statuses) _group(context, status),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _projectRow(
    BuildContext context,
    ProjectItem project,
    bool selected,
    String? token,
    void Function(ProjectItem, String) choose,
  ) {
    final colors = context.appColors;
    final name = project.displayName(context.l10n);
    return Tooltip(
      message: token == null ? context.l10n.quickAddProjectNameUnsupported : name,
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: widget.enabled && token != null ? () => choose(project, token) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? colors.quickAddBackground(colors.info) : colors.surface,
              border: Border.all(color: selected ? colors.info : Colors.transparent),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                if (project.id == inboxProjectId)
                  Icon(LucideIcons.inbox, size: 16, color: colors.info)
                else
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: projectColorValue(effectiveProjectColor(project)),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: token == null ? colors.mutedText : colors.primaryText,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (selected) Icon(LucideIcons.check, size: 16, color: colors.info),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(BuildContext context, KanbanStatus status) {
    final colors = context.appColors;
    final id = status.id.startsWith(projectKanbanUnassignedStatusPrefix)
        ? null
        : status.id;
    final selected = id == widget.kanbanStatusId || status.id == widget.kanbanStatusId;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: widget.enabled ? () => widget.onKanbanStatusChanged(id) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? colors.accentTint : colors.surface,
            border: Border.all(color: selected ? colors.accent : colors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            _statusName(context, status),
            style: TextStyle(
              fontSize: 12,
              color: selected ? colors.accent : colors.primaryText,
            ),
          ),
        ),
      ),
    );
  }

  Widget _priorityTray(BuildContext context, int priority) => Column(
    children: [
      for (var value = 1; value <= 4; value++) ...[
        if (value > 1) const SizedBox(height: 6),
        _CompactPriorityOption(
          priority: value,
          selected: priority == value,
          enabled: widget.enabled,
          onPressed: () {
            final details = ref.read(quickAddDetailsViewModelProvider.notifier);
            _edit(details, {QuickAddTokenKind.priority}, 'p$value');
          },
        ),
      ],
    ],
  );

  void _edit(
    QuickAddDetailsViewModel details,
    Set<QuickAddTokenKind> kinds,
    String? token,
  ) {
    if (!widget.enabled) return;
    final current = widget.controller.value;
    final next = rewriteQuickAddMetadata(
      current,
      details.analyze(
        current.text,
        now: details.now(),
        defaultDate: widget.defaultDate,
        includeInvalidScheduling: true,
      ),
      kinds,
      token,
    );
    if (next != current) {
      widget.controller.value = next;
      widget.onChanged();
    }
  }

  String _zhOrEnglish(BuildContext context, String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
}

class _CompactPriorityOption extends StatelessWidget {
  const _CompactPriorityOption({
    required this.priority,
    required this.selected,
    required this.enabled,
    required this.onPressed,
  });

  final int priority;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = colors.quickAddTokenColor(
      QuickAddTokenKind.priority,
      priority: priority,
    );
    final l10n = context.l10n;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final subtitle = switch (priority) {
      1 => zh ? '紧急且重要' : l10n.priorityUrgent,
      2 => zh ? '重要不紧急' : l10n.priorityHigh,
      3 => zh ? '中等优先级' : l10n.priorityNormal,
      _ => zh ? '无优先级' : l10n.priorityLow,
    };
    return Semantics(
      selected: selected,
      button: true,
      label: l10n.priority(priority),
      child: InkWell(
        key: Key('quick-add-priority-$priority'),
        onTap: enabled ? onPressed : null,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? colors.accentTint : colors.surface,
            border: Border.all(color: selected ? colors.accent : colors.border),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.quickAddBackground(color),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(LucideIcons.flag, color: color, size: 17),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'P$priority',
                      style: TextStyle(
                        color: colors.primaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: colors.secondaryText),
                    ),
                  ],
                ),
              ),
              if (selected) Icon(LucideIcons.check, color: colors.accent, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
