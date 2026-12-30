import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pomodoist/config/providers.dart';
import 'package:pomodoist/data/repositories/projects/project_repository_impl.dart';
import 'package:pomodoist/data/repositories/tasks/task_repository_impl.dart';
import 'package:pomodoist/data/services/local/database/app_database.dart'
    show AppDatabase;
import 'package:pomodoist/data/services/local/outbox_service.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/domain/models/planning/quick_add_parser.dart';
import 'package:pomodoist/domain/use_cases/quick_add/quick_add_use_case.dart';
import 'package:pomodoist/ui/core/widgets/app_date_time_picker.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:pomodoist/ui/core/localization/app_localizations.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_view_model.dart';
import 'package:pomodoist/ui/tasks/view_models/quick_add_text_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_bar.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_compact_sheet.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_dialog.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_details.dart';
import 'package:pomodoist/ui/tasks/widgets/quick_add_time_wheel_dialog.dart';
import 'package:pomodoist/utils/clock.dart';

import 'support/test_app.dart';

const _header = Key('quick-add-sheet-header');
const _input = Key('sidebar-quick-add-input');
const _submit = Key('sidebar-quick-add-submit');
const _date = Key('quick-add-compact-date');
const _priority = Key('quick-add-compact-priority');
const _commentToggle = Key('quick-add-comment-toggle');
const _commentInput = Key('quick-add-comment-input');
const _timeCard = Key('quick-add-time-card');
const _timeConfirm = Key('quick-add-time-confirm');
const _search = Key('quick-add-project-search');

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double keyboard = 0,
  double textScale = 1,
  bool reduceMotion = false,
  bool saving = false,
  Brightness brightness = Brightness.dark,
  Locale locale = const Locale('en'),
  DateTime? defaultDate,
  String location = '/inbox',
  String initialText = '',
  Clock? clock,
  QuickAddUseCase? useCase,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: Uri.parse(location).path,
        builder: (context, state) => Scaffold(
          body: TextButton(
            onPressed: () => showQuickAddDialog(
              context,
              defaultDate: defaultDate,
              initialText: initialText,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (clock != null) clockProvider.overrideWithValue(clock),
        if (useCase != null) quickAddUseCaseProvider.overrideWithValue(useCase),
        focusPresetsProvider.overrideWith((ref) => Stream.value([])),
        projectsProvider.overrideWith(
          (ref) => Stream.value(const <ProjectItem>[]),
        ),
        labelsProvider.overrideWith((ref) => Stream.value(const <LabelItem>[])),
        if (saving)
          quickAddViewModelProvider.overrideWith2(_SavingQuickAdd.new),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: locale,
        theme: brightness == Brightness.dark
            ? AppTheme.dark()
            : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: testAppBuilder(context, child),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Rect _sheet(WidgetTester tester) =>
    tester.getRect(find.byType(QuickAddComposer));

Future<void> _tapVisibleHour(WidgetTester tester, int hour) async {
  final wheel = find.byType(ListWheelScrollView).first;
  final view = tester.widget<ListWheelScrollView>(wheel);
  final controller = view.controller! as FixedExtentScrollController;
  final bounds = tester.getRect(wheel);
  // Tap the row inside the viewport, independent of the curved text transform.
  final offset = view.itemExtent * (hour - controller.selectedItem);
  final point = bounds.center + Offset(0, offset);
  expect(bounds.contains(point), isTrue);
  final label = hour.toString().padLeft(2, '0');
  expect(find.descendant(of: wheel, matching: find.text(label)), findsOneWidget);
  await tester.tapAt(point);
}

Future<void> _swipe(WidgetTester tester, Offset offset) async {
  await tester.dragFrom(
    tester.getTopLeft(find.byKey(_header)) + const Offset(24, 24),
    offset,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadTestAppResources);

  for (final width in [390.0, 1000.0]) {
    for (final (location, expected, text) in [
      ('/today', DateTime(2026, 11, 6), 'Today '),
      ('/today?task=selected', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=2026-11-13', DateTime(2026, 11, 13), '2026-11-13 '),
      ('/upcoming?date=2024-02-29', DateTime(2024, 2, 29), '2024-02-29 '),
      ('/upcoming', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=2026-02-30', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=2026-13-01', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=2026-11-00', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=2026-1-3', DateTime(2026, 11, 6), 'Today '),
      ('/upcoming?date=invalid', DateTime(2026, 11, 6), 'Today '),
      ('/inbox', null, ''),
      ('/calendar?date=2026-11-13', null, ''),
    ]) {
      testWidgets('Quick Add inherits date from $location at $width px', (
        tester,
      ) async {
        await _open(
          tester,
          location: location,
          size: Size(width, 900),
          clock: FixedClock(DateTime(2026, 11, 6, 17, 45)),
        );
        expect(
          tester
              .widget<QuickAddComposer>(find.byType(QuickAddComposer))
              .defaultDate,
          expected,
        );
        final controller = tester
            .widget<TextField>(find.byKey(_input))
            .controller!;
        expect(controller.text, text);
        expect(
          controller.selection,
          TextSelection.collapsed(offset: text.length),
        );
        expect(
          const QuickAddParser()
              .parse(
                controller.text,
                now: DateTime(2026, 11, 6),
                defaultDate: tester
                    .widget<QuickAddComposer>(
                      find.byType(QuickAddComposer),
                    )
                    .defaultDate,
              )
              .schedule
              ?.displayDate,
          expected,
        );
      });
    }
  }

  testWidgets('explicit default date overrides the selected Upcoming day', (
    tester,
  ) async {
    await _open(
      tester,
      location: '/upcoming?date=2026-11-13',
      defaultDate: DateTime(2026, 11, 20),
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    expect(
      tester
          .widget<QuickAddComposer>(find.byType(QuickAddComposer))
          .defaultDate,
      DateTime(2026, 11, 20),
    );
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.text,
      '2026-11-20 ',
    );
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Today prefill is recognized in $locale', (tester) async {
      await _open(
        tester,
        location: '/today',
        locale: locale,
        clock: FixedClock(DateTime(2026, 11, 6)),
      );
      final context = tester.element(find.byKey(_input));
      final controller = tester
          .widget<TextField>(find.byKey(_input))
          .controller!;
      expect(controller.text, '${AppLocalizations.of(context).today} ');
      final parsed = const QuickAddParser().parse(
        '${controller.text}Report',
        now: DateTime(2026, 11, 6),
      );
      expect(parsed.content, 'Report');
      expect(parsed.schedule!.displayDate, DateTime(2026, 11, 6));
    });
  }

  testWidgets('existing initial text keeps its inherited date', (tester) async {
    await _open(
      tester,
      location: '/today',
      initialText: 'Report tomorrow',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.text,
      'Report tomorrow',
    );
    expect(
      tester
          .widget<QuickAddComposer>(find.byType(QuickAddComposer))
          .defaultDate,
      DateTime(2026, 11, 6),
    );
  });

  testWidgets('reopening and resizing preserve an edited draft', (
    tester,
  ) async {
    await _open(tester, location: '/today');
    await tester.enterText(find.byKey(_input), 'Report');
    final context = tester.element(find.byKey(_input));
    showQuickAddDialog(context);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1000, 900);
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddComposer), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.text,
      'Report',
    );
    expect(
      tester.widget<QuickAddDetails>(find.byType(QuickAddDetails)).defaultDate,
      isNull,
    );
  });

  for (final (input, expected, detailed) in <(String?, DateTime?, bool)>[
    (null, DateTime(2026, 11, 13), false),
    ('tomorrow Report', DateTime(2026, 11, 7), false),
    ('Report', null, false),
    ('Report', null, true),
  ]) {
    testWidgets(
      'prefilled draft saves $input with date $expected (detailed: $detailed)',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await tester.runAsync(db.ensureSeedData);
        final outbox = DriftOutboxService(db);
        final repository = DriftTaskRepository(db, outbox);
        await _open(
          tester,
          location: '/upcoming?date=2026-11-13',
          size: const Size(1000, 900),
          clock: FixedClock(DateTime(2026, 11, 6)),
          useCase: QuickAddUseCase(
            parser: const QuickAddParser(),
            taskRepository: repository,
            projectRepository: DriftProjectRepository(db, outbox),
            now: () => DateTime(2026, 11, 6),
          ),
        );
        final controller = tester
            .widget<TextField>(find.byKey(_input))
            .controller!;
        await tester.enterText(
          find.byKey(_input),
          input ?? '${controller.text}Report',
        );
        await tester.pumpAndSettle();
        if (detailed) {
          await tester.tap(find.byKey(const Key('quick-add-open-editor')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        }
        final saved = await tester.runAsync(() async {
          final task = repository
              .watchTasks(const TaskQuery.all())
              .firstWhere((tasks) => tasks.isNotEmpty);
          await tester.tap(
            find.byKey(detailed ? const Key('task-create-submit') : _submit),
          );
          return (await task.timeout(const Duration(seconds: 5))).single;
        });
        expect(saved!.content, 'Report');
        expect(saved.schedule?.displayDate, expected);
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'schedule menu saves one draft and time offsets keep the task date',
    (tester) async {
      await _open(tester, size: const Size(1000, 900));
      const original = 'Report 2026-11-02 23:55 90m p2';
      await tester.enterText(find.byKey(_input), original);
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TextField>(find.byKey(_input))
          .controller!;
      Future<void> menu() async {
        await tester.tap(
          find
              .descendant(
                of: find.byType(AppDateTimePicker),
                matching: find.byType(ShadButton),
              )
              .first,
        );
        await tester.pumpAndSettle();
      }

      await menu();
      expect(find.text('Date and time'), findsOneWidget);
      await tester.tap(find.text('Pick date'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('picker-date-input')),
        '11/04/2026',
      );
      expect(controller.text, original);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(controller.text, original);
      await menu();
      await tester.tap(find.text('Pick date'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('picker-date-input')),
        '11/04/2026',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      TaskSchedule parsed() => const QuickAddParser()
          .parse(controller.text, now: DateTime(2026, 11, 2))
          .schedule!;
      expect(parsed().displayDate, DateTime(2026, 11, 4));
      expect(parsed().duration, const Duration(minutes: 90));
      expect(parsed().start!.toLocal().hour, 23);
      expect(controller.text, contains('p2'));
      await menu();
      await tester.tap(find.text('Change time'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picker-offset-15')));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(parsed().displayDate, DateTime(2026, 11, 4));
      expect(parsed().start!.toLocal(), DateTime(2026, 11, 4, 0, 10));
      expect(parsed().duration, const Duration(minutes: 90));
      await menu();
      await tester.tap(
        find.text(
          AppLocalizations.of(tester.element(find.byKey(_input))).allDay,
        ),
      );
      await tester.pumpAndSettle();
      expect(parsed().isAllDay, isTrue);
      expect(parsed().displayDate, DateTime(2026, 11, 4));
      await menu();
      await tester.tap(find.text('Use default'));
      await tester.pumpAndSettle();
      expect(controller.text.trim().split(RegExp(r'\s+')), ['Report', 'p2']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reset returns Quick Add to its inherited date', (tester) async {
    await _open(
      tester,
      size: const Size(1000, 900),
      defaultDate: DateTime(2026, 11, 2),
    );
    await tester.enterText(find.byKey(_input), 'Report 2026-11-04');
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(find.byKey(_input)).controller!;
    await tester.tap(
      find
          .descendant(
            of: find.byType(AppDateTimePicker),
            matching: find.byType(ShadButton),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use default'));
    await tester.pumpAndSettle();
    final parsed = const QuickAddParser().parse(
      controller.text,
      now: DateTime(2026, 11, 1),
      defaultDate: DateTime(2026, 11, 2),
    );
    expect(parsed.schedule!.displayDate, DateTime(2026, 11, 2));
    expect(controller.text.trim(), 'Report');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'priority menu labels levels and preserves other draft metadata',
    (tester) async {
      await _open(tester);
      await tester.enterText(find.byKey(_input), 'Prepare report #Work p3 2p');
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TextField>(find.byKey(_input))
          .controller!;
      await tester.tap(find.byKey(_priority));
      await tester.pumpAndSettle();
      for (final label in ['Urgent', 'High', 'Normal', 'Low']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('Use default'), findsNothing);
      for (var priority = 1; priority <= 4; priority++) {
        final card = find.byKey(Key('quick-add-priority-$priority'));
        expect(
          find.descendant(of: card, matching: find.text('P$priority')),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const Key('quick-add-priority-1')));
      await tester.pumpAndSettle();
      expect(controller.text, 'Prepare report #Work p1 2p');
      expect(find.byTooltip('Priority 1'), findsOneWidget);
      expect(find.byKey(const Key('quick-add-chip-priority')), findsOneWidget);
      await tester.tap(find.byKey(const Key('quick-add-priority-4')));
      await tester.pumpAndSettle();
      expect(controller.text, 'Prepare report #Work p4 2p');
      expect(find.byKey(const Key('quick-add-chip-priority')), findsNothing);
      expect(find.byTooltip('Priority 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('priority menu supports scaled Russian text in $brightness', (
      tester,
    ) async {
      await _open(
        tester,
        size: const Size(320, 844),
        textScale: 2,
        brightness: brightness,
        locale: const Locale('ru'),
      );
      await tester.enterText(find.byKey(_input), 'Отчёт p3');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(_priority));
      await tester.tap(find.byKey(_priority));
      await tester.pumpAndSettle();
      expect(find.text('Обычный'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Низкий'));
      await tester.tap(find.text('Низкий'));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TextField>(find.byKey(_input))
          .controller!;
      expect(controller.text, 'Отчёт p4');
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    for (final width in [320.0, 390.0]) {
      testWidgets('mobile icon toolbar fits $width px in $brightness', (
        tester,
      ) async {
        await _open(
          tester,
          size: Size(width, 844),
          keyboard: 280,
          textScale: 2,
          brightness: brightness,
          initialText: 'Review p4',
        );
        await tester.pumpAndSettle();
        final buttons = find.byKey(const Key('quick-add-compact-date'));
        expect(buttons, findsOneWidget);
        for (final tray in [
          CompactQuickAddTray.project,
          CompactQuickAddTray.priority,
          CompactQuickAddTray.focus,
        ]) {
          expect(
            find.byKey(Key('quick-add-compact-${tray.name}')),
            findsOneWidget,
          );
        }
        expect(find.byKey(const Key('quick-add-comment-toggle')), findsOneWidget);
        expect(find.text('P4'), findsNothing);
        expect(find.byTooltip('Priority 4'), findsOneWidget);
        final rects = [
          for (final tray in CompactQuickAddTray.values)
            tester.getRect(
              find.byKey(
                tray == CompactQuickAddTray.comment
                    ? const Key('quick-add-comment-toggle')
                    : Key('quick-add-compact-${tray.name}'),
              ),
            ),
        ];
        for (final rect in rects) {
          expect(rect.size.width, greaterThanOrEqualTo(44));
          expect(rect.size.height, greaterThanOrEqualTo(44));
          expect(rect.top, rects.first.top);
          expect(rect.left, greaterThanOrEqualTo(14));
          expect(rect.right, lessThanOrEqualTo(width - 14));
          expect(rect.bottom, lessThanOrEqualTo(844 - 280));
        }
        for (var i = 1; i < rects.length; i++) {
          expect(rects[i].left - rects[i - 1].left, inInclusiveRange(42, 44));
        }
        await tester.tap(find.byIcon(LucideIcons.timer));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(find.byType(PageView), findsOneWidget);
        expect(tester.getSize(find.byType(PageView)).width, greaterThan(100));
        expect(find.byKey(_priority), findsOneWidget);
        await tester.tap(find.byTooltip('Increase estimate'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(_input)).controller!.text,
          contains('2p'),
        );
        await tester.tap(find.byIcon(LucideIcons.timer));
        await tester.pumpAndSettle();
        expect(find.byType(PageView), findsNothing);
        await tester.tap(find.byKey(const Key('quick-add-comment-toggle')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('quick-add-comment-input')),
          'Keep this comment',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: find.byKey(_commentToggle), matching: find.byType(Badge)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('ordinary keyboard dismissal restores natural sheet height', (
    tester,
  ) async {
    await _open(tester, size: const Size(320, 568), initialText: 'Review');
    final naturalHeight = _sheet(tester).height;
    for (final inset in [260.0, 120.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expect(_sheet(tester).height, closeTo(naturalHeight, 1));
      expect(_sheet(tester).height, lessThanOrEqualTo(568 * .86));
      expect(_sheet(tester).bottom, closeTo(568 - inset, 1));
    }
  });

  testWidgets('small-screen docking keeps the sheet top and height cap', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(320, 568),
      keyboard: 260,
      textScale: 1.5,
      initialText: 'Prepare the quarterly report for the whole team '
          'tomorrow #Work p2 3p',
    );
    final top = _sheet(tester).top;
    expect(_sheet(tester).height, closeTo(568 * .86 - 260, 1));
    await tester.tap(find.byKey(_date));
    for (final inset in [260.0, 200.0, 130.0, 60.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_sheet(tester).height, lessThanOrEqualTo(568 * .86));
      expect(_sheet(tester).top, closeTo(top, 1));
    }
    expect(find.byKey(_submit).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'priority selection keeps input stable through keyboard transitions',
    (tester) async {
      await _open(tester, keyboard: 280);
      tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
      tester.view.padding = const FakeViewPadding(top: 44);
      await tester.enterText(find.byKey(_input), 'Review p4');
      await tester.pumpAndSettle();
      final inputTop = tester.getTopLeft(find.byKey(_input)).dy;
      final headerTop = tester.getTopLeft(find.byKey(_header)).dy;
      await tester.tap(find.byTooltip('Priority 4'));
      await tester.pumpAndSettle();
      for (final inset in [280.0, 220.0, 100.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        tester.view.padding = FakeViewPadding(
          top: 44,
          bottom: inset == 0 ? 34 : 0,
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byKey(_input)).dy, closeTo(inputTop, 1));
        expect(
          tester.getTopLeft(find.byKey(_header)).dy,
          closeTo(headerTop, 1),
        );
      }
      await tester.tap(find.byKey(const Key('quick-add-priority-1')));
      await tester.pumpAndSettle();
      final input = tester.widget<TextField>(find.byKey(_input));
      expect(input.controller!.text, 'Review p1');
      await tester.tap(find.byKey(_input));
      for (final inset in [100.0, 220.0, 280.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        tester.view.padding = const FakeViewPadding(top: 44);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byKey(_input)).dy, closeTo(inputTop, 1));
      }
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(700, 430);
      await tester.pumpAndSettle();
      expect(_sheet(tester).height, lessThanOrEqualTo(430 * .86));
      expect(_sheet(tester).bottom, lessThanOrEqualTo(430));
      expect(
        tester.widget<TextField>(find.byKey(_input)).controller,
        same(input.controller),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final expanded in [false, true]) {
    testWidgets('mobile metadata trays remain inline, expanded=$expanded', (
      tester,
    ) async {
      await _open(
        tester,
        keyboard: 280,
        initialText: 'Review',
        reduceMotion: true,
      );
      if (expanded) await _swipe(tester, const Offset(0, -100));
      await tester.tap(find.byKey(const Key('quick-add-compact-date')));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byTooltip('Previous month'), findsOneWidget);
      expect(find.byKey(_timeCard), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(_submit)).dy,
        lessThan(tester.getTopLeft(find.byTooltip('Previous month')).dy),
      );
      if (!expanded) expect(_sheet(tester).top, greaterThan(0));
      await tester.tap(find.byKey(const Key('quick-add-compact-project')));
      await tester.pumpAndSettle();
      expect(find.byKey(_search), findsOneWidget);
      expect(find.byTooltip('Previous month'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('project search stays usable when the keyboard returns', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(320, 568),
      keyboard: 260,
      initialText: 'Report',
    );
    await tester.tap(find.byKey(const Key('quick-add-compact-project')));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    final search = find.byKey(_search);
    await tester.enterText(search, 'Work');
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(search.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(search).dy, lessThanOrEqualTo(308));
    expect(tester.widget<TextField>(search).controller!.text, 'Work');
    expect(find.byKey(_submit).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching from focused project search docks the date tray', (
    tester,
  ) async {
    await _open(tester, initialText: 'Report');
    await tester.tap(find.byKey(const Key('quick-add-compact-project')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_search), 'Work');
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final editable = find.descendant(
      of: find.byKey(_search),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editable).focusNode.hasFocus, isTrue);
    final top = _sheet(tester).top;
    await tester.tap(find.byKey(_date));
    for (final inset in [280.0, 210.0, 140.0, 70.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_sheet(tester).top, closeTo(top, 1));
    }
    expect(find.byKey(_search), findsNothing);
    expect(find.byKey(_timeCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty sheet is compact and metadata still follows the input', (
    tester,
  ) async {
    await _open(tester);
    expect(_sheet(tester).height, lessThan(230));
    final emptyHeight = _sheet(tester).height;
    await tester.enterText(
      find.byKey(_input),
      'Prepare report tomorrow #Work 2p',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-comment-toggle')), findsOneWidget);
    expect(find.byType(QuickAddCompactPanel), findsOneWidget);
    expect(_sheet(tester).height, greaterThan(emptyHeight));
    await tester.enterText(find.byKey(_input), '');
    await tester.pumpAndSettle();
    expect(_sheet(tester).height, closeTo(emptyHeight, 1));
  });

  testWidgets('comment toggles independently of the active inline tray', (
    tester,
  ) async {
    await _open(tester, initialText: 'Prepare report p2');
    await tester.tap(find.byKey(const Key('quick-add-compact-priority')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-priority-1')), findsOneWidget);
    expect(find.byTooltip('Previous month'), findsNothing);

    await tester.tap(find.byKey(const Key('quick-add-compact-date')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous month'), findsOneWidget);
    expect(find.byKey(const Key('quick-add-priority-1')), findsNothing);

    await tester.tap(find.byKey(const Key('quick-add-comment-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-comment-input')), findsOneWidget);
    expect(find.byKey(_date), findsOneWidget);
    expect(find.byKey(_timeCard), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(_commentInput)).dy,
      lessThan(tester.getTopLeft(find.byKey(_priority)).dy),
    );
  });

  testWidgets('compact comment is submitted as task description', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(db.ensureSeedData);
    final outbox = DriftOutboxService(db);
    final repository = DriftTaskRepository(db, outbox);
    await _open(
      tester,
      useCase: QuickAddUseCase(
        parser: const QuickAddParser(),
        taskRepository: repository,
        projectRepository: DriftProjectRepository(db, outbox),
        now: () => DateTime(2026, 11, 6),
      ),
    );
    await tester.enterText(find.byKey(_input), 'Prepare report');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-comment-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-add-comment-input')),
      'Bring originals',
    );
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() async {
      final task = repository
          .watchTasks(const TaskQuery.all())
          .firstWhere((tasks) => tasks.isNotEmpty);
      await tester.tap(find.byKey(_submit));
      return (await task.timeout(const Duration(seconds: 5))).single;
    });
    expect(saved!.description, 'Bring originals');
    await tester.pumpAndSettle();
  });

  testWidgets('title edits immediately enable and disable compact Add', (
    tester,
  ) async {
    await _open(
      tester,
      location: '/today',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    final title = tester.widget<TextField>(find.byKey(_input));
    expect(title.style!.fontSize, 18);
    expect(title.style!.fontWeight, FontWeight.w600);
    expect(title.decoration!.focusedBorder, InputBorder.none);
    expect(title.decoration!.filled, isFalse);
    expect(title.decoration!.hintText, isNotEmpty);
    final submit = find.byKey(_submit);
    final opacity = find.descendant(of: submit, matching: find.byType(Opacity));
    expect(tester.getSize(submit), const Size.square(44));
    expect(title.controller!.text, 'Today ');
    expect(tester.widget<InkWell>(submit).onTap, isNull);
    for (final (text, enabled) in [
      ('Today Report', true),
      ('p1', false),
      ('#Work', false),
      ('2026-11-06', false),
      ('   ', false),
      ('Report', true),
      ('', false),
    ]) {
      await tester.enterText(find.byKey(_input), text);
      await tester.pump();
      expect(tester.widget<InkWell>(submit).onTap != null, enabled);
      expect(tester.widget<Opacity>(opacity).opacity, enabled ? 1 : .35);
    }
  });

  testWidgets('pills switch trays below a grouped toolbar without expanding', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(390, 568),
      initialText: 'Review 2026-11-06 12:00 p2 3p',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    final colors = tester.element(find.byKey(_input)).appColors;
    BoxDecoration background(Finder target) => tester
        .widget<Container>(
          find.descendant(of: target, matching: find.byType(Container)).first,
        )
        .decoration! as BoxDecoration;
    final date = find.byKey(const Key('quick-add-chip-date'));
    final project = find.byKey(const Key('quick-add-chip-project'));
    final priority = find.byKey(const Key('quick-add-chip-priority'));
    final focus = find.byKey(const Key('quick-add-chip-focus'));
    expect(find.text('Today 12:00'), findsOneWidget);
    expect(background(date).border, isNull);
    expect(background(date).color, colors.quickAddBackground(colors.success));
    final dateColor = colors.quickAddStyle(colors.success).color;
    expect(
      tester.widget<Text>(find.text('Today 12:00')).style!.color,
      dateColor,
    );
    final icon = find.descendant(of: date, matching: find.byType(Icon));
    expect(IconTheme.of(tester.element(icon)).color, dateColor);
    expect(background(project).color, colors.quickAddBackground(colors.info));
    expect(background(priority).color, colors.quickAddBackground(colors.warning));
    expect(background(focus).color, colors.accentTint);
    expect(background(find.byKey(_date)).color, Colors.transparent);
    expect(find.byType(Badge), findsNWidgets(2));
    expect(
      tester.getBottomLeft(date).dy,
      lessThan(tester.getTopLeft(find.byKey(_date)).dy),
    );
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(background(find.byKey(_date)).color, colors.accentTint);
    expect(_sheet(tester).height, closeTo(568 * .86, 1));
    final toolbar = tester.getRect(find.byKey(_submit));
    await tester.ensureVisible(find.text('Clear date'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_submit)), toolbar);
    expect(find.text('Clear date').hitTestable(), findsOneWidget);
    await tester.tap(priority);
    await tester.pumpAndSettle();
    expect(background(find.byKey(_date)).color, Colors.transparent);
    expect(background(find.byKey(_priority)).color, colors.accentTint);
    expect(find.byKey(_timeCard), findsNothing);
    expect(find.text('High'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('High')).dy,
      greaterThan(tester.getBottomLeft(find.byKey(_priority)).dy),
    );
    await tester.tap(focus);
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    await tester.tap(project);
    await tester.pumpAndSettle();
    expect(find.byKey(_search), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
  });

  testWidgets('comment respects composition, Shift+Enter and title focus', (
    tester,
  ) async {
    await _open(tester, initialText: 'Review');
    await tester.tap(find.byKey(_commentToggle));
    await tester.pumpAndSettle();
    final comment = find.byKey(_commentInput);
    await tester.enterText(comment, 'Note');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(comment);
    expect(field.style!.fontSize, 13);
    final controller = field.controller!;
    controller.value = controller.value.copyWith(
      composing: const TextRange(start: 0, end: 4),
    );
    field.onSubmitted!('Note');
    await tester.pump();
    expect(comment, findsOneWidget);
    controller.clearComposing();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.text, 'Note\n');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(comment, findsNothing);
    expect(tester.widget<TextField>(find.byKey(_input)).focusNode!.hasFocus, isTrue);
    await tester.tap(find.byKey(_commentToggle));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(comment).controller!.text, 'Note\n');
  });

  testWidgets('calendar renders Sunday first and only the visible month', (
    tester,
  ) async {
    await _open(
      tester,
      initialText: 'Review 2026-12-30 14:30 90m p2',
      clock: FixedClock(DateTime(2026, 12, 29)),
      locale: const Locale('zh'),
    );
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    final header = find.byKey(const Key('quick-add-weekdays'));
    final context = tester.element(header);
    final labels = tester.widgetList<Text>(
      find.descendant(of: header, matching: find.byType(Text)),
    );
    expect(
      labels.map((label) => label.data),
      MaterialLocalizations.of(context).narrowWeekdays,
    );
    expect(labels.length, 7);
    expect(find.text('12月'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('29')).style!.color,
      context.appColors.accent,
    );
    expect(
      tester.widget<Text>(find.text('30')).style!.color,
      context.appColors.onAccent,
    );
    final l10n = AppLocalizations.of(context);
    await tester.tap(find.byTooltip(l10n.nextMonth));
    await tester.pumpAndSettle();
    expect(find.text('2027年 1月'), findsOneWidget);
    await tester.tap(find.text('6'));
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byKey(_input)).controller!.text;
    final schedule = const QuickAddParser().parse(text).schedule!;
    expect(schedule.start!.toLocal(), DateTime(2027, 1, 6, 14, 30));
    expect(schedule.duration, const Duration(minutes: 90));
    expect(text, contains('p2'));
    await tester.tap(find.byTooltip(l10n.nextMonth));
    await tester.pumpAndSettle();
    expect(find.text('28'), findsOneWidget);
    expect(find.text('29'), findsNothing);
    expect(find.text('31'), findsNothing);
  });

  testWidgets('time wheels apply on confirm and retain the all-day draft', (
    tester,
  ) async {
    await _open(
      tester,
      initialText: 'Report 2026-11-06 p2',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    final controller = tester.widget<TextField>(find.byKey(_input)).controller!;
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All day'));
    await tester.pumpAndSettle();
    final wheels = find.byType(ListWheelScrollView);
    expect(wheels, findsNWidgets(2));
    expect(tester.getSize(wheels.first).height, 196);
    expect(tester.widget<ListWheelScrollView>(wheels.first).itemExtent, 40);
    int selected(Finder wheel) =>
        (tester.widget<ListWheelScrollView>(wheel).controller!
                as FixedExtentScrollController)
            .selectedItem;
    expect(selected(wheels.first), 12);
    expect(selected(wheels.last), 0);
    await _tapVisibleHour(tester, 13);
    await tester.pumpAndSettle();
    expect(selected(wheels.first), 13);
    await tester.drag(wheels.last, const Offset(0, -80));
    await tester.pumpAndSettle();
    final minute = selected(wheels.last);
    expect(minute, greaterThan(0));
    expect(controller.text, 'Report 2026-11-06 p2');
    await tester.tap(find.byKey(_timeConfirm));
    await tester.pumpAndSettle();
    TaskSchedule parsed() => const QuickAddParser().parse(controller.text).schedule!;
    expect(parsed().start!.toLocal(), DateTime(2026, 11, 6, 13, minute));
    expect(controller.text, contains('p2'));
    await tester.tap(find.byTooltip('All day'));
    await tester.pumpAndSettle();
    expect(parsed().isAllDay, isTrue);
    expect(parsed().displayDate, DateTime(2026, 11, 6));
    await tester.tap(find.text('Time'));
    await tester.pumpAndSettle();
    expect(selected(wheels.first), 13);
    expect(selected(wheels.last), minute);
    await tester.tap(find.byTooltip('Enter time'));
    await tester.pumpAndSettle();
    final input = find.byKey(const Key('quick-add-time-input'));
    await tester.enterText(input, '24:60');
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(_timeConfirm)).onPressed, isNull);
    await tester.enterText(input, '23:59');
    await tester.pump();
    await tester.tap(find.byTooltip('Time wheels'));
    await tester.pumpAndSettle();
    expect(selected(wheels.first), 23);
    expect(selected(wheels.last), 59);
    await tester.tap(find.byKey(_timeConfirm));
    await tester.pumpAndSettle();
    expect(parsed().start!.toLocal(), DateTime(2026, 11, 6, 23, 59));
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirm uses the tapped hour before wheel animation settles', (
    tester,
  ) async {
    await _open(tester, initialText: 'Review 2026-11-06 10:30');
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_timeCard));
    await tester.pumpAndSettle();
    await _tapVisibleHour(tester, 11);
    await tester.pump();
    await tester.tap(find.byKey(_timeConfirm));
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byKey(_input)).controller!.text;
    final schedule = const QuickAddParser().parse(text).schedule!;
    expect(schedule.start!.toLocal(), DateTime(2026, 11, 6, 11, 30));
  });

  testWidgets('dragging during a wheel animation saves the settled hour', (
    tester,
  ) async {
    await _open(tester, initialText: 'Review 2026-11-06 10:00');
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_timeCard));
    await tester.pumpAndSettle();
    final hour = find.byType(ListWheelScrollView).first;
    final controller = tester.widget<ListWheelScrollView>(hour).controller!
        as FixedExtentScrollController;
    expect(controller.selectedItem, 10);
    await _tapVisibleHour(tester, 12);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(controller.position.isScrollingNotifier.value, isTrue);
    await tester.drag(hour, const Offset(0, 24));
    await tester.pumpAndSettle();
    final settledHour = controller.selectedItem;
    expect(settledHour, isNot(12));
    await tester.tap(find.byKey(_timeConfirm));
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byKey(_input)).controller!.text;
    final schedule = const QuickAddParser().parse(text).schedule!;
    expect(schedule.start!.toLocal(), DateTime(2026, 11, 6, settledHour));
  });

  testWidgets('wheel labels and values follow arrow key steps', (tester) async {
    await _open(tester, initialText: 'Review 2026-11-06 10:30');
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_timeCard));
    await tester.pumpAndSettle();
    final wheels = find.byType(ListWheelScrollView);
    final material = MaterialLocalizations.of(tester.element(wheels.first));
    for (final (wheel, label, key, value) in [
      (
        wheels.first,
        material.timePickerHourLabel,
        LogicalKeyboardKey.arrowDown,
        '11',
      ),
      (
        wheels.last,
        material.timePickerMinuteLabel,
        LogicalKeyboardKey.arrowUp,
        '29',
      ),
    ]) {
      await tester.tap(wheel);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      final semantics = tester.getSemantics(find.bySemanticsLabel(label));
      expect(semantics.getSemanticsData().value, value);
    }
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Back dismisses typed time first after the keyboard closes', (
    tester,
  ) async {
    const draft = 'Review 2026-11-06 10:30 90m p2';
    await _open(tester, initialText: draft);
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_timeCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Enter time'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('quick-add-time-input')),
      '14:45',
    );
    for (final inset in [280.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expect(isCompactTimeWheelDialogOpen, isTrue);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(isCompactTimeWheelDialogOpen, isFalse);
    expect(find.byKey(const Key('quick-add-time-dialog')), findsNothing);
    expect(find.byKey(_timeCard).hitTestable(), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.text,
      draft,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddComposer), findsNothing);
  });

  testWidgets('cancel, Escape, Back and barrier dismiss only time selection', (
    tester,
  ) async {
    const draft = 'Review 2026-11-06 10:30 90m';
    await _open(tester, initialText: draft);
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    for (final action in ['cancel', 'escape', 'back', 'barrier']) {
      await tester.tap(find.byKey(_timeCard));
      await tester.pumpAndSettle();
      final wheels = find.byType(ListWheelScrollView);
      expect(wheels, findsNWidgets(2));
      await tester.drag(wheels.first, const Offset(0, -64));
      await tester.pumpAndSettle();
      switch (action) {
        case 'cancel':
          await tester.tap(find.text('Cancel'));
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'back':
          await tester.binding.handlePopRoute();
        case 'barrier':
          await tester.tapAt(const Offset(10, 10));
      }
      await tester.pumpAndSettle();
      expect(wheels, findsNothing);
      expect(find.byKey(_timeCard).hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(_input)).controller!.text, draft);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing an inherited date survives resizing to desktop', (
    tester,
  ) async {
    await _open(tester, initialText: 'Report', defaultDate: DateTime(2026, 11, 6));
    await tester.tap(find.byKey(_date));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear date'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quick-add-chip-date')), findsNothing);
    expect(find.text('Clear date'), findsNothing);
    expect(tester.widget<TextField>(find.byKey(_input)).controller!.text, 'Report');
    tester.view.physicalSize = const Size(1000, 844);
    await tester.pumpAndSettle();
    final details = tester.widget<QuickAddDetails>(
      find.byType(QuickAddDetails),
    );
    expect(details.defaultDate, isNull);
    expect(details.controller.text, 'Report');
  });

  testWidgets('compact date tray clears time and date tokens', (tester) async {
    await _open(
      tester,
      initialText: 'Review 2026-11-06 10:30',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    final controller = tester.widget<TextField>(find.byKey(_input)).controller!;
    await tester.tap(find.byKey(const Key('quick-add-compact-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('All day'));
    await tester.pumpAndSettle();
    expect(
      const QuickAddParser().parse(controller.text).schedule?.isAllDay,
      isTrue,
    );
    await tester.tap(find.text('Clear date'));
    await tester.pumpAndSettle();
    expect(const QuickAddParser().parse(controller.text).schedule, isNull);
  });

  testWidgets('date tray follows an external month change while closed', (
    tester,
  ) async {
    await _open(
      tester,
      initialText: 'Review 2026-11-06',
      clock: FixedClock(DateTime(2026, 11, 6)),
    );
    final controller = tester.widget<TextField>(find.byKey(_input)).controller!;
    await tester.tap(find.byKey(const Key('quick-add-compact-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-compact-date')));
    await tester.pumpAndSettle();

    controller.value = const TextEditingValue(text: 'Review 2027-01-06');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-compact-date')));
    await tester.pumpAndSettle();
    expect(find.text('Jan 2027'), findsOneWidget);
    controller.text = 'Review';
    await tester.pumpAndSettle();
    expect(find.text('Nov'), findsOneWidget);
  });

  testWidgets('compact project search and external A to B change clear group', (
    tester,
  ) async {
    final controller = QuickAddTextController()..text = 'Task';
    String? kanbanStatusId = 'status-alpha';
    final projects = [
      _testProject(inboxProjectId, 'Inbox'),
      _testProject('project-alpha', 'Alpha'),
      _testProject('project-beta', 'Beta'),
      _testProject('unsupported', ' leading'),
      for (var i = 1; i <= 6; i++) _testProject('extra-$i', 'Extra $i'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          focusPresetsProvider.overrideWith((_) => Stream.value([])),
          labelsProvider.overrideWith((_) => Stream.value(const <LabelItem>[])),
          projectsProvider.overrideWith((_) => Stream.value(projects)),
          kanbanScreenBoardProvider.overrideWith(
            (_, _) => Stream.value(_testKanbanSnapshot(projects)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => QuickAddCompactPanel(
                controller: controller,
                header: const SizedBox(height: 48),
                input: TextField(controller: controller),
                comment: null,
                commentExpanded: false,
                commentHasContent: false,
                enabled: true,
                defaultDate: null,
                defaultPriority: null,
                projectId: 'project-alpha',
                kanbanStatusId: kanbanStatusId,
                onChanged: () {},
                onCommentToggle: () {},
                onKanbanStatusChanged: (value) =>
                    setState(() => kanbanStatusId = value),
                submit: const SizedBox.shrink(),
                expanded: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-compact-project')));
    await tester.pumpAndSettle();
    final search = find.byKey(_search);
    expect(search, findsOneWidget);
    expect(tester.getSize(search).height, 36);
    final editableSearch = find.descendant(
      of: search,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editableSearch).focusNode.hasFocus, isFalse);
    expect(find.byType(ChoiceChip), findsNothing);
    final picker = find.byKey(const Key('quick-add-project-list'));
    expect(tester.getSize(picker).height, 158);
    final unsupported = find.byTooltip(
      AppLocalizations.of(tester.element(search)).quickAddProjectNameUnsupported,
    );
    expect(
      tester.widget<InkWell>(
        find.descendant(of: unsupported, matching: find.byType(InkWell)),
      ).onTap,
      isNull,
    );
    expect(find.text('Alpha · Doing'), findsOneWidget);
    await tester.tap(find.text('Unassigned'));
    await tester.pumpAndSettle();
    expect(kanbanStatusId, isNull);
    await tester.tap(find.text('Doing'));
    await tester.pumpAndSettle();
    expect(kanbanStatusId, 'status-alpha');
    await tester.enterText(search, 'not found');
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizations.of(tester.element(search)).noProjects),
      findsOneWidget,
    );
    await tester.enterText(search, 'Beta');
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('Alpha')), findsNothing);
    expect(find.descendant(of: picker, matching: find.text('Beta')), findsWidgets);

    expect(tester.widget<EditableText>(editableSearch).focusNode.hasFocus, isTrue);
    expect(tester.getSize(picker).height, lessThanOrEqualTo(158));
    await tester.tap(find.byKey(_priority));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-compact-project')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'Beta');
    controller.value = const TextEditingValue(text: 'Task #Beta');
    await tester.pumpAndSettle();
    expect(kanbanStatusId, isNull);
    await tester.tap(find.text('Doing'));
    await tester.pumpAndSettle();
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    final inbox = find.descendant(of: picker, matching: find.text('Inbox'));
    await tester.tap(inbox.hitTestable());
    await tester.pumpAndSettle();
    expect(kanbanStatusId, isNull);
    expect(find.byTooltip('Project: Inbox'), findsOneWidget);
    final parsed = const QuickAddParser().parse(controller.text);
    expect(parsed.content, 'Task');
    expect(parsed.project, 'Inbox');
  });

  testWidgets('synthetic unassigned status is submitted as null', (tester) async {
    String? submittedStatusId = 'unset';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickAddViewModelProvider.overrideWith2(
            (identity) => _CapturingQuickAdd(
              identity,
              (value) => submittedStatusId = value,
            ),
          ),
          focusPresetsProvider.overrideWith((_) => Stream.value([])),
          labelsProvider.overrideWith((_) => Stream.value(const <LabelItem>[])),
          projectsProvider.overrideWith(
            (_) => Stream.value(const <ProjectItem>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: testAppBuilder,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: QuickAddComposer(
              compact: true,
              initialText: 'Task',
              kanbanStatusId: 'project-kanban-unassigned:project-alpha',
              onCompleted: () {},
              onCancel: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(_input), 'p1 #Work');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(submittedStatusId, 'unset');
    await tester.enterText(find.byKey(_input), 'Task');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_submit));
    await tester.pumpAndSettle();
    expect(submittedStatusId, isNull);
  });

  testWidgets('swipe up retains draft, selection and focus and pins actions', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(
      find.byKey(_input),
      'Prepare report tomorrow #Work 2p',
    );
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(_input));
    field.controller!.selection = const TextSelection(
      baseOffset: 2,
      extentOffset: 6,
    );
    await tester.pumpAndSettle();
    final value = field.controller!.value;
    await _swipe(tester, const Offset(0, -100));
    expect(_sheet(tester).top, closeTo(0, 1));
    expect(_sheet(tester).height, closeTo(844, 1));
    final expanded = tester.widget<TextField>(find.byKey(_input));
    expect(expanded.controller, same(field.controller));
    expect(expanded.controller!.value, value);
    expect(expanded.focusNode!.hasFocus, isTrue);
    expect(tester.getBottomRight(find.byKey(_submit)).dy, greaterThan(800));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(_sheet(tester).bottom, closeTo(544, 1));
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.value,
      value,
    );
    await _swipe(tester, const Offset(0, 100));
    expect(find.byType(QuickAddComposer), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(_sheet(tester).height, lessThan(230));
  });

  testWidgets('downward swipe closes compact sheet', (tester) async {
    await _open(tester);
    await _swipe(tester, const Offset(0, 100));
    expect(find.byType(QuickAddComposer), findsNothing);
  });

  testWidgets('a 48 pixel upward swipe expands only after release', (
    tester,
  ) async {
    await _open(tester);
    final initial = _sheet(tester);
    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byKey(_header)) + const Offset(24, 24),
    );
    await gesture.moveBy(const Offset(0, -48));
    await tester.pump();
    expect(_sheet(tester), initial);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_sheet(tester).height, closeTo(844, 1));
  });

  testWidgets('header follows the visible sheet top during expansion', (
    tester,
  ) async {
    await _open(tester);
    final compactHeight = _sheet(tester).height;
    await tester.tap(find.byKey(const Key('quick-add-sheet-expand')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final header = tester.getRect(find.byKey(_header));
    expect(header.top, greaterThan(0));
    expect(header.top, lessThan(844 - compactHeight));
    expect(tester.hitTestOnBinding(header.center).path, isNotEmpty);
    expect(_sheet(tester).top, closeTo(header.top, 1));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'short, horizontal and cancelled gestures leave sheet unchanged',
    (tester) async {
      await _open(tester);
      final initial = _sheet(tester);
      await _swipe(tester, const Offset(0, -30));
      expect(_sheet(tester), initial);
      await _swipe(tester, const Offset(120, -60));
      expect(_sheet(tester), initial);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(_header)),
      );
      await gesture.moveBy(const Offset(0, -100));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(_sheet(tester), initial);
    },
  );

  testWidgets('comment draft and scrolling do not trigger panel gestures', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(find.byKey(_input), 'Prepare report');
    await tester.pumpAndSettle();
    final compact = _sheet(tester);
    await tester.drag(find.byType(QuickAddCompactPanel), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(_sheet(tester), compact);
    await tester.drag(find.byKey(_input), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(_sheet(tester), compact);
    await tester.tap(find.byKey(const Key('quick-add-comment-toggle')));
    await tester.pumpAndSettle();
    final comment = find.byKey(const Key('quick-add-comment-input'));
    await tester.enterText(comment, 'Bring originals\nSecond line\nThird line');
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(comment).controller;
    await _swipe(tester, const Offset(0, -100));
    expect(tester.widget<TextField>(comment).controller, same(controller));
    expect(controller!.text, 'Bring originals\nSecond line\nThird line');
    final headerTop = tester.getTopLeft(find.byKey(_header));
    final submitBottom = tester.getBottomRight(find.byKey(_submit));
    await tester.drag(comment, const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddComposer), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(_header)), headerTop);
    expect(tester.getBottomRight(find.byKey(_submit)), submitBottom);
  });

  for (final brightness in Brightness.values) {
    testWidgets('small screen, keyboard and scaled text fit in $brightness', (
      tester,
    ) async {
      await _open(
        tester,
        size: const Size(320, 568),
        keyboard: 260,
        textScale: 1.5,
        brightness: brightness,
      );
      await tester.enterText(
        find.byKey(_input),
        'Prepare report tomorrow #Work 2p',
      );
      await tester.pumpAndSettle();
      for (final key in [
        _date,
        const Key('quick-add-compact-project'),
        _priority,
        const Key('quick-add-compact-focus'),
        _commentToggle,
      ]) {
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();
        expect(find.byKey(_submit).hitTestable(), findsOneWidget);
        expect(find.byKey(key).hitTestable(), findsOneWidget);
        expect(tester.getBottomRight(find.byKey(_submit)).dy, lessThanOrEqualTo(308));
        expect(tester.takeException(), isNull);
      }
      await _swipe(tester, const Offset(0, -100));
      expect(_sheet(tester).bottom, closeTo(308, 1));
      expect(_sheet(tester).top, closeTo(0, 1));
      expect(
        tester.getBottomRight(find.byKey(_submit)).dy,
        lessThanOrEqualTo(308),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'handle expands accessibly without animation under Reduce Motion',
    (tester) async {
      await _open(tester, reduceMotion: true);
      final handle = find.byKey(const Key('quick-add-sheet-expand'));
      expect(
        tester.getSemantics(handle).getSemanticsData().label,
        'Expand editor',
      );
      await tester.tap(handle);
      await tester.pump();
      expect(_sheet(tester).height, closeTo(844, 1));
    },
  );

  testWidgets('header gestures cannot dismiss or expand while saving', (
    tester,
  ) async {
    await _open(tester, saving: true);
    final initial = _sheet(tester);
    await _swipe(tester, const Offset(0, -100));
    expect(_sheet(tester), initial);
    await _swipe(tester, const Offset(0, 100));
    expect(_sheet(tester), initial);
  });
}

ProjectItem _testProject(String id, String name) => ProjectItem(
  id: id,
  userId: 'user-1',
  name: name,
  orderKey: id,
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

KanbanBoardSnapshot _testKanbanSnapshot(List<ProjectItem> projects) {
  final now = DateTime(2026, 1, 1);
  return KanbanBoardSnapshot(
    statuses: [
      KanbanStatus(
        id: 'status-alpha',
        userId: 'user-1',
        name: 'Doing',
        orderKey: '1',
        createdAt: now,
        updatedAt: now,
      ),
    ],
    settings: KanbanSettings(
      id: 'kanban-settings-test',
      userId: 'user-1',
      selectedProjectIds: const [],
      focusStatusLabelId: '',
      createdAt: now,
      updatedAt: now,
    ),
    focusedStatusId: '',
    availableProjects: projects,
    cardsByStatusId: const {},
  );
}

class _CapturingQuickAdd extends QuickAddViewModel {
  _CapturingQuickAdd(super.identity, this.onSubmitted);

  final ValueChanged<String?> onSubmitted;

  @override
  Future<String?> submit({
    int? priority,
    DateTime? defaultDate,
    String? projectId,
    String? kanbanStatusId,
    String? labelId,
  }) async {
    onSubmitted(kanbanStatusId);
    return 'task-1';
  }
}

class _SavingQuickAdd extends QuickAddViewModel {
  _SavingQuickAdd(super.identity);

  @override
  QuickAddState build() =>
      (draft: '', description: '', result: const AsyncLoading());
}
