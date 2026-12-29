import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/domain/models/tasks/project_colors.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/task_item_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/task_branch_rows.dart';
import 'package:pomodoist/ui/tasks/view_models/task_branch_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';
import 'package:pomodoist/ui/tasks/widgets/project_color_picker.dart';
import 'package:pomodoist/ui/tasks/widgets/project_localizations.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_dialog.dart';
import 'package:pomodoist/ui/tasks/widgets/task_completion_feedback.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_item.dart';
import 'package:pomodoist/ui/tasks/widgets/task_motion.dart';
import 'package:pomodoist/ui/tasks/widgets/task_selection_region.dart';
import 'package:pomodoist/ui/tasks/widgets/task_scope_options_sheet.dart';

class CompactScopeKanbanView extends ConsumerStatefulWidget {
  const CompactScopeKanbanView({
    required this.scopeKey,
    required this.title,
    required this.tasks,
    this.taskState,
    this.completedTasks = const <TaskItem>[],
    this.overdueTasks = const <TaskItem>[],
    this.today,
    this.projectId,
    this.onRescheduleOverdue,
    this.onRetryTasks,
    super.key,
  });

  final String scopeKey;
  final String title;
  final List<TaskItem> tasks;
  final AsyncValue<List<TaskItem>>? taskState;
  final List<TaskItem> completedTasks;
  final List<TaskItem> overdueTasks;
  final DateTime? today;
  final String? projectId;
  final Future<void> Function()? onRescheduleOverdue;
  final VoidCallback? onRetryTasks;

  @override
  ConsumerState<CompactScopeKanbanView> createState() =>
      _CompactScopeKanbanViewState();
}

class _CompactScopeKanbanViewState
    extends ConsumerState<CompactScopeKanbanView> {
  KanbanBoardController? _controller;
  bool _completedExpanded = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(taskScopeViewOptionsProvider(widget.scopeKey));
    final tasks = widget.taskState;
    if (tasks != null && tasks.hasError) {
      return _KanbanMessage(
        message: context.l10n.taskListLoadError,
        action: widget.onRetryTasks,
      );
    }
    if (tasks != null && !tasks.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (options.viewMode == TaskScopeViewMode.list) {
      final projectId = widget.projectId;
      final board = projectId == null
          ? null
          : ref.watch(kanbanScreenBoardProvider(projectId));
      return TaskMotionScope(
        key: ValueKey((widget.scopeKey, widget.today)),
        builder: (context, motion) {
          // A task may move between groups while its old row animates out.
          final liveIds = {
            for (final task in widget.tasks) task.id,
            for (final task in widget.overdueTasks) task.id,
            for (final task in widget.completedTasks) task.id,
          };
          final removingIds = {
            for (final task in motion.retainedTasks)
              if (motion.eventFor(task.id)?.kind == TaskMotionKind.deleted)
                task.id,
          };
          final retained = [
            for (final task in motion.retainedTasks)
              if (removingIds.contains(task.id) &&
                  !liveIds.contains(task.id) &&
                  (projectId == null || task.projectId == projectId))
                task,
          ];
          if (projectId != null && board != null) {
            return _projectList(
              projectId,
              board,
              options,
              retained,
              removingIds,
            );
          }
          return _buildList(context, options, retained, removingIds);
        },
      );
    }
    return _buildBoard(context, options);
  }

  Widget _buildList(
    BuildContext context,
    TaskScopeViewOptionsState options,
    List<TaskItem> retained,
    Set<String> removingIds,
  ) {
    final today = widget.today;
    final isToday = widget.scopeKey == 'today';
    bool isOverdue(TaskItem task) =>
        isToday && today != null && (task.dueDate?.isBefore(today) ?? false);
    void toggle(String key) => ref
        .read(taskScopeViewOptionsProvider(widget.scopeKey).notifier)
        .setGroupCollapsed(key, !options.collapsedGroupKeys.contains(key));

    final open = sortTasksByPriority(
      [
        ...widget.tasks,
        for (final task in retained)
          if (!task.isCompleted && !isOverdue(task)) task,
      ],
      enabled: options.sortByPriority,
    );
    final completed = sortTasksByPriority(
      [
        ...widget.completedTasks,
        for (final task in retained)
          if (task.isCompleted) task,
      ],
      enabled: options.sortByPriority,
    );
    final overdue = sortTasksByPriority(
      [
        ...widget.overdueTasks,
        for (final task in retained)
          if (!task.isCompleted && isOverdue(task)) task,
      ],
      enabled: options.sortByPriority,
    );
    return ListView(
      key: const Key('compact-scope-list'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (overdue.isNotEmpty)
          _TaskGroup(
            key: const Key('scope-overdue-group'),
            title: taskScopeLocalized(context, '已逾期', 'Overdue'),
            collapsed: options.collapsedGroupKeys.contains('today-overdue'),
            onToggle: () => toggle('today-overdue'),
            action: widget.onRescheduleOverdue == null
                ? null
                : TextButton(
                    key: const Key('reschedule-overdue'),
                    onPressed: widget.onRescheduleOverdue,
                    child: Text(taskScopeLocalized(context, '顺延', 'Reschedule')),
                  ),
            tasks: overdue,
            details: options.showTaskDetails,
            scopeKey: widget.scopeKey,
            today: widget.today,
            hiddenFromSelection: removingIds,
          ),
        _TaskGroup(
          key: const Key('scope-main-group'),
          title: widget.title,
          collapsed:
              isToday && options.collapsedGroupKeys.contains('today-active'),
          onToggle: isToday ? () => toggle('today-active') : null,
          tasks: open,
          details: options.showTaskDetails,
          scopeKey: widget.scopeKey,
          today: widget.today,
          hiddenFromSelection: removingIds,
          emptyMessage: taskScopeLocalized(context, '暂无任务', 'No tasks'),
        ),
        if (options.showCompleted && completed.isNotEmpty)
          _CompletedGroup(
            tasks: completed,
            expanded: _completedExpanded,
            onToggle: () => setState(() => _completedExpanded = !_completedExpanded),
            details: options.showTaskDetails,
            scopeKey: widget.scopeKey,
            today: widget.today,
            hiddenFromSelection: removingIds,
          ),
      ],
    );
  }

  Widget _buildBoard(BuildContext context, TaskScopeViewOptionsState options) {
    final provider = kanbanScreenBoardProvider(widget.projectId);
    final boardValue = ref.watch(provider);
    if (boardValue.isLoading && !boardValue.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (boardValue.hasError) {
      return _KanbanMessage(
        message: context.l10n.kanbanCouldNotLoad(boardValue.error!),
        action: () => ref.invalidate(provider),
      );
    }
    final board = boardValue.requireValue;
    final projectId = widget.projectId;
    final editableProjectId = projectId != null && _canEditProject(board, projectId)
        ? projectId
        : null;
    final sourceTasks = [
      if (options.showCompleted) ...widget.completedTasks,
      ...widget.overdueTasks,
      ...widget.tasks,
    ];
    final projection = buildScopeKanbanProjection(
      scopeKey: widget.scopeKey,
      tasks: sortTasksByPriority(sourceTasks, enabled: options.sortByPriority),
      board: projectId == null ? board : projectKanbanSnapshot(board, projectId),
    );
    final activeId = options.activeKanbanGroupId;
    final activeStatus = projection.statuses.firstWhere(
      (status) => status.id == activeId,
      orElse: () => projection.statuses.firstWhere(
        (status) => projection
            .tasksForStatus(status.id)
            .any((task) => !task.isCompleted),
        orElse: () => projection.statuses.first,
      ),
    );
    final tasks = projection.tasksForStatus(activeStatus.id);
    final open = tasks.where((task) => !task.isCompleted).toList(growable: false);
    final completed = tasks
        .where((task) => task.isCompleted)
        .toList(growable: false);
    return Column(
      children: [
        if (boardValue.isLoading) const LinearProgressIndicator(minHeight: 2),
        _KanbanTabs(
          statuses: projection.statuses,
          selectedId: activeStatus.id,
          tasksForStatus: projection.tasksForStatus,
          onSelected: (id) => ref
              .read(taskScopeViewOptionsProvider(widget.scopeKey).notifier)
              .setActiveKanbanGroup(id),
          onAddGroup: editableProjectId == null
              ? null
              : () => addProjectGroup(context, ref, editableProjectId),
          groupMenu: editableProjectId == null ? null : _groupMenu,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
            children: [
              if (open.isEmpty && completed.isEmpty)
                _KanbanEmptyGroup(
                  label: taskScopeLocalized(
                    context,
                    '该分组暂无任务',
                    'No tasks in this group',
                  ),
                ),
              for (final task in open)
                _KanbanTaskCard(
                  task: task,
                  scopeKey: widget.scopeKey,
                  showDetails: options.showTaskDetails,
                  project: _projectFor(board, task),
                  onMove: editableProjectId == null ||
                          !task.canEdit ||
                          task.parentId != null ||
                          projection.statuses.length < 2
                      ? null
                      : () => _moveToNextGroup(
                            projection,
                            board,
                            activeStatus.id,
                            task,
                          ),
                ),
              if (options.showCompleted && completed.isNotEmpty)
                _CompletedGroup(
                  tasks: completed,
                  expanded: !options.collapsedGroupKeys.contains(
                    '${widget.scopeKey}:completed',
                  ),
                  onToggle: () {
                    final key = '${widget.scopeKey}:completed';
                    final notifier = ref.read(
                      taskScopeViewOptionsProvider(widget.scopeKey).notifier,
                    );
                    notifier.setGroupCollapsed(
                      key,
                      !options.collapsedGroupKeys.contains(key),
                    );
                  },
                  details: options.showTaskDetails,
                  scopeKey: widget.scopeKey,
                  today: widget.today,
                ),
            ],
          ),
        ),
      ],
    );
  }

  bool _canEditProject(KanbanBoardSnapshot board, String id) =>
      board.availableProjects.any(
        (project) => project.id == id &&
            project.canEdit &&
            !project.isArchived &&
            !project.isDeleted,
      );

  Widget _projectList(
    String projectId,
    AsyncValue<KanbanBoardSnapshot> boardValue,
    TaskScopeViewOptionsState options,
    List<TaskItem> retained,
    Set<String> removingIds,
  ) {
    final notifier = ref.read(
      taskScopeViewOptionsProvider(widget.scopeKey).notifier,
    );
    final tasks = sortTasksByPriority(
      [
        for (final task in [
          ...widget.tasks,
          if (options.showCompleted) ...widget.completedTasks,
          ...retained,
        ])
          if (!task.isDeleted && task.projectId == projectId) task,
      ],
      enabled: options.sortByPriority,
    );
    // The task query is authoritative even while the group stream is offline.
    final board = boardValue.asData?.value;
    final editable = board != null && _canEditProject(board, projectId);
    final projection = board == null || board.statuses.isEmpty
        ? null
        : buildScopeKanbanProjection(
            scopeKey: widget.scopeKey,
            tasks: tasks,
            board: projectKanbanSnapshot(board, projectId),
          );
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
      children: [
        if (projection == null && tasks.isNotEmpty)
          _ScopeTaskRows(
            tasks: tasks,
            scopeKey: widget.scopeKey,
            details: options.showTaskDetails,
            today: null,
            hiddenFromSelection: removingIds,
          ),
        if (projection != null)
          for (final status in projection.statuses)
            _TaskGroup(
              key: ValueKey('list-group-${status.id}'),
              title: _groupName(context, status),
              tasks: projection.tasksForStatus(status.id),
              scopeKey: widget.scopeKey,
              today: null,
              details: options.showTaskDetails,
              action: editable ? _groupMenu(status) : null,
              hiddenFromSelection: removingIds,
              collapsed: options.collapsedGroupKeys.contains(status.id),
              onToggle: () => notifier.setGroupCollapsed(
                status.id,
                !options.collapsedGroupKeys.contains(status.id),
              ),
            ),
        if (tasks.isEmpty)
          _KanbanEmptyGroup(label: context.l10n.projectEmptyTitle),
        if (boardValue.hasError)
          TextButton(
            onPressed: () => ref.invalidate(kanbanScreenBoardProvider(projectId)),
            child: Text(context.l10n.commonRetry),
          ),
        if (editable)
          TextButton.icon(
            key: const Key('list-add-group-bottom'),
            onPressed: () => addProjectGroup(context, ref, projectId),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: Text(taskScopeLocalized(context, '添加分组', 'Add group')),
          ),
      ],
    );
  }

  Widget? _groupMenu(KanbanStatus status) {
    final canManage = canManageProjectKanbanStatus(status);
    final isUnassigned =
        status.id.startsWith(projectKanbanUnassignedStatusPrefix);
    if (!canManage && !isUnassigned) return null;
    return PopupMenuButton<String>(
      key: ValueKey('kanban-group-menu-${status.id}'),
      tooltip: taskScopeLocalized(context, '分组操作', 'Group actions'),
      onSelected: (action) {
        switch (action) {
          case 'add':
            showQuickAddDialog(
              context,
              projectId: widget.projectId,
              kanbanStatusId: isUnassigned ? null : status.id,
            );
          case 'rename':
            _renameGroup(status);
          case 'delete':
            _deleteGroup(status);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'add',
          child: Row(
            children: [
              const Icon(LucideIcons.plus, size: 18),
              const SizedBox(width: 8),
              Text(context.l10n.addTask),
            ],
          ),
        ),
        if (canManage)
          PopupMenuItem(
            value: 'rename',
            child: Text(taskScopeLocalized(context, '重命名', 'Rename')),
          ),
        if (canManage)
          PopupMenuItem(value: 'delete', child: Text(context.l10n.commonDelete)),
      ],
    );
  }

  ProjectItem? _projectFor(KanbanBoardSnapshot board, TaskItem task) {
    for (final project in board.availableProjects) {
      if (project.id == task.projectId) return project;
    }
    return null;
  }

  Future<void> _moveToNextGroup(
    ScopeKanbanProjection projection,
    KanbanBoardSnapshot rawBoard,
    String currentId,
    TaskItem task,
  ) async {
    final statuses = projection.statuses;
    if (widget.projectId == null || task.projectId != widget.projectId ||
        statuses.length < 2 || !task.canEdit) {
      return;
    }
    final currentIndex = statuses.indexWhere((status) => status.id == currentId);
    final target = statuses[(currentIndex + 1) % statuses.length];
    final persistedStatusId =
        target.id.startsWith(projectKanbanUnassignedStatusPrefix)
        ? _projectBacklogId(rawBoard)
        : target.id;
    if (persistedStatusId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              taskScopeLocalized(
                context,
                '找不到真实的待办分组，无法移动任务。',
                'The real backlog group is unavailable, so the task cannot be moved.',
              ),
            ),
          ),
        );
      }
      return;
    }
    try {
      final controller = _controller ??= createKanbanBoardController(ref);
      await controller.moveTask(
        task.id,
        statusId: target.id,
        projectId: widget.projectId,
        persistedStatusId: persistedStatusId,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.taskActionFailedCount(1))),
        );
      }
    }
  }

  String? _projectBacklogId(KanbanBoardSnapshot board) {
    for (final status in board.statuses) {
      if (status.isBacklog) return status.id;
    }
    return null;
  }

  Future<void> _renameGroup(KanbanStatus status) async {
    final name = await askForGroupName(context, initialName: status.name);
    if (!mounted || name == null || name.isEmpty) return;
    try {
      await renameKanbanStatus(ref, status, name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.taskActionFailedCount(1))),
        );
      }
    }
  }

  Future<void> _deleteGroup(KanbanStatus status) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(taskScopeLocalized(dialogContext, '删除分组？', 'Delete group?')),
        content: Text(
          taskScopeLocalized(
            dialogContext,
            '同一空间内的其他项目也会失去这个分组。任务会保留并归入未分组或待办。',
            'Other projects in this shared scope will lose the group too. '
            'Tasks will move to Unassigned / To do.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(taskScopeLocalized(dialogContext, '删除', 'Delete')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) return;
    try {
      await deleteKanbanStatus(ref, status);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.taskActionFailedCount(1))),
        );
      }
    }
  }
}

class _TaskGroup extends StatelessWidget {
  const _TaskGroup({
    required this.title,
    required this.tasks,
    required this.details,
    required this.scopeKey,
    required this.today,
    this.action,
    this.emptyMessage,
    this.collapsed = false,
    this.onToggle,
    this.hiddenFromSelection = const <String>{},
    super.key,
  });

  final String title;
  final List<TaskItem> tasks;
  final bool details;
  final String scopeKey;
  final DateTime? today;
  final Widget? action;
  final String? emptyMessage;
  final bool collapsed;
  final VoidCallback? onToggle;
  final Set<String> hiddenFromSelection;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onToggle,
                child: Row(
                  children: [
                    if (onToggle != null)
                      SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          collapsed ? LucideIcons.chevronRight : LucideIcons.chevronDown,
                          size: 16,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        '$title · ${tasks.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ?action,
          ],
        ),
        if (!collapsed && tasks.isEmpty && emptyMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              emptyMessage!,
              style: TextStyle(color: context.appColors.secondaryText),
            ),
          ),
        if (!collapsed && tasks.isNotEmpty)
          _ScopeTaskRows(
            tasks: tasks,
            scopeKey: scopeKey,
            details: details,
            today: today,
            hiddenFromSelection: hiddenFromSelection,
          ),
      ],
    );
  }
}

class _CompletedGroup extends StatelessWidget {
  const _CompletedGroup({
    required this.tasks,
    required this.expanded,
    required this.onToggle,
    required this.details,
    required this.scopeKey,
    required this.today,
    this.hiddenFromSelection = const <String>{},
  });

  final List<TaskItem> tasks;
  final bool expanded;
  final VoidCallback onToggle;
  final bool details;
  final String scopeKey;
  final DateTime? today;
  final Set<String> hiddenFromSelection;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            scopeKey == 'today'
                ? context.l10n.todayCompletedTasks(tasks.length)
                : '${context.l10n.completedTasks} · ${tasks.length}',
          ),
          trailing: Icon(expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown),
          onTap: onToggle,
        ),
        if (expanded)
          _ScopeTaskRows(
            tasks: tasks,
            scopeKey: '$scopeKey:completed',
            details: details,
            today: today,
            hiddenFromSelection: hiddenFromSelection,
          ),
      ],
    );
  }
}

class _ScopeTaskRows extends ConsumerWidget {
  const _ScopeTaskRows({
    required this.tasks,
    required this.scopeKey,
    required this.details,
    required this.today,
    this.hiddenFromSelection = const <String>{},
  });

  final List<TaskItem> tasks;
  final String scopeKey;
  final bool details;
  final DateTime? today;
  final Set<String> hiddenFromSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expansion = ref.watch(taskBranchViewModelProvider(scopeKey));
    // Input is already stably sorted. Apply its rank to both roots and siblings.
    final rank = {for (final (index, task) in tasks.indexed) task.id: index};
    int compare(TaskItem a, TaskItem b) =>
        (rank[a.id] ?? tasks.length).compareTo(rank[b.id] ?? tasks.length);
    final rows = visibleTaskRows(
      const [],
      tasks,
      allById: ref.watch(taskHierarchyViewModelProvider).byId,
      expansion: expansion,
      compare: compare,
      compareRoots: compare,
    );
    final quietDay = today ?? DateUtils.dateOnly(DateTime.now());
    return TaskSelectionRegion(
      shrinkWrap: true,
      scopeKey: scopeKey,
      visibleTasks: [
        for (final row in rows)
          if (!hiddenFromSelection.contains(row.task.id)) row.task,
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0)
              TaskListDivider(
                previousDepth: rows[index - 1].depth,
                previousRow: rows[index - 1],
                nextDepth: rows[index].depth,
                nextRow: rows[index],
                quietDay: details ? null : quietDay,
              ),
            TaskListItem(
              key: ValueKey(rows[index].task.id),
              task: rows[index].task,
              hierarchy: rows[index],
              branchScope: scopeKey,
              depth: rows[index].displayDepth,
              presentation: details
                  ? TaskListItemPresentation.agenda
                  : TaskListItemPresentation.standard,
              quietDay: quietDay,
            ),
            if (details && (rows[index].task.description?.isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 44, bottom: 4),
                child: Text(
                  rows[index].task.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _groupName(BuildContext context, KanbanStatus status) =>
    status.id.startsWith(projectKanbanUnassignedStatusPrefix) ||
        status.id.startsWith('scope-kanban-unassigned:')
    ? taskScopeLocalized(context, '未分组', 'Unassigned')
    : status.name;

class _KanbanTabs extends StatelessWidget {
  const _KanbanTabs({
    required this.statuses,
    required this.selectedId,
    required this.tasksForStatus,
    required this.onSelected,
    required this.onAddGroup,
    required this.groupMenu,
  });

  final List<KanbanStatus> statuses;
  final String selectedId;
  final List<TaskItem> Function(String) tasksForStatus;
  final ValueChanged<String> onSelected;
  final VoidCallback? onAddGroup;
  final Widget? Function(KanbanStatus)? groupMenu;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('kb-tab-bar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          for (final status in statuses) ...[
            ChoiceChip(
              key: ValueKey('kb-tab-${status.id}'),
              selected: status.id == selectedId,
              onSelected: (_) => onSelected(status.id),
              label: Text(
                '${_groupName(context, status)} '
                '${tasksForStatus(status.id).where((task) => !task.isCompleted).length}',
              ),
            ),
            ?groupMenu?.call(status),
            const SizedBox(width: 8),
          ],
          if (onAddGroup != null)
            OutlinedButton.icon(
              onPressed: onAddGroup,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(taskScopeLocalized(context, '添加分组', 'Add group')),
            ),
        ],
      ),
    );
  }
}

class _KanbanTaskCard extends ConsumerWidget {
  const _KanbanTaskCard({
    required this.task,
    required this.scopeKey,
    required this.showDetails,
    required this.project,
    this.onMove,
  });

  final TaskItem task;
  final String scopeKey;
  final bool showDetails;
  final ProjectItem? project;
  final VoidCallback? onMove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final priorityColor = switch (task.priority) {
      1 => colors.overdue,
      2 => colors.warning,
      3 => colors.info,
      _ => colors.secondaryText,
    };
    return Card(
      key: ValueKey('kanban-card-${task.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  key: ValueKey('kanban-complete-${task.id}'),
                  tooltip: context.l10n.markComplete,
                  padding: EdgeInsets.zero,
                  onPressed: !task.canEdit
                      ? null
                      : () {
                          final vm = ref.read(
                            taskItemViewModelProvider(task).notifier,
                          );
                          completeTaskWithUndoFeedback(
                            context,
                            complete: vm.complete,
                            undo: vm.reopen,
                          );
                        },
                  icon: Icon(LucideIcons.circle, color: priorityColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    task.content,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (onMove != null)
                  IconButton(
                    key: ValueKey('kanban-move-${task.id}'),
                    tooltip: taskScopeLocalized(context, '移动到下一分组', 'Move to next group'),
                    onPressed: onMove,
                    icon: const Icon(LucideIcons.arrowRight),
                  ),
              ],
            ),
            if (showDetails && (task.description?.isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 44, top: 4),
                child: Text(
                  task.description!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.secondaryText),
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 44, top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (task.schedule != null)
                    Text(
                      MaterialLocalizations.of(context).formatMediumDate(
                        task.schedule!.displayDate,
                      ),
                      style: TextStyle(
                        color: !task.isCompleted && task.schedule!.displayDate.isBefore(
                          DateUtils.dateOnly(DateTime.now()),
                        )
                            ? colors.overdue
                            : colors.secondaryText,
                      ),
                    ),
                  if (project != null && scopeKey != 'project:${project!.id}')
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: projectColorValue(effectiveProjectColor(project!)),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            project!.displayName(context.l10n),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  if (task.estimatedFocusIntervals != null &&
                      task.estimatedFocusIntervals! > 0)
                    Text(
                      '${task.completedFocusIntervals}/${task.estimatedFocusIntervals!} 🍅',
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KanbanEmptyGroup extends StatelessWidget {
  const _KanbanEmptyGroup({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Center(
      child: Text(label, style: TextStyle(color: context.appColors.secondaryText)),
    ),
  );
}

class _KanbanMessage extends StatelessWidget {
  const _KanbanMessage({required this.message, this.action});

  final String message;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                key: const Key('scope-kanban-retry'),
                onPressed: action,
                icon: const Icon(LucideIcons.refreshCw),
                label: Text(context.l10n.commonRetry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
