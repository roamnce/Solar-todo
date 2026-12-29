import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomodoist/config/collaboration_dependencies.dart';
import 'package:pomodoist/config/providers.dart';
import 'package:pomodoist/config/task_blocking_dependencies.dart';
import 'package:pomodoist/data/repositories/tasks/task_repository.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/planning/view_models/today_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/widgets/compact_scope_kanban_view.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_bar.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_item.dart';
import 'package:pomodoist/ui/tasks/widgets/task_list_view.dart';
import 'package:pomodoist/ui/tasks/widgets/upcoming_calendar.dart';
import 'package:pomodoist/ui/tasks/widgets/upcoming_screen.dart';
import 'package:pomodoist/utils/result.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pomodoist/ui/core/localization/app_localizations.dart';
import 'package:pomodoist/ui/tasks/widgets/task_scope_options_sheet.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';
import 'support/test_app.dart';

void main() {
  setUpAll(loadTestAppResources);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('compact more sheet switches the scope view', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container, _header));
    await tester.tap(find.byKey(const Key('today-options')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scope-view-kanban')), findsOneWidget);
    for (final key in [
      'scope-sort-priority',
      'scope-show-details',
      'scope-show-completed',
    ]) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    final options = container.read(taskScopeViewOptionsProvider('today'));
    expect(options.sortByPriority, isTrue);
    expect(options.showTaskDetails, isTrue);
    expect(options.showCompleted, isFalse);
    await tester.tap(find.byKey(const Key('scope-view-kanban')));
    await tester.pumpAndSettle();
    expect(
      container.read(taskScopeViewOptionsProvider('today')).viewMode,
      TaskScopeViewMode.kanban,
    );
  });

  testWidgets('compact header grows for large text on a narrow viewport', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Future<double> measure(TextScaler scaler) async {
      await tester.pumpWidget(
        _app(
          container,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: scaler),
              child: _header,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final size = tester.getSize(find.byType(TaskScopeHeader));
      expect(size.width, 360);
      return size.height;
    }

    final normal = await measure(const TextScaler.linear(1.0));
    final large = await measure(const TextScaler.linear(2.0));
    expect(normal, greaterThanOrEqualTo(56));
    expect(large, greaterThan(normal));
  });

  testWidgets('list sorts roots and children stably after branch layout', (
    tester,
  ) async {
    final tasks = [
      _task('a-low'),
      _task('z-parent', priority: 1),
      _task('b-child', priority: 3, parentId: 'z-parent'),
      _task('c-child', priority: 1, parentId: 'z-parent'),
      _task('y-equal', priority: 1),
    ];
    final container = _container(tasks);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        CompactScopeKanbanView(scopeKey: 'inbox', title: 'Inbox', tasks: tasks),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Notes for a-low'), findsNothing);
    container.read(taskScopeViewOptionsProvider('inbox').notifier)
      ..setSortByPriority(true)
      ..setShowTaskDetails(true);
    await tester.pumpAndSettle();
    final rows = tester.widgetList<TaskListItem>(find.byType(TaskListItem));
    expect(rows.map((row) => row.task.id), [
      'z-parent', 'c-child', 'b-child', 'y-equal', 'a-low',
    ]);
    expect(rows.map((row) => row.depth), [0, 1, 1, 0, 0]);
    expect(find.text('Notes for a-low'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Today collapses overdue and current tasks independently', (
    tester,
  ) async {
    final overdue = _task('late');
    final current = _task('current');
    final container = _container([overdue, current]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        CompactScopeKanbanView(
          scopeKey: 'today',
          title: 'Today',
          today: DateTime(2026),
          overdueTasks: [overdue],
          tasks: [current],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overdue · 1'));
    await tester.pumpAndSettle();
    expect(find.text('late'), findsNothing);
    expect(find.text('current'), findsOneWidget);
    await tester.tap(find.text('Today · 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overdue · 1'));
    await tester.pumpAndSettle();
    expect(find.text('late'), findsOneWidget);
    expect(find.text('current'), findsNothing);
  });

  testWidgets('project tasks remain usable while groups load or fail', (
    tester,
  ) async {
    final groups = StreamController<KanbanBoardSnapshot>.broadcast();
    addTearDown(groups.close);
    final container = _container([_task('available')], boardStream: groups.stream);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const TaskListView(
          title: 'Project',
          query: TaskQuery(kind: TaskQueryKind.project, projectId: 'p1'),
          compactProjectGroups: true,
          showQuickAdd: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('available').hitTestable(), findsOneWidget);
    groups.addError(StateError('Group stream unavailable'));
    await tester.pump();
    await tester.pump();
    expect(find.text('available').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('list-add-group-bottom')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('project list and tabs share protected, scoped groups', (
    tester,
  ) async {
    final now = DateTime.utc(2026);
    final status = KanbanStatus(
      id: 'status-a',
      userId: 'u',
      name: 'Doing',
      orderKey: 'a',
      createdAt: now,
      updatedAt: now,
    );
    final board = KanbanBoardSnapshot(
      statuses: [status],
      settings: KanbanSettings(
        id: 'settings',
        userId: 'u',
        selectedProjectIds: ['p1'],
        focusStatusLabelId: status.id,
        createdAt: now,
        updatedAt: now,
      ),
      focusedStatusId: status.id,
      availableProjects: [
        ProjectItem(
          id: 'p1',
          userId: 'u',
          name: 'Project',
          orderKey: 'a',
          createdAt: now,
          updatedAt: now,
        ),
      ],
      cardsByStatusId: {},
    );
    final container = _container(
      [_task('done', completed: true)],
      boardStream: Stream.value(board),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _app(
        container,
        const TaskListView(
          title: 'Project',
          query: TaskQuery(kind: TaskQueryKind.project, projectId: 'p1'),
          compactProjectGroups: true,
          showQuickAdd: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final notifier = container.read(
      taskScopeViewOptionsProvider('project:p1').notifier,
    );
    final unassigned = projectKanbanUnassignedStatusId('p1');
    final protectedMenu = find.byKey(ValueKey('kanban-group-menu-$unassigned'));
    final customMenu = find.byKey(const Key('kanban-group-menu-status-a'));
    expect(protectedMenu, findsOneWidget);
    expect(customMenu, findsOneWidget);
    await tester.tap(protectedMenu);
    await tester.pumpAndSettle();
    expect(find.text('Add task'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Add task'));
    await tester.pumpAndSettle();
    final unassignedComposer =
        tester.widget<QuickAddComposer>(find.byType(QuickAddComposer));
    expect(unassignedComposer.projectId, 'p1');
    expect(unassignedComposer.kanbanStatusId, isNull);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('done'), findsNothing);
    final l10n = AppLocalizations.of(tester.element(find.byType(TaskListView)));
    expect(find.text(l10n.projectEmptyTitle), findsOneWidget);
    notifier.setShowCompleted(true);
    await tester.pumpAndSettle();
    expect(find.text('done'), findsOneWidget);
    expect(find.text(l10n.projectEmptyTitle), findsNothing);
    await tester.tap(find.text('Unassigned · 1'));
    await tester.pumpAndSettle();
    expect(find.text('done'), findsNothing);
    notifier.setViewMode(TaskScopeViewMode.kanban);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kb-tab-bar')), findsOneWidget);
    expect(find.text('Unassigned 0'), findsOneWidget);
    expect(find.text('Doing 0'), findsOneWidget);
    expect(protectedMenu, findsOneWidget);
    expect(customMenu, findsOneWidget);
    await tester.tap(customMenu);
    await tester.pumpAndSettle();
    expect(find.text('Add task'), findsOneWidget);
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Add task'));
    await tester.pumpAndSettle();
    final customComposer =
        tester.widget<QuickAddComposer>(find.byType(QuickAddComposer));
    expect(customComposer.projectId, 'p1');
    expect(customComposer.kanbanStatusId, 'status-a');
    expect(tester.takeException(), isNull);
  });

  test('synthetic unassigned and protected groups cannot be managed', () {
    final now = DateTime.utc(2026);
    KanbanStatus status(String id, {KanbanSystemKey? systemKey}) => KanbanStatus(
      id: id,
      userId: 'u',
      name: id,
      orderKey: id,
      systemKey: systemKey,
      createdAt: now,
      updatedAt: now,
    );

    expect(
      canManageProjectKanbanStatus(
        status('project-kanban-unassigned:p1'),
      ),
      isFalse,
    );
    expect(
      canManageProjectKanbanStatus(status('backlog', systemKey: KanbanSystemKey.backlog)),
      isFalse,
    );
    expect(canManageProjectKanbanStatus(status('custom')), isTrue);
  });

  testWidgets('Upcoming filters shared tasks before grouping and counting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 1, 2);
    final schedule = TaskSchedule.allDay(day);
    final container = _container([
      _task('personal', schedule: schedule),
      _task('mine', schedule: schedule, assignees: ['me']),
      _task('theirs', schedule: schedule, assignees: ['other']),
      _task('unassigned', schedule: schedule, assignees: []),
      _task('my-done', schedule: schedule, assignees: ['me'], completed: true),
      _task('other-done', schedule: schedule, assignees: ['other'], completed: true),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container, const UpcomingScreen()));
    await tester.pumpAndSettle();
    container
        .read(taskScopeViewOptionsProvider('upcoming').notifier)
        .setShowCompleted(true);
    await tester.pumpAndSettle();
    expect(find.text('personal'), findsOneWidget);
    expect(find.text('mine'), findsOneWidget);
    expect(find.text('my-done'), findsOneWidget);
    expect(find.text('theirs'), findsNothing);
    expect(find.text('other-done'), findsNothing);
    expect(find.text('unassigned'), findsNothing);
    final calendar = tester.widget<UpcomingCalendar>(find.byType(UpcomingCalendar));
    expect(calendar.scheduledCounts[day], 3);
    final completed = container.read(upcomingBoardCompletedProvider(TaskQuery.day(day)));
    expect(completed.single.id, 'my-done');
  }, variant: TargetPlatformVariant({TargetPlatform.iOS}));

  test('Upcoming board completed cards follow the selected date', () async {
    final day = DateTime(2026, 7, 3);
    final tomorrow = DateTime(2026, 7, 4);
    final container = _container([
      _task('no-date', completed: true),
      _task('today', completed: true, schedule: TaskSchedule.allDay(day)),
      _task('future', completed: true, schedule: TaskSchedule.allDay(tomorrow)),
    ]);
    addTearDown(container.dispose);
    await container.read(tasksByQueryProvider(const TaskQuery.completed()).future);
    final upcoming = TaskQuery(kind: TaskQueryKind.upcoming, now: day);
    expect(
      container.read(upcomingBoardCompletedProvider(upcoming)).single.id,
      'future',
    );
    expect(
      container.read(upcomingBoardCompletedProvider(TaskQuery.day(day))).single.id,
      'today',
    );
  });

  test('Today reschedules only open tasks and reports partial failure', () async {
    final repository = _Tasks();
    final container = _container([], repository: repository);
    addTearDown(container.dispose);
    final day = DateTime(2026, 7, 3);
    final schedule = TaskSchedule.timed(
      start: DateTime(2026, 7, 1, 9),
      end: DateTime(2026, 7, 1, 10, 30),
    );
    final result = await container
        .read(todayViewModelProvider.notifier)
        .rescheduleOverdueToToday([
          _task('timed', schedule: schedule),
          _task('done', completed: true),
          _task('failed'),
          _task('deleted', deleted: true),
          _task('untimed'),
        ], day);
    expect(result, (moved: 2, failed: 1));
    expect(repository.updates.keys, ['timed', 'failed', 'untimed']);
    final moved = repository.updates['timed']!;
    expect(moved.start!.toLocal(), DateTime(2026, 7, 3, 9));
    expect(moved.duration, const Duration(minutes: 90));
    expect(repository.updates['untimed'], TaskSchedule.allDay(day));
  });
}

const _header = Align(
  alignment: Alignment.topCenter,
  child: TaskScopeHeader(scopeKey: 'today', title: 'Today', subtitle: '2 tasks'),
);

Widget _app(ProviderContainer container, Widget child) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: testAppBuilder,
    home: Scaffold(body: child),
  ),
);

ProviderContainer _container(
  List<TaskItem> tasks, {
  Stream<KanbanBoardSnapshot>? boardStream,
  _Tasks? repository,
}) => ProviderContainer(
  overrides: [
    taskRepositoryProvider.overrideWithValue(repository ?? _Tasks()),
    tasksByQueryProvider.overrideWith(
      (ref, query) => Stream.value([
        for (final task in tasks)
          if (task.isCompleted == (query.kind == TaskQueryKind.completed)) task,
      ]),
    ),
    if (boardStream != null)
      kanbanScreenBoardProvider('p1').overrideWith((ref) => boardStream),
    collaborationActorIdProvider.overrideWith((ref) async => 'me'),
    projectsProvider.overrideWith((ref) => Stream.value(const [])),
    labelsProvider.overrideWith((ref) => Stream.value(const [])),
    focusTickerProvider.overrideWith((ref) => Stream.value(DateTime(2026))),
    focusPresetsProvider.overrideWith((ref) => Stream.value(const [])),
    activeFocusRunProvider.overrideWith((ref) => Stream.value(null)),
    taskBlockingPolicyProvider.overrideWith((ref) => const Stream.empty()),
    taskBlockingConflictsProvider.overrideWith((ref) => Stream.value(const <String>{})),
  ],
);

class _Tasks extends Fake implements TaskRepository {
  final updates = <String, TaskSchedule>{};

  @override
  Future<Result<void>> updateTask(String id, UpdateTaskPatch patch) async {
    updates[id] = patch.schedule!;
    if (id == 'failed') return Result.error(StateError(id), StackTrace.current);
    return Result.capture<void>(() {});
  }
}

TaskItem _task(
  String id, {
  int priority = 4,
  String? parentId,
  bool completed = false,
  bool deleted = false,
  TaskSchedule? schedule,
  List<String>? assignees,
}) {
  final now = DateTime.utc(2026);
  return TaskItem(
    id: id,
    userId: 'u',
    content: id,
    projectId: 'p1',
    scopeId: assignees == null ? null : 'shared',
    assigneeIds: assignees ?? const [],
    priority: priority,
    description: 'Notes for $id',
    parentId: parentId,
    dueJson: schedule?.toJsonString(),
    status: completed ? 'completed' : 'open',
    completedFocusIntervals: 0,
    totalFocusSeconds: 0,
    orderKey: id,
    isDeleted: deleted,
    createdAt: now,
    updatedAt: now,
  );
}
