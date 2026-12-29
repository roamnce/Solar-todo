import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/domain/models/tasks/project_colors.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/core/view_models/shell_view_model.dart';
import 'package:pomodoist/ui/planning/view_models/today_view_model.dart';
import 'package:pomodoist/ui/tasks/widgets/project_color_picker.dart';

class MobileTasksDrawer extends ConsumerWidget {
  const MobileTasksDrawer({
    required this.location,
    required this.onDestinationSelected,
    this.dataReady = true,
    super.key,
  });

  final String location;
  final ValueChanged<String> onDestinationSelected;
  final bool dataReady;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final sidebar = dataReady
        ? ref.watch(shellSidebarViewModelProvider)
        : const ShellSidebarState(
            displayName: null,
            inboxCount: 0,
            todayCount: 0,
            upcomingCount: 0,
            projects: AsyncLoading(),
            projectTaskCounts: {},
          );
    final day = dataReady
        ? ref.watch(todayViewModelProvider.select((state) => state.day)).day
        : DateTime.now().day;
    return Drawer(
      key: const Key('mobile-tasks-drawer'),
      width: 304,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MobileDrawerDestinationTile(
                key: const ValueKey('sidebar-destination-/inbox'),
                label: context.l10n.navInbox,
                icon: LucideIcons.inbox,
                count: sidebar.inboxCount,
                countKey: const Key('sidebar-count-/inbox'),
                selected: _isSelected(location, '/inbox'),
                onTap: () => onDestinationSelected('/inbox'),
              ),
              _MobileDrawerDestinationTile(
                key: const ValueKey('sidebar-destination-/today'),
                label: context.l10n.navToday,
                leading: _TodayBadge(day: day),
                count: sidebar.todayCount,
                countKey: const Key('sidebar-count-/today'),
                selected: _isSelected(location, '/today'),
                onTap: () => onDestinationSelected('/today'),
              ),
              _MobileDrawerDestinationTile(
                key: const ValueKey('sidebar-destination-/upcoming'),
                label: context.l10n.navUpcoming,
                icon: LucideIcons.calendarDays,
                count: sidebar.upcomingCount,
                countKey: const Key('sidebar-count-/upcoming'),
                selected: _isSelected(location, '/upcoming'),
                onTap: () => onDestinationSelected('/upcoming'),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                child: Text(
                  context.l10n.navProjects,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.secondaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: _ProjectList(
                  projects: sidebar.projects,
                  projectTaskCounts: sidebar.projectTaskCounts,
                  location: location,
                  onDestinationSelected: onDestinationSelected,
                ),
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: colors.border),
              const SizedBox(height: 8),
              _MobileDrawerFooter(
                onTap: () => onDestinationSelected('/projects'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectList extends StatelessWidget {
  const _ProjectList({
    required this.projects,
    required this.projectTaskCounts,
    required this.location,
    required this.onDestinationSelected,
  });

  final AsyncValue<List<ProjectItem>> projects;
  final Map<String, int> projectTaskCounts;
  final String location;
  final ValueChanged<String> onDestinationSelected;

  @override
  Widget build(BuildContext context) => projects.when(
    loading: () => _ProjectMessage(
      _mobileDrawerCopy(context, '正在加载项目…', 'Loading projects…'),
      key: const Key('mobile-tasks-drawer-project-loading'),
    ),
    error: (_, _) => _ProjectMessage(
      _mobileDrawerCopy(context, '暂时无法加载项目', 'Unable to load projects'),
      key: const Key('mobile-tasks-drawer-project-error'),
    ),
    data: (items) {
      final visible = items
          .where(
            (project) =>
                !project.isArchived &&
                !project.isDeleted &&
                project.id != inboxProjectId,
          )
          .toList(growable: false);
      if (visible.isEmpty) {
        return _ProjectMessage(
          _mobileDrawerCopy(context, '暂无项目', 'No projects yet'),
          key: const Key('mobile-tasks-drawer-project-empty'),
        );
      }
      return ListView(
        padding: EdgeInsets.zero,
        children: [
          for (final project in visible)
            _MobileDrawerDestinationTile(
              key: ValueKey('sidebar-project-${project.id}'),
              label: project.name,
              leading: _ProjectBadge(project: project),
              count: projectTaskCounts[project.id] ?? 0,
              countKey: ValueKey('sidebar-project-count-${project.id}'),
              selected: _isSelected(location, '/project/${project.id}'),
              onTap: () => onDestinationSelected('/project/${project.id}'),
            ),
        ],
      );
    },
  );
}

class _ProjectMessage extends StatelessWidget {
  const _ProjectMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: context.appColors.secondaryText,
      ),
    ),
  );
}

class _MobileDrawerDestinationTile extends StatelessWidget {
  const _MobileDrawerDestinationTile({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.icon,
    this.leading,
    this.countKey,
    super.key,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? leading;
  final Key? countKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final foreground = selected ? colors.accent : colors.primaryText;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.accentTint : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  leading ??
                      _DrawerIconBadge(icon: icon!, color: foreground),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: foreground,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$count',
                    key: countKey,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: selected ? colors.accent : colors.secondaryText,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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
}

class _TodayBadge extends StatelessWidget {
  const _TodayBadge({required this.day});

  final int day;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox.square(
      dimension: 32,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.accentTint,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(LucideIcons.calendarDays, color: colors.accent, size: 22),
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '$day',
                key: const Key('mobile-tasks-drawer-today-date'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.accent,
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerIconBadge extends StatelessWidget {
  const _DrawerIconBadge({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 32,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.appColors.accentTint,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: color, size: 20),
    ),
  );
}

class _ProjectBadge extends StatelessWidget {
  const _ProjectBadge({required this.project});

  final ProjectItem project;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 32,
    child: Align(
      alignment: Alignment.center,
      child: SizedBox.square(
        dimension: 10,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: projectColorValue(effectiveProjectColor(project)),
            shape: BoxShape.circle,
          ),
        ),
      ),
    ),
  );
}

class _MobileDrawerFooter extends StatelessWidget {
  const _MobileDrawerFooter({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = _mobileDrawerCopy(context, '管理项目', 'Manage projects');
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        key: const Key('sidebar-projects-link'),
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.folder,
                    color: colors.secondaryText,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.secondaryText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    color: colors.secondaryText,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool _isSelected(String location, String path) {
  final current = _routePath(location);
  return current == path || current.startsWith('$path/');
}

String _routePath(String location) => Uri.tryParse(location)?.path ?? location;

String _mobileDrawerCopy(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
