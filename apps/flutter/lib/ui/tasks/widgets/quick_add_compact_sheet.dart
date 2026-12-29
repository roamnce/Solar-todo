import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;

import 'package:pomodoist/domain/models/planning/quick_add_parser.dart';
import 'package:pomodoist/domain/models/tasks/project_colors.dart';
import 'package:pomodoist/domain/models/tasks/task_focus_estimate.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/localization/app_date_formatter.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/core/widgets/app_date_time_picker.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_details_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_metadata_edit.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_text_controller.dart';
import 'package:pomodoist/ui/tasks/widgets/project_localizations.dart';
import 'package:pomodoist/ui/tasks/widgets/project_color_picker.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_focus_estimate.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_project_picker.dart';

enum CompactQuickAddTray { date, project, priority, focus, comment }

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
    required this.onExpand,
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
  final VoidCallback? onExpand;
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

  void _openTray(CompactQuickAddTray tray) {
    if (!widget.enabled) return;
    FocusScope.of(context).unfocus();
    if (!widget.expanded) widget.onExpand?.call();
    setState(() => _tray = _tray == tray ? null : tray);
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
        final schedule = parsed.schedule ??
            (parsed.dueDate == null && !parsed.hasInvalidExplicitDate
                ? (widget.defaultDate == null
                      ? null
                      : TaskSchedule.allDay(widget.defaultDate!))
                : null);
        final scheduleMonth = schedule == null
            ? null
            : DateTime(schedule.displayDate.year, schedule.displayDate.month);
        if (!_sameMonth(_lastScheduleMonth, scheduleMonth)) {
          _lastScheduleMonth = scheduleMonth;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _visibleMonth = scheduleMonth);
          });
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
        final needsKanban = selectedProject != null &&
            selectedProject.id != inboxProjectId &&
            (_tray == CompactQuickAddTray.project ||
                widget.kanbanStatusId != null);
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
        if (!needsKanban) return panel(null);
        return Consumer(
          builder: (context, ref, _) {
            AsyncValue<KanbanBoardSnapshot>? boardValue;
            try {
              boardValue = ref.watch(
                kanbanScreenBoardProvider(selectedProject.id),
              );
            } catch (_) {
              boardValue = null;
            }
            final board = boardValue?.value;
            final snapshot = board == null
                ? null
                : projectKanbanSnapshot(board, selectedProject.id);
            return panel(snapshot);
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
    return Column(
          mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.header,
            Flexible(
              fit: widget.expanded ? FlexFit.tight : FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    widget.input,
                    if (widget.commentExpanded && widget.comment != null)
                      widget.comment!,
                    _chips(
                      context,
                      schedule: schedule,
                      projectLabel: projectLabel,
                      selectedProject: selectedProject,
                      hasProjectSelection: selectedProject != null &&
                          (selectedProject.id != inboxProjectId ||
                              parsed.project != null ||
                              widget.projectId != null),
                      priority: priority,
                      estimate: estimate,
                    ),
                    if (_tray != null)
                      _trayContent(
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
                  ],
                ),
              ),
            ),
            _toolbar(
              context,
              schedule: schedule,
              hasProject: selectedProject != null &&
                  selectedProject.id != inboxProjectId,
              projectLabel: projectLabel,
              priority: priority,
              estimate: estimate,
            ),
          ],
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
    if (snapshot == null || statusId == null) return name;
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
    required String projectLabel,
    required ProjectItem? selectedProject,
    required bool hasProjectSelection,
    required int priority,
    required int? estimate,
  }) {
    final chips = <Widget>[
      if (schedule != null)
        _chip(
          context,
          icon: LucideIcons.calendar,
          label: _scheduleLabel(context, schedule),
          tray: CompactQuickAddTray.date,
          color: context.appColors.quickAddTokenColor(QuickAddTokenKind.date),
        ),
      if (hasProjectSelection)
        _chip(
          context,
          icon: LucideIcons.folder,
          label: projectLabel,
          tray: CompactQuickAddTray.project,
          color: context.appColors.quickAddTokenColor(QuickAddTokenKind.project),
          tooltip: projectLabel,
          leading: selectedProject == null
              ? null
              : Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: projectColorValue(effectiveProjectColor(selectedProject)),
                    shape: BoxShape.circle,
                  ),
                ),
        ),
      if (priority < 4)
        _chip(
          context,
          icon: LucideIcons.flag,
          label: 'P$priority',
          tray: CompactQuickAddTray.priority,
          color: context.appColors.quickAddTokenColor(
            QuickAddTokenKind.priority,
            priority: priority,
          ),
        ),
      if (estimate != null && estimate > 0)
        _chip(
          context,
          icon: LucideIcons.timer,
          label: context.l10n.quickAddEstimatedPomodoros(estimate),
          tray: CompactQuickAddTray.focus,
          color: context.appColors.quickAddTokenColor(
            QuickAddTokenKind.focusEstimate,
          ),
        ),
    ];
    if (chips.isEmpty) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Wrap(spacing: 8, runSpacing: 8, children: chips),
    );
  }

  Widget _chip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required CompactQuickAddTray tray,
    required Color color,
    Widget? leading,
    String? tooltip,
  }) {
    final colors = context.appColors;
    return Tooltip(
      message: tooltip ?? label,
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openTray(tray),
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.quickAddBackground(color),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.quickAddBorder(color)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading ?? Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _toolbar(
    BuildContext context, {
    required TaskSchedule? schedule,
    required bool hasProject,
    required String projectLabel,
    required int priority,
    required int? estimate,
  }) {
    final colors = context.appColors;
    final priorityColor = colors.quickAddTokenColor(
      QuickAddTokenKind.priority,
      priority: priority,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _toolButton(context, CompactQuickAddTray.date, LucideIcons.calendar,
                      context.l10n.taskSchedule, schedule != null),
                  _toolButton(context, CompactQuickAddTray.project, LucideIcons.folder,
                      '${context.l10n.kanbanProjectField}: $projectLabel', hasProject),
                  _toolButton(context, CompactQuickAddTray.priority, LucideIcons.flag,
                      context.l10n.priority(priority), priority < 4, color: priorityColor),
                  _toolButton(context, CompactQuickAddTray.focus, LucideIcons.timer,
                      context.l10n.quickAddFocusEstimate, estimate != null),
                  _toolButton(context, CompactQuickAddTray.comment, LucideIcons.messageSquare,
                      context.l10n.taskComment,
                      widget.commentExpanded || widget.commentHasContent),
                ],
              ),
            ),
            const SizedBox(width: 8),
            widget.submit,
          ],
        ),
      ),
    );
  }

  Widget _toolButton(
    BuildContext context,
    CompactQuickAddTray tray,
    IconData icon,
    String label,
    bool active, {
    Color? color,
  }) {
    final colors = context.appColors;
    final foreground = color ?? colors.primaryText;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: Material(
          color: active ? colors.quickAddBackground(foreground) : colors.surfaceTint,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            key: tray == CompactQuickAddTray.comment
                ? const Key('quick-add-comment-toggle')
                : Key('quick-add-compact-${tray.name}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              if (tray == CompactQuickAddTray.comment) {
                FocusScope.of(context).unfocus();
                if (_tray != null) setState(() => _tray = null);
                widget.onCommentToggle();
              } else {
                _openTray(tray);
              }
            },
            child: SizedBox.square(
              dimension: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 21, color: foreground),
                  if (tray == CompactQuickAddTray.comment &&
                      widget.commentHasContent)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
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
    final tray = _tray!;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appColors.surfaceTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.appColors.border),
      ),
      child: switch (tray) {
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
      },
    );
  }

  Widget _dateTray(
    BuildContext context,
    QuickAddDetailsViewModel details,
    TaskSchedule? schedule,
  ) {
    final current = schedule?.displayDate;
    final month = _visibleMonth ??
        DateTime((current ?? details.now()).year, (current ?? details.now()).month);
    final first = DateTime(month.year, month.month, 1);
    final start = first.subtract(Duration(days: first.weekday % 7));
    final formatter = AppDateFormatter.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _dateTitle(context),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            IconButton(
              tooltip: context.l10n.previousMonth,
              onPressed: () => setState(
                () => _visibleMonth = DateTime(month.year, month.month - 1),
              ),
              icon: const Icon(LucideIcons.chevronLeft, size: 18),
            ),
            Text(formatter.format(first), style: Theme.of(context).textTheme.labelMedium),
            IconButton(
              tooltip: context.l10n.nextMonth,
              onPressed: () => setState(
                () => _visibleMonth = DateTime(month.year, month.month + 1),
              ),
              icon: const Icon(LucideIcons.chevronRight, size: 18),
            ),
          ],
        ),
        Row(
          children: [
            for (final label in _weekLabels(context))
              Expanded(
                child: Center(
                  child: Text(label, style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var week = 0; week < 6; week++)
          Row(
            children: [
              for (var day = 0; day < 7; day++)
                Expanded(
                  child: _calendarDay(
                    context,
                    start.add(Duration(days: week * 7 + day)),
                    current,
                    month,
                    details,
                    schedule,
                  ),
                ),
            ],
          ),
        const Divider(height: 20),
        Row(
          children: [
            const Icon(LucideIcons.clock, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(context.l10n.quickAddChangeTime)),
            AppDateTimePicker(
              bottomAligned: true,
              builder: (context, picker) => TextButton(
                onPressed: widget.enabled
                    ? () async {
                        final time = await picker.pickTime(
                          initialTime: TimeOfDay.fromDateTime(
                            schedule?.start?.toLocal() ?? details.now(),
                          ),
                        );
                        if (time == null || !mounted) return;
                        final date = schedule?.displayDate ?? details.now();
                        final start = DateTime(
                          date.year,
                          date.month,
                          date.day,
                          time.hour,
                          time.minute,
                        );
                        _edit(
                          details,
                          quickAddSchedulingKinds,
                          quickAddScheduleToken(
                            TaskSchedule.timed(
                              start: start,
                              end: start.add(
                                schedule?.duration ?? details.defaultTimedBlockDuration,
                              ),
                            ),
                          ),
                        );
                      }
                    : null,
                child: Text(
                  schedule?.isTimed == true
                      ? TimeOfDay.fromDateTime(schedule!.start!.toLocal()).format(context)
                      : context.l10n.allDay,
                ),
              ),
            ),
            if (schedule?.isTimed == true)
              IconButton(
                tooltip: context.l10n.allDay,
                onPressed: () => _edit(
                  details,
                  quickAddSchedulingKinds,
                  quickAddScheduleToken(TaskSchedule.allDay(schedule!.displayDate)),
                ),
                icon: const Icon(LucideIcons.x, size: 18),
              ),
          ],
        ),
        if (schedule != null)
          TextButton.icon(
            onPressed: () => _edit(details, quickAddSchedulingKinds, null),
            icon: const Icon(LucideIcons.trash2, size: 16),
            label: Text(_zhOrEnglish(context, '清除日期', 'Clear date')),
          ),
      ],
    );
  }

  Widget _calendarDay(
    BuildContext context,
    DateTime date,
    DateTime? selected,
    DateTime month,
    QuickAddDetailsViewModel details,
    TaskSchedule? schedule,
  ) {
    final today = DateUtils.dateOnly(details.now());
    final isSelected = selected != null && DateUtils.isSameDay(selected, date);
    final isToday = DateUtils.isSameDay(today, date);
    final inMonth = date.month == month.month;
    final color = isSelected ? context.appColors.onAccent : context.appColors.primaryText;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: isSelected
            ? context.appColors.accent
            : isToday
            ? context.appColors.accentTint
            : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.enabled
              ? () {
                  final start = schedule?.start?.toLocal();
                  final next = start == null
                      ? TaskSchedule.allDay(date)
                      : TaskSchedule.timed(
                          start: DateTime(
                            date.year,
                            date.month,
                            date.day,
                            start.hour,
                            start.minute,
                          ),
                          end: DateTime(
                            date.year,
                            date.month,
                            date.day,
                            start.hour,
                            start.minute,
                          ).add(schedule?.duration ?? details.defaultTimedBlockDuration),
                        );
                  _edit(details, quickAddSchedulingKinds, quickAddScheduleToken(next));
                }
              : null,
          child: SizedBox(
            height: 36,
            child: Center(
              child: Text(
                '${date.day}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: inMonth ? color : context.appColors.secondaryText.withValues(alpha: .45),
                  fontWeight: isToday || isSelected ? FontWeight.w700 : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<String> _weekLabels(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    return [for (var day = DateTime.sunday; day <= DateTime.saturday; day++) material.narrowWeekdays[day % 7]];
  }

  bool _sameMonth(DateTime? first, DateTime? second) =>
      first?.year == second?.year && first?.month == second?.month;

  String _dateTitle(BuildContext context) =>
      _zhOrEnglish(context, '日期与时间', context.l10n.taskSchedule);

  Widget _projectTray(
    BuildContext context,
    QuickAddDetailsViewModel details,
    ProjectItem? selectedProject,
    KanbanBoardSnapshot? snapshot,
    List<ProjectItem> projects,
  ) {
    final selectedId = selectedProject?.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuickAddProjectPicker(
          projects: projects,
          selectedProjectId: selectedId,
          touchTargets: true,
          maxHeight: math.min(280, MediaQuery.sizeOf(context).height * .35),
          projectToken: details.projectToken,
          onClose: () => setState(() => _tray = null),
          onSelected: (token) {
            _edit(details, {QuickAddTokenKind.project}, token);
            widget.onKanbanStatusChanged(null);
          },
        ),
        if (selectedProject != null &&
            selectedProject.id != inboxProjectId &&
            snapshot != null) ...[
          const Divider(height: 20),
          Text(
            _zhOrEnglish(context, '所属分组（可选）', 'Group (optional)'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final status in snapshot.statuses)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(_statusName(context, status)),
                      selected: _statusSelected(status),
                      onSelected: widget.enabled
                          ? (_) {
                              final synthetic = status.id.startsWith(
                                projectKanbanUnassignedStatusPrefix,
                              );
                              widget.onKanbanStatusChanged(
                                synthetic ? null : status.id,
                              );
                            }
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  bool _statusSelected(KanbanStatus status) {
    if (status.id.startsWith(projectKanbanUnassignedStatusPrefix)) {
      return widget.kanbanStatusId == null;
    }
    return widget.kanbanStatusId == status.id;
  }

  Widget _priorityTray(BuildContext context, int priority) => Column(
    children: [
      for (var value = 1; value <= 4; value++)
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

  String _scheduleLabel(BuildContext context, TaskSchedule schedule) {
    final date = AppDateFormatter.of(context).format(schedule.displayDate);
    if (!schedule.isTimed || schedule.start == null) return date;
    return '$date · ${TimeOfDay.fromDateTime(schedule.start!.toLocal()).format(context)}';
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
    final title = switch (priority) {
      1 => context.l10n.priorityUrgent,
      2 => context.l10n.priorityHigh,
      3 => context.l10n.priorityNormal,
      _ => context.l10n.priorityLow,
    };
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: enabled ? onPressed : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? colors.quickAddBackground(color) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.quickAddBackground(color),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(LucideIcons.flag, color: color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'P$priority · $title',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              if (selected) Icon(LucideIcons.check, color: color, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
