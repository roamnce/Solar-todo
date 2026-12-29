import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pomodoist/config/collaboration_dependencies.dart';
import 'package:pomodoist/config/providers.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';

enum TaskScopeViewMode { list, kanban }

final taskScopeTasksProvider = Provider.autoDispose
    .family<AsyncValue<List<TaskItem>>, TaskQuery>(
      (ref, query) => ref.watch(tasksByQueryProvider(query)),
    );

// Match TaskQuery.day and TaskQuery.upcoming on the global task streams.
// Until the actor is known only personal tasks are eligible.
List<TaskItem> compactUpcomingTasks(Iterable<TaskItem> tasks, String? actorId) =>
    [
      for (final task in tasks)
        if (!task.isDeleted &&
            (task.scopeId == null ||
                (actorId != null && task.assigneeIds.contains(actorId))))
          task,
    ];

AsyncValue<String>? watchUpcomingActor(WidgetRef ref, List<TaskItem> tasks) =>
    tasks.any((task) => task.scopeId != null)
        ? ref.watch(collaborationActorIdProvider)
        : null;

void retryUpcomingActor(WidgetRef ref) =>
    ref.invalidate(collaborationActorIdProvider);

final upcomingBoardCompletedProvider = Provider.autoDispose
    .family<List<TaskItem>, TaskQuery>((ref, query) {
      final tasks = ref.watch(tasksByQueryProvider(const TaskQuery.completed()));
      final candidates = tasks.value ?? const <TaskItem>[];
      final now = query.now ?? ref.watch(clockProvider).now().toLocal();
      final today = DateTime(now.year, now.month, now.day);
      final actor = candidates.any((task) => task.scopeId != null)
          ? ref.watch(collaborationActorIdProvider).asData?.value
          : null;
      return [
        for (final task in compactUpcomingTasks(candidates, actor))
          if (task.isCompleted &&
              (query.date == null
                  ? task.dueDate?.isAfter(today) == true
                  : task.dueDate == query.date))
            task,
      ];
    });

class TaskScopeViewOptionsState {
  const TaskScopeViewOptionsState({
    this.viewMode = TaskScopeViewMode.list,
    this.sortByPriority = false,
    this.showTaskDetails = false,
    this.showCompleted = false,
    this.activeKanbanGroupId,
    this.collapsedGroupKeys = const <String>{},
  });

  final TaskScopeViewMode viewMode;
  final bool sortByPriority;
  final bool showTaskDetails;
  final bool showCompleted;
  final String? activeKanbanGroupId;
  final Set<String> collapsedGroupKeys;

  TaskScopeViewOptionsState copyWith({
    TaskScopeViewMode? viewMode,
    bool? sortByPriority,
    bool? showTaskDetails,
    bool? showCompleted,
    Object? activeKanbanGroupId = _unset,
    Set<String>? collapsedGroupKeys,
  }) {
    return TaskScopeViewOptionsState(
      viewMode: viewMode ?? this.viewMode,
      sortByPriority: sortByPriority ?? this.sortByPriority,
      showTaskDetails: showTaskDetails ?? this.showTaskDetails,
      showCompleted: showCompleted ?? this.showCompleted,
      activeKanbanGroupId: identical(activeKanbanGroupId, _unset)
          ? this.activeKanbanGroupId
          : activeKanbanGroupId as String?,
      collapsedGroupKeys: collapsedGroupKeys ?? this.collapsedGroupKeys,
    );
  }
}

const _unset = Object();

final taskScopeViewOptionsProvider = NotifierProvider.autoDispose
    .family<TaskScopeViewOptionsNotifier, TaskScopeViewOptionsState, String>(
      TaskScopeViewOptionsNotifier.new,
    );

class TaskScopeViewOptionsNotifier extends Notifier<TaskScopeViewOptionsState> {
  TaskScopeViewOptionsNotifier(this.scopeKey);
  final String scopeKey;

  @override
  TaskScopeViewOptionsState build() =>
      TaskScopeViewOptionsState(showCompleted: scopeKey == 'today');

  void setViewMode(TaskScopeViewMode value) =>
      state = state.copyWith(viewMode: value);

  void setSortByPriority(bool value) =>
      state = state.copyWith(sortByPriority: value);

  void setShowTaskDetails(bool value) =>
      state = state.copyWith(showTaskDetails: value);

  void setShowCompleted(bool value) =>
      state = state.copyWith(showCompleted: value);

  void setActiveKanbanGroup(String? value) =>
      state = state.copyWith(activeKanbanGroupId: value);

  void setGroupCollapsed(String groupKey, bool collapsed) {
    final keys = {...state.collapsedGroupKeys};
    if (collapsed) {
      keys.add(groupKey);
    } else {
      keys.remove(groupKey);
    }
    state = state.copyWith(collapsedGroupKeys: Set.unmodifiable(keys));
  }
}

List<TaskItem> sortTasksByPriority(
  List<TaskItem> tasks, {
  required bool enabled,
}) {
  if (!enabled) return List.unmodifiable(tasks);
  final indexed = [
    for (var index = 0; index < tasks.length; index++)
      (index: index, task: tasks[index]),
  ];
  indexed.sort((a, b) {
    final priority = a.task.priority.compareTo(b.task.priority);
    return priority == 0 ? a.index.compareTo(b.index) : priority;
  });
  return List.unmodifiable([for (final entry in indexed) entry.task]);
}

class ScopeKanbanProjection {
  ScopeKanbanProjection({
    required Iterable<KanbanStatus> statuses,
    required Map<String, List<TaskItem>> tasksByStatusId,
  }) : statuses = List.unmodifiable(statuses),
       tasksByStatusId = Map<String, List<TaskItem>>.unmodifiable({
         for (final entry in tasksByStatusId.entries)
           entry.key: List<TaskItem>.unmodifiable(entry.value),
       });

  final List<KanbanStatus> statuses;
  final Map<String, List<TaskItem>> tasksByStatusId;

  List<TaskItem> tasksForStatus(String statusId) =>
      tasksByStatusId[statusId] ?? const <TaskItem>[];
}

/// Accepts raw board columns or the rendered project groups.
ScopeKanbanProjection buildScopeKanbanProjection({
  required String scopeKey,
  required List<TaskItem> tasks,
  required KanbanBoardSnapshot board,
}) {
  final projectId = scopeKey.startsWith('project:')
      ? scopeKey.substring('project:'.length)
      : null;
  final unassignedId = projectId == null
      ? 'scope-kanban-unassigned:$scopeKey'
      : 'project-kanban-unassigned:$projectId';
  final statuses = [
    board.statuses.where((s) => s.id == unassignedId).firstOrNull ??
        _scopeUnassignedStatus(unassignedId, board),
    for (final status in board.statuses)
      if (status.id != unassignedId &&
          (projectId == null || status.systemKey == null))
        status,
  ];
  // The rendered column can represent several linked status IDs.
  final links = {
    for (final status in statuses)
      for (final card in board.cardsForStatus(status.id))
        (card.task.id, card.task.projectId): status.id,
  };
  final grouped = {for (final status in statuses) status.id: <TaskItem>[]};
  final byId = {for (final task in tasks) task.id: task};
  for (final task in byId.values) {
    if (task.isDeleted || (projectId != null && task.projectId != projectId)) {
      continue;
    }
    var statusId = links[(task.id, task.projectId)];
    // Project boards link roots. Keep their subtasks with the same branch.
    if (projectId != null && statusId == null && task.parentId != null) {
      final visited = {task.id};
      var parent = byId[task.parentId];
      while (parent != null &&
          parent.projectId == projectId &&
          visited.add(parent.id)) {
        statusId = links[(parent.id, projectId)];
        if (statusId != null) break;
        parent = byId[parent.parentId];
      }
    }
    grouped[statusId ?? statuses.first.id]!.add(task);
  }
  return ScopeKanbanProjection(statuses: statuses, tasksByStatusId: grouped);
}

KanbanStatus _scopeUnassignedStatus(
  String id,
  KanbanBoardSnapshot board,
) {
  return KanbanStatus(
    id: id,
    userId: board.settings.userId,
    name: 'Unassigned',
    orderKey: '',
    createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );
}

void retryTaskScopeQuery(WidgetRef ref, TaskQuery query) {
  ref.invalidate(tasksByQueryProvider(query));
}

bool canManageProjectKanbanStatus(KanbanStatus status) =>
    !status.isProtected &&
    status.systemKey == null &&
    !status.id.startsWith('project-kanban-unassigned:') &&
    !status.id.startsWith('scope-kanban-unassigned:');

Future<void> renameKanbanStatus(
  WidgetRef ref,
  KanbanStatus status,
  String name,
) async {
  if (!canManageProjectKanbanStatus(status) || name.trim().isEmpty) {
    throw StateError('Cannot rename this group');
  }
  (await ref.read(kanbanRepositoryProvider).renameStatus(status.id, name.trim()))
      .getOrThrow();
}

Future<void> deleteKanbanStatus(WidgetRef ref, KanbanStatus status) async {
  if (!canManageProjectKanbanStatus(status)) {
    throw StateError('Cannot delete this group');
  }
  (await ref.read(kanbanRepositoryProvider).deleteStatus(status.id)).getOrThrow();
}
