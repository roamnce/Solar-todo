import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shadcn_ui/shadcn_ui.dart' show LucideIcons;
import 'package:pomodoist/domain/models/tasks/project_colors.dart';
import 'package:pomodoist/domain/models/tasks/task_models.dart';
import 'package:pomodoist/ui/core/localization/app_l10n.dart';
import 'package:pomodoist/ui/core/themes/app_motion.dart';
import 'package:pomodoist/ui/core/themes/app_theme.dart';
import 'package:pomodoist/ui/tasks/view_models/kanban_board_controller.dart';
import 'package:pomodoist/ui/tasks/view_models/task_scope_view_options.dart';
import 'package:pomodoist/ui/tasks/widgets/project_color_picker.dart';

String taskScopeLocalized(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class TaskScopeHeader extends ConsumerWidget {
  const TaskScopeHeader({
    required this.scopeKey,
    required this.title,
    required this.subtitle,
    this.project,
    this.onMenuPressed,
    this.trailing,
    super.key,
  });

  final String scopeKey;
  final String title;
  final String subtitle;
  final ProjectItem? project;
  final VoidCallback? onMenuPressed;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    final options = ref.watch(taskScopeViewOptionsProvider(scopeKey));
    final moreKey = scopeKey == 'today'
        ? const Key('today-options')
        : ValueKey('$scopeKey-options');
    return SafeArea(
      bottom: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                IconButton(
                  key: const Key('shell-menu-button'),
                  tooltip: context.l10n.menuTooltip,
                  onPressed: onMenuPressed,
                  icon: const Icon(LucideIcons.panelLeft),
                ),
                if (project != null) ...[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: projectColorValue(effectiveProjectColor(project!)),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          key: const Key('shell-page-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.navSearch,
                  onPressed: () => context.go('/search'),
                  icon: const Icon(LucideIcons.search),
                ),
                ?trailing,
                DecoratedBox(
                  decoration: options.viewMode == TaskScopeViewMode.kanban
                      ? BoxDecoration(
                          color: colors.accentTint,
                          borderRadius: BorderRadius.circular(8),
                        )
                      : const BoxDecoration(),
                  child: IconButton(
                    key: moreKey,
                    tooltip: context.l10n.taskMore,
                    onPressed: () => showTaskScopeOptionsSheet(
                      context,
                      scopeKey: scopeKey,
                      title: title,
                      projectId: project != null &&
                              project!.canEdit &&
                              !project!.isArchived &&
                              !project!.isDeleted
                          ? project!.id
                          : null,
                    ),
                    icon: const Icon(LucideIcons.ellipsis),
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showTaskScopeOptionsSheet(
  BuildContext context, {
  required String scopeKey,
  required String title,
  String? projectId,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(minWidth: double.infinity),
    showDragHandle: true,
    backgroundColor: context.appColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      side: BorderSide(color: context.appColors.border),
    ),
    sheetAnimationStyle: AnimationStyle(
      duration: AppMotion.duration(context, AppMotion.panel),
      reverseDuration: AppMotion.duration(context, AppMotion.panel),
    ),
    builder: (sheetContext) => _TaskScopeOptionsSheet(
      scopeKey: scopeKey,
      title: title,
      projectId: projectId,
    ),
  );
}

class _TaskScopeOptionsSheet extends ConsumerWidget {
  const _TaskScopeOptionsSheet({
    required this.scopeKey,
    required this.title,
    required this.projectId,
  });

  final String scopeKey;
  final String title;
  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(taskScopeViewOptionsProvider(scopeKey));
    final notifier = ref.read(taskScopeViewOptionsProvider(scopeKey).notifier);
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: textTheme.titleLarge)),
                IconButton(
                  tooltip: context.l10n.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _ViewModeCard(
                    key: const Key('scope-view-list'),
                    icon: LucideIcons.list,
                    label: context.l10n.projectViewList,
                    selected: options.viewMode == TaskScopeViewMode.list,
                    onTap: () => notifier.setViewMode(TaskScopeViewMode.list),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ViewModeCard(
                    key: const Key('scope-view-kanban'),
                    icon: LucideIcons.columns3,
                    label: context.l10n.kanbanTitle,
                    selected: options.viewMode == TaskScopeViewMode.kanban,
                    onTap: () => notifier.setViewMode(TaskScopeViewMode.kanban),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _OptionSwitch(
              key: const Key('scope-sort-priority'),
              title: taskScopeLocalized(context, '按优先级排序', 'Sort by priority'),
              value: options.sortByPriority,
              onChanged: notifier.setSortByPriority,
            ),
            _OptionSwitch(
              key: const Key('scope-show-details'),
              title: context.l10n.todayShowTaskDetails,
              value: options.showTaskDetails,
              onChanged: notifier.setShowTaskDetails,
            ),
            _OptionSwitch(
              key: const Key('scope-show-completed'),
              title: taskScopeLocalized(context, '显示已完成', 'Show completed'),
              value: options.showCompleted,
              onChanged: notifier.setShowCompleted,
            ),
            if (projectId != null) ...[
              const Divider(height: 24),
              ListTile(
                key: const Key('scope-add-group'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.plus),
                title: Text(taskScopeLocalized(context, '添加自定义分组', 'Add custom group')),
                onTap: () => addProjectGroup(context, ref, projectId!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> addProjectGroup(
  BuildContext context,
  WidgetRef ref,
  String projectId,
) async {
  final name = await askForGroupName(context);
  if (!context.mounted || name == null || name.isEmpty) return;
  try {
    await createKanbanStatus(ref, name, projectId: projectId);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.kanbanCouldNotLoad(error))),
    );
  }
}

Future<String?> askForGroupName(BuildContext context, {String? initialName}) {
  var name = initialName ?? '';
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        initialName == null
            ? taskScopeLocalized(dialogContext, '添加分组', 'Add group')
            : taskScopeLocalized(dialogContext, '重命名分组', 'Rename group'),
      ),
      content: TextFormField(
        initialValue: name,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (value) => name = value,
        onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(dialogContext.l10n.commonCancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(name.trim()),
          child: Text(dialogContext.l10n.commonSave),
        ),
      ],
    ),
  );
}

class _ViewModeCard extends StatelessWidget {
  const _ViewModeCard({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: AppMotion.duration(context, AppMotion.state),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: selected ? colors.accentTint : colors.surfaceTint,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? colors.accent : colors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? colors.accent : colors.primaryText),
              const SizedBox(height: 6),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionSwitch extends StatelessWidget {
  const _OptionSwitch({
    required this.title,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }
}
