import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/widgets/compact_shell_layout.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/tasks/widgets/compact_scope_kanban_view.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_view.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (usesCompactMobileLayout(context)) {
      const query = TaskQuery.inbox();
      final tasks = ref.watch(taskScopeTasksProvider(query));
      final completed = ref.watch(
        taskScopeTasksProvider(const TaskQuery.completed()),
      );
      return CompactScopeKanbanView(
        scopeKey: 'inbox',
        title: l10n.navInbox,
        tasks: tasks.value ?? const <TaskItem>[],
        taskState: tasks,
        completedTasks: (completed.value ?? const <TaskItem>[])
            .where((task) => task.projectId == inboxProjectId && task.dueDate == null)
            .toList(growable: false),
        onRetryTasks: () => retryTaskScopeQuery(ref, query),
      );
    }
    return TaskListView(
      title: l10n.navInbox,
      query: const TaskQuery.inbox(),
      showQuickAdd: false,
    );
  }
}
