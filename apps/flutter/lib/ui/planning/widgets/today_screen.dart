import 'package:flutter/material.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/ui/core/widgets/compact_shell_layout.dart';
import 'package:pomodoist/ui/tasks/view_models/task_branch_rows.dart';
import 'package:pomodoist/ui/tasks/view_models/task_branch_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pomodoist/ui/core/localization/formatters.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/planning/view_models/today_view_model.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/widgets/action_feedback.dart';
import 'package:pomodoist/ui/tasks/widgets/compact_scope_kanban_view.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_item.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_view.dart';
import 'package:pomodoist/ui/tasks/widgets/task_selection_region.dart';
import 'package:pomodoist/ui/tasks/widgets/task_scope_options_sheet.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewState = ref.watch(todayViewModelProvider);
    final today = viewState.day;
    final l10n = context.l10n;
    final query = TaskQuery(kind: TaskQueryKind.today, now: today);
    final hasCompleted = viewState.hasCompleted;
    final compact = usesCompactMobileLayout(context);
    if (compact) {
      final tasks = ref.watch(taskScopeTasksProvider(query));
      final completed = ref.watch(completedTodayViewModelProvider(today));
      final open = tasks.value ?? const <TaskItem>[];
      final overdue = <TaskItem>[];
      final current = <TaskItem>[];
      for (final task in open) {
        if (task.isDeleted || task.isCompleted) continue;
        if (task.dueDate?.isBefore(today) ?? false) {
          overdue.add(task);
        } else {
          current.add(task);
        }
      }
      return CompactScopeKanbanView(
        scopeKey: 'today',
        title: l10n.navToday,
        tasks: current,
        taskState: tasks,
        completedTasks: completed,
        overdueTasks: overdue,
        today: today,
        onRescheduleOverdue: overdue.isEmpty
            ? null
            : () async {
                final result = await ref
                    .read(todayViewModelProvider.notifier)
                    .rescheduleOverdueToToday(overdue, today);
                if (!context.mounted) return;
                showActionFeedback(
                  context,
                  message: taskScopeLocalized(
                    context,
                    '已顺延 ${result.moved} 项，失败 ${result.failed} 项',
                    'Rescheduled ${result.moved}, failed ${result.failed}',
                  ),
                  icon: result.failed == 0
                      ? LucideIcons.check
                      : LucideIcons.circleAlert,
                );
              },
        onRetryTasks: () => retryTaskScopeQuery(ref, query),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: TaskListView(
          title: l10n.navToday,
          subtitle: MaterialLocalizations.of(context).formatFullDate(today),
          query: query,
          emptyMessage: hasCompleted ? l10n.todayEmptyCompletedTitle : null,
          emptyDescription: hasCompleted
              ? l10n.todayEmptyCompletedDescription
              : null,
          headerAddon: _TodayContext(query: query),
          footerAddon: _CompletedToday(day: today),
        ),
      ),
    );
  }
}

class _TodayContext extends ConsumerWidget {
  const _TodayContext({required this.query});

  final TaskQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewState = ref.watch(todayContextViewModelProvider(query));
    final showSummary = viewState.showSummary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showSummary)
          Text(
            context.l10n.todayTaskSummary(
              viewState.tasks,
              viewState.plannedIntervals,
              formatFocusTime(context, viewState.focusSeconds),
            ),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.appColors.secondaryText,
            ),
          ),
      ],
    );
  }
}

class _CompletedToday extends ConsumerStatefulWidget {
  const _CompletedToday({required this.day});
  final DateTime day;
  @override
  ConsumerState<_CompletedToday> createState() => _CompletedTodayState();
}

class _CompletedTodayState extends ConsumerState<_CompletedToday> {
  bool _expanded = false;
  @override
  void didUpdateWidget(covariant _CompletedToday oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) _expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final tasks = ref.watch(completedTodayViewModelProvider(day));
    const scope = 'today:completed';
    final expansion = ref.watch(taskBranchViewModelProvider(scope));
    final data = ref.watch(taskHierarchyViewModelProvider);
    final rows = visibleTaskRows(
      data.byId.values.toList(),
      tasks,
      expansion: expansion,
    );
    if (tasks.isEmpty) {
      return const SizedBox.shrink();
    }
    return TaskSelectionRegion(
      scopeKey: ('completed-today', day),
      shrinkWrap: true,
      visibleTasks: _expanded
          ? rows.map((row) => row.task)
          : const <TaskItem>[],
      child: ExpansionTile(
        key: ValueKey(day),
        title: Text(context.l10n.todayCompletedTasks(tasks.length)),
        initiallyExpanded: false,
        onExpansionChanged: (value) => setState(() => _expanded = value),
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0)
              TaskListDivider(
                previousDepth: rows[index - 1].depth,
                previousRow: rows[index - 1],
                nextDepth: rows[index].depth,
                nextRow: rows[index],
              ),
            TaskListItem(
              key: ValueKey(rows[index].task.id),
              task: rows[index].task,
              hierarchy: rows[index],
              branchScope: scope,
              depth: rows[index].displayDepth,
            ),
          ],
        ],
      ),
    );
  }
}
