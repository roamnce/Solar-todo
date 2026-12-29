import 'dart:convert';

const bottomNavigationPreferenceKey = 'navigation.bottom';
const bottomNavigationMaxDestinations = 7;

enum BottomNavigationStyle { soft, labels }

enum BottomNavigationDestination {
  tasks('/today'),
  today('/today'),
  upcoming('/upcoming'),
  focus('/focus'),
  inbox('/inbox'),
  projects('/projects'),
  browse('/browse'),
  search('/search'),
  calendar('/calendar'),
  timeline('/timeline'),
  kanban('/kanban'),
  priorityMatrix('/priority-matrix'),
  reports('/reports'),
  habits('/habits'),
  settings('/settings');

  const BottomNavigationDestination(this.path);
  final String path;

  bool matches(String location) {
    final current = Uri.tryParse(location)?.path;
    return current != null &&
        (current == path ||
            current.startsWith('$path/') ||
            (this == projects && current.startsWith('/project/')));
  }
}

class BottomNavigationPreferences {
  BottomNavigationPreferences({
    this.style = BottomNavigationStyle.soft,
    Iterable<BottomNavigationDestination> destinations = defaultDestinations,
  }) : destinations = List.unmodifiable(
         destinations.toSet().take(bottomNavigationMaxDestinations),
       );

  static const defaultDestinations = [
    BottomNavigationDestination.tasks,
    BottomNavigationDestination.projects,
    BottomNavigationDestination.calendar,
    BottomNavigationDestination.focus,
    BottomNavigationDestination.priorityMatrix,
    BottomNavigationDestination.habits,
    BottomNavigationDestination.settings,
  ];

  final BottomNavigationStyle style;
  final List<BottomNavigationDestination> destinations;

  BottomNavigationPreferences copyWith({
    BottomNavigationStyle? style,
    Iterable<BottomNavigationDestination>? destinations,
  }) => BottomNavigationPreferences(
    style: style ?? this.style,
    destinations: destinations ?? this.destinations,
  );

  BottomNavigationPreferences add(BottomNavigationDestination destination) =>
      copyWith(destinations: [...destinations, destination]);

  BottomNavigationPreferences remove(BottomNavigationDestination destination) =>
      copyWith(
        destinations: destinations.where((value) => value != destination),
      );

  BottomNavigationPreferences move(int from, int to) {
    if (from < 0 ||
        from >= destinations.length ||
        to < 0 ||
        to >= destinations.length) {
      return this;
    }
    final next = [...destinations];
    next.insert(to, next.removeAt(from));
    return copyWith(destinations: next);
  }

  BottomNavigationPreferences replace(
    BottomNavigationDestination current,
    BottomNavigationDestination replacement,
  ) {
    final index = destinations.indexOf(current);
    if (index < 0 || current == replacement) return this;
    final next = [...destinations];
    final existing = next.indexOf(replacement);
    next[index] = replacement;
    if (existing >= 0) next[existing] = current;
    return copyWith(destinations: next);
  }

  BottomNavigationDestination? selectedFor(String location) {
    final current = Uri.tryParse(location)?.path;
    if (current == null) return null;

    // Prefer the exact route when both the Tasks fallback and its dedicated
    // destination are pinned.
    final exact = destinations
        .where((value) => value != BottomNavigationDestination.tasks)
        .where((value) => value.path == current)
        .firstOrNull;
    if (exact != null) return exact;

    final direct = destinations
        .where((value) => value != BottomNavigationDestination.tasks)
        .where((value) => value.matches(current))
        .firstOrNull;
    if (direct != null) return direct;

    final tasks = destinations
        .where((value) => value == BottomNavigationDestination.tasks)
        .firstOrNull;
    if (tasks != null &&
        const ['/today', '/inbox', '/upcoming'].any(
          (path) => current == path || current.startsWith('$path/'),
        )) {
      return tasks;
    }
    return null;
  }

  String encode() => jsonEncode({
    'style': style.name,
    'destinations': destinations.map((value) => value.name).toList(),
  });

  static BottomNavigationPreferences decode(Object? value) {
    if (value is! String) return BottomNavigationPreferences();
    try {
      final json = jsonDecode(value);
      if (json is! Map<String, dynamic>) return BottomNavigationPreferences();
      final stored = json['destinations'];
      final legacyDefault = [
        'today',
        'upcoming',
        'focus',
        'inbox',
        'projects',
      ];
      if (stored is List &&
          stored.length == legacyDefault.length &&
          stored.asMap().entries.every(
            (entry) => entry.value == legacyDefault[entry.key],
          )) {
        return BottomNavigationPreferences(
          style:
              BottomNavigationStyle.values
                  .where((style) => style.name == json['style'])
                  .firstOrNull ??
              BottomNavigationStyle.soft,
        );
      }
      return BottomNavigationPreferences(
        style:
            BottomNavigationStyle.values
                .where((style) => style.name == json['style'])
                .firstOrNull ??
            BottomNavigationStyle.soft,
        destinations: stored is List
            ? stored.expand(
                (name) => BottomNavigationDestination.values.where(
                  (d) => d.name == name,
                ),
              )
            : defaultDestinations,
      );
    } on FormatException {
      return BottomNavigationPreferences();
    }
  }
}
