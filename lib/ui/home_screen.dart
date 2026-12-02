import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../settings.dart';
import '../version.dart';
import 'customize_screen.dart';
import 'desktop_shell.dart';
import 'pages.dart';
import 'settings_screen.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static final _offlineTabs = [TabSpec.page(PageKind.downloads)];

  String? _selectedKey;

  Future<void> _playStation(TabSpec tab) async {
    final state = AuxScope.read(context);
    try {
      final stations = await state.client.radioStations();
      final station = stations.where((candidate) => candidate.id == tab.id).firstOrNull;
      if (station == null) {
        if (mounted) showMessage(context, '${tab.label} is no longer on the server');
        return;
      }
      await state.player.playSongs([Song.fromRadio(station)]);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _openPage(PageKind page) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AuxPage(title: pages[page]!.label, body: pages[page]!.build()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth >= desktopBreakpoint ? const DesktopShell() : _mobile(context),
    );
  }

  Widget _mobile(BuildContext context) {
    final state = AuxScope.of(context);
    final tabs = state.online ? state.settings.tabs : _offlineTabs;
    final pageTabs = tabs.where((tab) => tab.type != TabType.station).toList();
    final selectedIndex = pageTabs.indexWhere((tab) => tab.key == _selectedKey);
    final selected = selectedIndex < 0 ? 0 : selectedIndex;
    final current = pageTabs.isEmpty ? null : pageTabs[selected];
    final onBar = tabs.map((tab) => tab.key).toSet();
    final otherPages = [
      for (final page in PageKind.values)
        if (!onBar.contains(TabSpec.page(page).key) && (state.online || !pages[page]!.needsServer)) page,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(current == null ? 'Aux' : tabLabel(current)),
        actions: [
          PopupMenuButton<Object>(
            onSelected: (value) {
              if (value is PageKind) {
                _openPage(value);
              } else if (value == 'settings') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
              } else if (value == 'customize') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CustomizeScreen()));
              } else if (value == 'signOut') {
                state.signOut();
              }
            },
            itemBuilder: (context) => [
              for (final page in otherPages)
                PopupMenuItem(
                  value: page,
                  child: ListTile(
                    leading: Icon(pages[page]!.icon),
                    title: Text(pages[page]!.label),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (otherPages.isNotEmpty) const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'settings',
                child: ListTile(
                  leading: Icon(Icons.settings_outlined),
                  title: Text('Settings'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (state.online)
                const PopupMenuItem(
                  value: 'customize',
                  child: ListTile(leading: Icon(Icons.tune), title: Text('Customize'), contentPadding: EdgeInsets.zero),
                ),
              const PopupMenuItem(
                value: 'signOut',
                child: ListTile(leading: Icon(Icons.logout), title: Text('Sign out'), contentPadding: EdgeInsets.zero),
              ),
              const PopupMenuItem(enabled: false, child: Text('Aux $appVersion')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (!state.online) _OfflineBanner(message: state.lastError),
          Expanded(
            child: pageTabs.isEmpty
                ? const Center(child: Text('Add a page to the bottom bar in Customize'))
                : IndexedStack(
                    index: selected,
                    children: [for (final tab in pageTabs) KeyedSubtree(key: ValueKey(tab.key), child: buildTab(tab))],
                  ),
          ),
          const MiniPlayer(),
        ],
      ),
      bottomNavigationBar: tabs.length < AuxSettings.minTabs
          ? null
          : NavigationBar(
              selectedIndex: tabs.indexWhere((tab) => tab.key == current?.key).clamp(0, tabs.length - 1),
              onDestinationSelected: (index) {
                final tab = tabs[index];
                if (tab.type == TabType.station) {
                  _playStation(tab);
                } else {
                  setState(() => _selectedKey = tab.key);
                }
              },
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                for (final tab in tabs)
                  NavigationDestination(
                    icon: Icon(tabIcon(tab)),
                    selectedIcon: Icon(tabIcon(tab, selected: true)),
                    label: tabLabel(tab),
                  ),
              ],
            ),
    );
  }
}

class _OfflineBanner extends StatefulWidget {
  const _OfflineBanner({this.message});

  final String? message;

  @override
  State<_OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<_OfflineBanner> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await AuxScope.read(context).retry();
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.cloud_off, size: 18, color: theme.colorScheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Offline. Playing downloads only.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
            TextButton(onPressed: _retrying ? null : _retry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
