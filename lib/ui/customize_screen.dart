import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../settings.dart';
import 'desktop_shell.dart';
import 'library_tab.dart';
import 'pages.dart';
import 'playlists_tab.dart';
import '../widget_bridge.dart';
import 'widgets.dart';

enum CustomizeFocus { all, home }

class CustomizeScreen extends StatelessWidget {
  const CustomizeScreen({super.key, this.focus = CustomizeFocus.all});

  final CustomizeFocus focus;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final settings = state.settings;
    final desktop = isDesktopLayout(context);
    final pins = settings.tabs.where((tab) => tab.type != TabType.page).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(focus == CustomizeFocus.home ? 'Edit Home' : 'Customize'),
        actions: [
          if (focus == CustomizeFocus.all)
            TextButton(
              onPressed: () async {
                if (await confirm(
                  context,
                  title: 'Reset layout?',
                  message: 'Bottom bar, Home, sorting and theme go back to the defaults.',
                  action: 'Reset',
                )) {
                  settings.reset();
                }
              },
              child: const Text('Reset'),
            ),
        ],
      ),
      body: CustomizeLayout(
        groups: [
          if (focus == CustomizeFocus.all && !desktop)
            [
              SectionHeading(
                'Bottom bar',
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                  onPressed: settings.tabs.length >= AuxSettings.maxTabs ? null : () => _addTab(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '${AuxSettings.minTabs} to ${AuxSettings.maxTabs} buttons. Drag to reorder.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              _ReorderableSection<TabSpec>(
                items: settings.tabs,
                keyOf: (tab) => tab.key,
                iconOf: (tab) => tabIcon(tab),
                labelOf: tabLabel,
                subtitleOf: (tab) => switch (tab.type) {
                  TabType.page => null,
                  TabType.playlist => 'Pinned playlist',
                  TabType.station => 'Pinned station, plays on tap',
                },
                canRemove: settings.tabs.length > AuxSettings.minTabs,
                onChanged: settings.setTabs,
              ),
            ],
          if (focus == CustomizeFocus.all && desktop)
            [
              SectionHeading(
                'Pinned in the sidebar',
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Pin'),
                  onPressed: settings.tabs.length >= AuxSettings.maxTabs || !state.online
                      ? null
                      : () => _addTab(context, pinsOnly: true),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Playlists and stations shown above Your playlists. Drag to reorder.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              _ReorderableSection<TabSpec>(
                items: pins,
                keyOf: (tab) => tab.key,
                iconOf: (tab) => tabIcon(tab),
                labelOf: tabLabel,
                subtitleOf: (tab) => tab.type == TabType.station ? 'Station, plays on click' : 'Playlist',
                canRemove: true,
                onChanged: (next) => settings.setTabs([
                  for (final tab in settings.tabs)
                    if (tab.type == TabType.page) tab,
                  ...next,
                ]),
              ),
            ],
          [
            SectionHeading(
              'Home sections',
              trailing: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add'),
                onPressed: settings.homeSections.length == HomeSectionType.values.length
                    ? null
                    : () => _addSection(context),
              ),
            ),
            _ReorderableSection<HomeSectionType>(
              items: settings.homeSections,
              keyOf: (section) => section.name,
              iconOf: (_) => Icons.view_agenda_outlined,
              labelOf: (section) => homeSectionLabels[section]!,
              subtitleOf: (_) => null,
              canRemove: true,
              onChanged: settings.setHomeSections,
            ),
          ],
          if (focus == CustomizeFocus.all && WidgetBridge.supported)
            [
              SectionHeading(
                'Widget shortcuts',
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                  onPressed: settings.widgetShortcuts.length >= AuxSettings.maxWidgetShortcuts || !state.online
                      ? null
                      : () => _addShortcut(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Up to ${AuxSettings.maxWidgetShortcuts} playlists or stations for the Aux shortcuts home screen widget.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              _ReorderableSection<TabSpec>(
                items: settings.widgetShortcuts,
                keyOf: (tab) => tab.key,
                iconOf: (tab) => tabIcon(tab),
                labelOf: tabLabel,
                subtitleOf: (tab) => tab.type == TabType.station ? 'Station' : 'Playlist, plays shuffled',
                canRemove: true,
                onChanged: settings.setWidgetShortcuts,
              ),
            ],
          if (focus == CustomizeFocus.all)
            [
              const SectionHeading('Theme'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {settings.themeMode},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) => settings.setThemeMode(selection.single),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final value in AuxSettings.accentChoices)
                      _Swatch(
                        color: Color(value),
                        selected: settings.accent.toARGB32() == value,
                        onTap: () => settings.setAccent(Color(value)),
                      ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Future<void> _addTab(BuildContext context, {bool pinsOnly = false}) async {
    final state = AuxScope.read(context);
    final settings = state.settings;
    final used = settings.tabs.map((tab) => tab.key).toSet();
    final freePages = [
      for (final page in PageKind.values)
        if (!used.contains(TabSpec.page(page).key)) page,
    ];
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              if (!pinsOnly)
                for (final page in freePages)
                  ListTile(
                    leading: Icon(pages[page]!.icon),
                    title: Text(pages[page]!.label),
                    onTap: () => Navigator.pop(context, page),
                  ),
              if (state.online) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.playlist_play),
                  title: const Text('A playlist'),
                  onTap: () => Navigator.pop(context, TabType.playlist),
                ),
                ListTile(
                  leading: const Icon(Icons.sensors),
                  title: const Text('A radio station'),
                  onTap: () => Navigator.pop(context, TabType.station),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    TabSpec? tab;
    try {
      if (choice is PageKind) {
        tab = TabSpec.page(choice);
      } else if (choice == TabType.playlist) {
        final playlists = await state.client.playlists();
        if (!context.mounted) return;
        final picked = await _pick<Playlist>(context, 'Pin a playlist', playlists, (playlist) => playlist.name);
        if (picked != null) tab = TabSpec(TabType.playlist, picked.id, picked.name);
      } else if (choice == TabType.station) {
        final stations = await state.client.radioStations();
        if (!context.mounted) return;
        final picked = await _pick<RadioStation>(context, 'Pin a station', stations, (station) => station.name);
        if (picked != null) tab = TabSpec(TabType.station, picked.id, picked.name);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
    if (tab == null) return;
    if (used.contains(tab.key)) {
      if (context.mounted) showMessage(context, '${tabLabel(tab)} is already on the bar');
      return;
    }
    settings.setTabs([...settings.tabs, tab]);
  }

  Future<T?> _pick<T>(BuildContext context, String title, List<T> items, String Function(T) label) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              for (final item in items)
                ListTile(
                  title: Text(label(item), maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, item),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addShortcut(BuildContext context) async {
    final state = AuxScope.read(context);
    final settings = state.settings;
    final kind = await _pick<TabType>(context, 'Add a shortcut', [
      TabType.playlist,
      TabType.station,
    ], (type) => type == TabType.playlist ? 'A playlist' : 'A radio station');
    if (kind == null || !context.mounted) return;
    TabSpec? spec;
    try {
      if (kind == TabType.playlist) {
        final playlists = await state.client.playlists();
        if (!context.mounted) return;
        final picked = await _pick<Playlist>(context, 'Pick a playlist', playlists, (playlist) => playlist.name);
        if (picked != null) spec = TabSpec(TabType.playlist, picked.id, picked.name);
      } else {
        final stations = await state.client.radioStations();
        if (!context.mounted) return;
        final picked = await _pick<RadioStation>(context, 'Pick a station', stations, (station) => station.name);
        if (picked != null) spec = TabSpec(TabType.station, picked.id, picked.name);
      }
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
    if (spec == null || settings.widgetShortcuts.any((existing) => existing.key == spec!.key)) return;
    settings.setWidgetShortcuts([...settings.widgetShortcuts, spec]);
  }

  Future<void> _addSection(BuildContext context) async {
    final settings = AuxScope.read(context).settings;
    final free = HomeSectionType.values.where((section) => !settings.homeSections.contains(section)).toList();
    final picked = await _pick<HomeSectionType>(
      context,
      'Add a section',
      free,
      (section) => homeSectionLabels[section]!,
    );
    if (picked != null) settings.setHomeSections([...settings.homeSections, picked]);
  }
}

class _ReorderableSection<T> extends StatelessWidget {
  const _ReorderableSection({
    required this.items,
    required this.keyOf,
    required this.iconOf,
    required this.labelOf,
    required this.subtitleOf,
    required this.canRemove,
    required this.onChanged,
  });

  final List<T> items;
  final String Function(T) keyOf;
  final IconData Function(T) iconOf;
  final String Function(T) labelOf;
  final String? Function(T) subtitleOf;
  final bool canRemove;
  final void Function(List<T>) onChanged;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16), child: Text('Nothing here yet'));
    }
    return ReorderableListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderItem: (from, to) {
        final next = List.of(items);
        next.insert(to, next.removeAt(from));
        onChanged(next);
      },
      children: [
        for (var index = 0; index < items.length; index++)
          ListTile(
            key: ValueKey(keyOf(items[index])),
            leading: ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle)),
            title: Row(
              children: [
                Icon(iconOf(items[index]), size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(labelOf(items[index]), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ),
            subtitle: subtitleOf(items[index]) == null ? null : Text(subtitleOf(items[index])!),
            trailing: IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: 'Remove',
              onPressed: canRemove ? () => onChanged(List.of(items)..removeAt(index)) : null,
            ),
          ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected, required this.onTap});

  static const _size = 40.0;

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: _size,
        height: _size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: selected ? Border.all(color: Theme.of(context).colorScheme.onSurface, width: 3) : null,
        ),
        child: selected ? const Icon(Icons.check, color: Colors.white) : null,
      ),
    );
  }
}

class CustomizeLayout extends StatelessWidget {
  const CustomizeLayout({super.key, required this.groups});

  static const _wideWidth = 900.0;
  static const _maxContentWidth = 1100.0;
  static const _gap = 20.0;

  final List<List<Widget>> groups;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _wideWidth) {
          return ListView(padding: const EdgeInsets.only(bottom: 32), children: [for (final group in groups) ...group]);
        }
        Widget card(List<Widget> group) => Card(
          margin: const EdgeInsets.only(bottom: _gap),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: group),
          ),
        );
        final left = [for (var index = 0; index < groups.length; index += 2) card(groups[index])];
        final right = [for (var index = 1; index < groups.length; index += 2) card(groups[index])];
        return SingleChildScrollView(
          padding: const EdgeInsets.all(_gap),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: left)),
                  const SizedBox(width: _gap),
                  Expanded(child: Column(children: right)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
