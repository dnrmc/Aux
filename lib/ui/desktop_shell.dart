import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../settings.dart';
import 'brand.dart';
import 'customize_screen.dart';
import 'item_menus.dart';
import 'now_playing_screen.dart';
import 'pages.dart';
import 'playlist_screen.dart';
import 'playlists_tab.dart';
import 'search_tab.dart';
import 'settings_screen.dart';
import 'widgets.dart';

const desktopBreakpoint = 900.0;
const _sidebarWidth = 252.0;
const _playerBarHeight = 92.0;
const _searchFieldWidth = 300.0;
const _volumeSliderWidth = 120.0;
const _volumeWheelStep = 0.05;
const _barCoverSize = 60.0;
const _playButtonSize = 40.0;

class DesktopScope extends InheritedWidget {
  const DesktopScope({super.key, required this.shell, required super.child});

  final DesktopShellState shell;

  static DesktopShellState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DesktopScope>()?.shell;

  @override
  bool updateShouldNotify(DesktopScope oldWidget) => false;
}

bool isDesktopLayout(BuildContext context) => DesktopScope.maybeOf(context) != null;

bool get keyboardIsTyping {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  return focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null;
}

final rootNavigatorKey = GlobalKey<NavigatorState>();

void goBack() {
  final root = rootNavigatorKey.currentState;
  if (root != null && root.canPop()) {
    root.maybePop();
    return;
  }
  final shell = DesktopShellState.active;
  if (shell != null && shell.mounted) shell.popContent();
}

class MouseBackListener extends StatelessWidget {
  const MouseBackListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      if (event.kind == PointerDeviceKind.mouse && event.buttons & kBackMouseButton != 0) goBack();
    },
    child: child,
  );
}

Future<void> pushPage(BuildContext context, Widget page) async {
  final scoped = DesktopScope.maybeOf(context);
  if (scoped != null) {
    scoped.push(page);
    return;
  }
  final active = DesktopShellState.active;
  if (active != null && active.mounted) {
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    active.push(page);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

const _primaryPages = [
  PageKind.home,
  PageKind.search,
  PageKind.playlists,
  PageKind.artists,
  PageKind.albums,
  PageKind.favorites,
  PageKind.radio,
  PageKind.downloads,
];

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => DesktopShellState();
}

class DesktopShellState extends State<DesktopShell> {
  static DesktopShellState? active;

  final _navigatorKey = GlobalKey<NavigatorState>();
  String _selected = TabSpec.page(PageKind.home).key;

  @override
  void initState() {
    super.initState();
    active = this;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (active == this) active = null;
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || keyboardIsTyping) return false;
    final player = AuxScope.read(context).player;
    final control = HardwareKeyboard.instance.isControlPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space && !control) {
      player.isPlaying ? player.pause() : player.play();
      return true;
    }
    if (control && key == LogicalKeyboardKey.arrowRight) {
      player.skipToNext();
      return true;
    }
    if (control && key == LogicalKeyboardKey.arrowLeft) {
      player.skipToPrevious();
      return true;
    }
    if (control && key == LogicalKeyboardKey.keyF) {
      openSearch('');
      return true;
    }
    return false;
  }

  Route<void> _rootRoute(String title, Widget body) => PageRouteBuilder<void>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, animation, secondary) => DesktopPage(title: title, child: body),
  );

  void openRoot(String key, String title, Widget body) {
    _navigatorKey.currentState?.pushAndRemoveUntil(_rootRoute(title, body), (_) => false);
    setState(() => _selected = key);
  }

  void openPage(PageKind page) => openRoot(TabSpec.page(page).key, pages[page]!.label, pages[page]!.build());

  void openPlaylist(Playlist playlist) => openRoot(
    TabSpec(TabType.playlist, playlist.id, playlist.name).key,
    playlist.name,
    PlaylistScreen(key: ValueKey(playlist.id), playlistId: playlist.id, title: playlist.name, embedded: true),
  );

  void openSearch(String query) => openRoot(
    TabSpec.page(PageKind.search).key,
    pages[PageKind.search]!.label,
    SearchTab(key: ValueKey('search-$query'), initialQuery: query),
  );

  void push(Widget page) => _navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => page));

  bool popContent() {
    final navigator = _navigatorKey.currentState;
    if (navigator == null || !navigator.canPop()) return false;
    navigator.maybePop();
    return true;
  }

  Future<void> _playStation(TabSpec tab) async {
    final state = AuxScope.read(context);
    final station = (await state.client.radioStations()).where((candidate) => candidate.id == tab.id).firstOrNull;
    if (station != null) await state.player.playSongs([Song.fromRadio(station)]);
  }

  void _openTab(TabSpec tab) {
    switch (tab.type) {
      case TabType.page:
        openPage(tab.page!);
      case TabType.playlist:
        openRoot(
          tab.key,
          tab.label,
          PlaylistScreen(key: ValueKey(tab.id), playlistId: tab.id, title: tab.label, embedded: true),
        );
      case TabType.station:
        _playStation(tab);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return DesktopScope(
      shell: this,
      child: Scaffold(
        body: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: _sidebarWidth,
                    child: _Sidebar(selected: _selected, onOpen: _openTab),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Navigator(
                      key: _navigatorKey,
                      onGenerateInitialRoutes: (navigator, initialRoute) => [
                        _rootRoute(
                          pages[state.online ? PageKind.home : PageKind.downloads]!.label,
                          pages[state.online ? PageKind.home : PageKind.downloads]!.build(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            const DesktopPlayerBar(),
          ],
        ),
      ),
    );
  }
}

class DesktopPage extends StatelessWidget {
  const DesktopPage({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesktopHeader(title: title),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class DesktopHeader extends StatelessWidget {
  const DesktopHeader({super.key, required this.title, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = DesktopScope.maybeOf(context);
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 20, 8),
      child: Row(
        children: [
          IconButton.filledTonal(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Back',
            onPressed: canPop ? () => Navigator.of(context).maybePop() : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (shell != null && AuxScope.of(context).online)
            SizedBox(
              width: _searchFieldWidth,
              child: TextField(
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Songs, albums, artists',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
                onSubmitted: (query) => shell.openSearch(query.trim()),
              ),
            ),
          ...actions,
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.selected, required this.onOpen});

  final String selected;
  final void Function(TabSpec tab) onOpen;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final theme = Theme.of(context);
    final shell = DesktopScope.maybeOf(context)!;
    final online = state.online;
    final primary = [
      for (final page in _primaryPages)
        if ((online || !pages[page]!.needsServer) && (page != PageKind.downloads || state.downloads.supported))
          TabSpec.page(page),
    ];
    final pinned = state.settings.tabs.where((tab) => tab.type != TabType.page).toList();
    Widget heading(String text, {Widget? trailing}) => Padding(
      padding: EdgeInsets.fromLTRB(20, trailing == null ? 18 : 8, trailing == null ? 16 : 8, trailing == null ? 6 : 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 1.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                for (final tab in primary)
                  _NavItem(
                    icon: Icon(tabIcon(tab, selected: tab.key == selected)),
                    label: tabLabel(tab),
                    selected: tab.key == selected,
                    onTap: () => onOpen(tab),
                  ),
                if (online && pinned.isNotEmpty) ...[
                  heading('Pinned'),
                  for (final tab in pinned)
                    _NavItem(
                      icon: Icon(tabIcon(tab, selected: tab.key == selected)),
                      label: tabLabel(tab),
                      selected: tab.key == selected,
                      onTap: () => onOpen(tab),
                    ),
                ],
                if (online) ...[
                  heading(
                    'Your playlists',
                    trailing: IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      tooltip: 'New playlist',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => createPlaylistFlow(context),
                    ),
                  ),
                  _SidebarPlaylists(
                    key: ValueKey(state.libraryVersion),
                    selected: selected,
                    onOpen: shell.openPlaylist,
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                if (online)
                  _NavItem(
                    icon: const Icon(Icons.tune),
                    label: 'Customize',
                    selected: false,
                    onTap: () => shell.push(const CustomizeScreen()),
                  ),
                _NavItem(
                  icon: const Icon(Icons.settings_outlined),
                  label: 'Settings',
                  selected: false,
                  onTap: () => shell.push(const SettingsScreen()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarPlaylists extends StatefulWidget {
  const _SidebarPlaylists({super.key, required this.selected, required this.onOpen});

  final String selected;
  final void Function(Playlist playlist) onOpen;

  @override
  State<_SidebarPlaylists> createState() => _SidebarPlaylistsState();
}

class _SidebarPlaylistsState extends State<_SidebarPlaylists> {
  late final Future<List<Playlist>> _future = AuxScope.read(context).client.playlists();

  bool _accepts(Playlist playlist) {
    final state = AuxScope.read(context);
    return state.online && playlist.tracksEditable && playlist.owner == state.client.credentials.username;
  }

  Future<void> _drop(Playlist playlist, Song song) async {
    final state = AuxScope.read(context);
    try {
      await state.addToPlaylist(playlist.id, playlist.name, [song]);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Playlist>>(
      future: _future,
      builder: (context, snapshot) {
        final playlists = snapshot.data ?? const <Playlist>[];
        return Column(
          children: [
            for (final playlist in playlists)
              DragTarget<Song>(
                onWillAcceptWithDetails: (_) => _accepts(playlist),
                onAcceptWithDetails: (details) => _drop(playlist, details.data),
                builder: (context, candidates, _) => MenuTarget(
                  onMenu: (position) => showPlaylistMenu(context, playlist, position),
                  child: _NavItem(
                    icon: CoverArt(playlist.coverArt, size: 28, radius: 4),
                    label: playlist.name,
                    trailing: playlist.isSmart ? const Icon(Icons.auto_awesome, size: 14) : null,
                    selected:
                        candidates.isNotEmpty ||
                        TabSpec(TabType.playlist, playlist.id, playlist.name).key == widget.selected,
                    onTap: () => widget.onOpen(playlist),
                    onDoubleTap: () => playPlaylist(context, playlist),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
    this.onDoubleTap,
  });

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Material(
        color: selected ? colors.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onDoubleTap: onDoubleTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                IconTheme.merge(
                  data: IconThemeData(
                    color: selected ? colors.onSecondaryContainer : colors.onSurfaceVariant,
                    size: 22,
                  ),
                  child: icon,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? colors.onSecondaryContainer : colors.onSurface,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final player = state.player;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SizedBox(
        height: _playerBarHeight,
        child: ValueListenableBuilder<Song?>(
          valueListenable: player.current,
          builder: (context, song, _) {
            if (song == null) {
              return Row(
                children: [
                  const SizedBox(width: 20),
                  const AuxLogo(size: 40),
                  const SizedBox(width: 16),
                  Text('Pick a song, playlist, mix or station to start', style: theme.textTheme.bodyMedium),
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 3, child: _NowPlayingInfo(song: song)),
                const Expanded(flex: 4, child: _TransportControls()),
                const Expanded(flex: 3, child: _BarExtras()),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NowPlayingInfo extends StatelessWidget {
  const _NowPlayingInfo({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => Navigator.of(context).push(nowPlayingRoute()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            song.isRadio
                ? Container(
                    width: _barCoverSize,
                    height: _barCoverSize,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.radio, color: theme.colorScheme.onSecondaryContainer),
                  )
                : CoverArt(song.coverArt, size: _barCoverSize, pixels: 200, radius: 8),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  ValueListenableBuilder<String?>(
                    valueListenable: state.player.onAir,
                    builder: (context, onAir, _) => Text(
                      song.isRadio ? (onAir ?? 'Live radio') : song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
            if (state.online && song.isYoutube)
              IconButton(
                icon: const Icon(Icons.library_add),
                tooltip: 'Save to library',
                onPressed: () async {
                  try {
                    await state.saveToLibrary([song]);
                  } catch (error) {
                    if (context.mounted) showError(context, error);
                  }
                },
              ),
            if (state.online && song.inLibrary)
              IconButton(
                icon: Icon(song.starred ? Icons.favorite : Icons.favorite_border),
                color: song.starred ? theme.colorScheme.primary : null,
                tooltip: song.starred ? 'Unfavorite' : 'Favorite',
                onPressed: () => state.toggleStar(song),
              ),
          ],
        ),
      ),
    );
  }
}

class _TransportControls extends StatelessWidget {
  const _TransportControls();

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    final theme = Theme.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        StreamBuilder<PlaybackState>(
          stream: player.playbackState,
          builder: (context, snapshot) {
            final playing = snapshot.data?.playing ?? false;
            final shuffle = snapshot.data?.shuffleMode == AudioServiceShuffleMode.all;
            final repeat = snapshot.data?.repeatMode ?? AudioServiceRepeatMode.none;
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.shuffle, size: 20),
                  tooltip: 'Shuffle',
                  color: shuffle ? theme.colorScheme.primary : null,
                  onPressed: player.toggleShuffle,
                ),
                IconButton(
                  icon: const Icon(Icons.skip_previous),
                  tooltip: 'Previous (Ctrl+Left)',
                  onPressed: player.skipToPrevious,
                ),
                SizedBox.square(
                  dimension: _playButtonSize,
                  child: IconButton.filled(
                    padding: EdgeInsets.zero,
                    icon: PlayPauseIcon(playing: playing),
                    tooltip: playing ? 'Pause (Space)' : 'Play (Space)',
                    onPressed: playing ? player.pause : player.play,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next),
                  tooltip: 'Next (Ctrl+Right)',
                  onPressed: player.skipToNext,
                ),
                IconButton(
                  icon: Icon(repeat == AudioServiceRepeatMode.one ? Icons.repeat_one : Icons.repeat, size: 20),
                  tooltip: 'Repeat',
                  color: repeat == AudioServiceRepeatMode.none ? null : theme.colorScheme.primary,
                  onPressed: player.cycleRepeat,
                ),
              ],
            );
          },
        ),
        const _BarSeek(),
      ],
    );
  }
}

class _BarSeek extends StatefulWidget {
  const _BarSeek();

  @override
  State<_BarSeek> createState() => _BarSeekState();
}

class _BarSeekState extends State<_BarSeek> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    final song = player.current.value;
    final small = Theme.of(context).textTheme.labelSmall;
    if (song == null || song.isRadio) return const SizedBox(height: 20);
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      builder: (context, durationSnapshot) {
        final total = (durationSnapshot.data?.inMilliseconds ?? song.duration * 1000).toDouble();
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, positionSnapshot) {
            final max = total > 0 ? total : 1.0;
            final value = (_dragging ?? (positionSnapshot.data?.inMilliseconds ?? 0).toDouble()).clamp(0.0, max);
            return SizedBox(
              height: 20,
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(formatDuration(value ~/ 1000), textAlign: TextAlign.right, style: small),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(
                        value: value,
                        max: max,
                        onChanged: (next) => setState(() => _dragging = next),
                        onChangeEnd: (next) {
                          player.seek(Duration(milliseconds: next.round()));
                          setState(() => _dragging = null);
                        },
                      ),
                    ),
                  ),
                  SizedBox(width: 44, child: Text(formatDuration(total ~/ 1000), style: small)),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _BarExtras extends StatelessWidget {
  const _BarExtras();

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.queue_music),
            tooltip: 'Queue',
            onPressed: () => pushPage(context, const QueueScreen()),
          ),
          ValueListenableBuilder<double>(
            valueListenable: player.volume,
            builder: (context, volume, _) => Listener(
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
                  final scroll = resolved as PointerScrollEvent;
                  final step = scroll.scrollDelta.dy < 0 ? _volumeWheelStep : -_volumeWheelStep;
                  player.setVolume((player.volume.value + step).clamp(0.0, 1.0));
                });
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(volume == 0 ? Icons.volume_off : (volume < 0.5 ? Icons.volume_down : Icons.volume_up)),
                    tooltip: volume == 0 ? 'Unmute' : 'Mute',
                    onPressed: player.toggleMute,
                  ),
                  SizedBox(
                    width: _volumeSliderWidth,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(value: volume, onChanged: player.setVolume),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
