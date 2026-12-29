import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';

void main() {
  test('view options are isolated by scope key', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(taskScopeViewOptionsProvider('today').notifier)
        .setViewMode(TaskScopeViewMode.kanban);

    expect(
      container.read(taskScopeViewOptionsProvider('today')).viewMode,
      TaskScopeViewMode.kanban,
    );
    expect(
      container.read(taskScopeViewOptionsProvider('inbox')).viewMode,
      TaskScopeViewMode.list,
    );
  });

  test('priority sorting is stable for equal priorities', () {
    final tasks = [
      _task('late', priority: 4),
      _task('p2-first', priority: 2),
      _task('p2-second', priority: 2),
      _task('p1', priority: 1),
    ];

    expect(
      sortTasksByPriority(tasks, enabled: true).map((task) => task.id),
      ['p1', 'p2-first', 'p2-second', 'late'],
    );
    expect(
      sortTasksByPriority(tasks, enabled: false).map((task) => task.id),
      ['late', 'p2-first', 'p2-second', 'p1'],
    );
  });

  for (final scope in ['today', 'inbox', 'upcoming', 'upcoming-day']) {
    test('$scope projection uses only the passed scope tasks', () {
      final board = _board();
      final today = buildScopeKanbanProjection(
        scopeKey: scope,
        tasks: [_task('linked', projectId: 'project-a'), _task('unlinked')],
        board: board,
      );

      expect(today.tasksForStatus('custom'), hasLength(1));
      expect(today.tasksForStatus('custom').single.id, 'linked');
      expect(
        today.tasksForStatus('scope-kanban-unassigned:$scope').single.id,
        'unlinked',
      );
      expect(today.tasksByStatusId.values.expand((tasks) => tasks), hasLength(2));
    });
  }

  test('project projection filters cross-project cards and keeps unlinked work', () {
    final board = _board();
    final project = buildScopeKanbanProjection(
      scopeKey: 'project:project-a',
      tasks: [
        _task('a-custom', projectId: 'project-a'),
        _task('a-unlinked', projectId: 'project-a'),
        _task('other-project', projectId: 'project-b'),
      ],
      board: board,
    );

    expect(project.tasksForStatus('custom').single.id, 'a-custom');
    expect(
      project.tasksForStatus(projectKanbanUnassignedStatusId('project-a'))
          .single
          .id,
      'a-unlinked',
    );
    expect(project.tasksByStatusId.values.expand((tasks) => tasks), hasLength(2));
  });
}

TaskItem _task(
  String id, {
  int priority = 4,
  String projectId = 'project-a',
}) {
  final now = DateTime.utc(2026);
  return TaskItem(
    id: id,
    userId: 'user',
    content: id,
    projectId: projectId,
    priority: priority,
    status: 'open',
    completedFocusIntervals: 0,
    totalFocusSeconds: 0,
    orderKey: id,
    isDeleted: false,
    createdAt: now,
    updatedAt: now,
  );
}

KanbanBoardSnapshot _board() {
  final now = DateTime.utc(2026);
  final custom = KanbanStatus(
    id: 'custom',
    userId: 'user',
    name: 'Custom',
    orderKey: '2',
    createdAt: now,
    updatedAt: now,
  );
  final todo = KanbanStatus(
    id: 'todo',
    userId: 'user',
    name: 'To do',
    orderKey: '1',
    systemKey: KanbanSystemKey.todo,
    createdAt: now,
    updatedAt: now,
  );
  final projectA = ProjectItem(
    id: 'project-a',
    userId: 'user',
    name: 'A',
    orderKey: 'a',
    createdAt: now,
    updatedAt: now,
  );
  final projectB = ProjectItem(
    id: 'project-b',
    userId: 'user',
    name: 'B',
    orderKey: 'b',
    createdAt: now,
    updatedAt: now,
  );
  return KanbanBoardSnapshot(
    statuses: [todo, custom],
    settings: KanbanSettings(
      id: 'settings',
      userId: 'user',
      selectedProjectIds: ['project-a', 'project-b'],
      focusStatusLabelId: todo.id,
      createdAt: now,
      updatedAt: now,
    ),
    focusedStatusId: todo.id,
    availableProjects: [projectA, projectB],
    cardsByStatusId: {
      custom.id: [
        KanbanCard(
          task: _task('linked', projectId: 'project-a'),
          project: projectA,
          statusId: custom.id,
          totalSubtasks: 0,
          completedSubtasks: 0,
        ),
        KanbanCard(
          task: _task('a-custom', projectId: 'project-a'),
          project: projectA,
          statusId: custom.id,
          totalSubtasks: 0,
          completedSubtasks: 0,
        ),
      ],
      todo.id: [
        KanbanCard(
          task: _task('other-project', projectId: 'project-b'),
          project: projectB,
          statusId: todo.id,
          totalSubtasks: 0,
          completedSubtasks: 0,
        ),
      ],
    },
  );
}
