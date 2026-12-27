import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../mixes.dart';
import 'desktop_shell.dart';
import 'item_menus.dart';
import 'mix_screen.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'now_playing_screen.dart';
import 'playlist_picker.dart';
import 'song_selection.dart';

const tileCoverSize = 48.0;
const _thumbnailPixels = 150;

String formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:${minutes.toString().padLeft(2, '0')}:$rest' : '$minutes:$rest';
}

String count(int value, String noun) => '$value ${value == 1 ? noun : '${noun}s'}';

String formatTotal(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  return hours > 0 ? '$hours h $minutes min' : '$minutes min';
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class CoverArt extends StatelessWidget {
  const CoverArt(
    this.coverArtId, {
    super.key,
    this.size = tileCoverSize,
    this.pixels = _thumbnailPixels,
    this.radius = 6,
  });

  final String? coverArtId;
  final double size;
  final int pixels;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      color: colors.secondaryContainer,
      child: Icon(Icons.music_note, size: size / 2, color: colors.onSecondaryContainer),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: coverArtId == null || !state.online
          ? placeholder
          : Image.network(
              state.client.coverUri(coverArtId, size: pixels).toString(),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: pixels,
              gaplessPlayback: true,
              webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
              errorBuilder: (context, error, stack) => placeholder,
            ),
    );
  }
}

final ValueNotifier<String?> selectedSongId = ValueNotifier(null);

class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.leadingNumber,
    this.extraActions = const [],
    this.position,
    this.songCount = 0,
  });

  static const _wideRowWidth = 720.0;
  static const _durationWidth = 56.0;
  static const _mousePlatforms = {TargetPlatform.windows, TargetPlatform.linux, TargetPlatform.macOS};

  static bool get _mouseDriven => _mousePlatforms.contains(defaultTargetPlatform);

  final Song song;
  final VoidCallback onTap;
  final int? leadingNumber;
  final List<SongAction> extraActions;
  final int? position;
  final int songCount;

  void _desktopPress(PointerDownEvent event, SongSelection selection, int position) {
    if (event.buttons != kPrimaryMouseButton) return;
    final keyboard = HardwareKeyboard.instance;
    final modified = keyboard.isShiftPressed || keyboard.isControlPressed || keyboard.isMetaPressed;
    selection.lastPressModified = modified;
    if (keyboard.isShiftPressed) {
      selection.extendTo(position);
    } else if (modified) {
      selection.toggle(position);
    } else if (!selection.contains(position)) {
      selection.selectOnly(position);
    }
  }

  void _selectionTap(SongSelection selection, int position, bool desktop) {
    if (desktop) {
      if (!selection.lastPressModified) selection.selectOnly(position);
    } else if (selection.selecting) {
      selection.toggle(position);
    } else {
      onTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final theme = Theme.of(context);
    final position = this.position;
    final scope = position == null ? null : SongSelectionScope.maybeOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.player.current, state.downloads, selectedSongId]),
      builder: (context, _) {
        final desktop = isDesktopLayout(context);
        final selection = scope?.selection;
        final selected = selection != null ? selection.contains(position!) : desktop && selectedSongId.value == song.id;
        final VoidCallback tap = selection != null
            ? () => _selectionTap(selection, position!, desktop)
            : desktop
            ? () => selectedSongId.value = song.id
            : onTap;
        final VoidCallback? doubleTap = desktop ? onTap : null;
        final highlight = selected ? theme.colorScheme.secondaryContainer : Colors.transparent;
        final isCurrent = state.player.current.value?.id == song.id;
        final titleStyle = isCurrent ? TextStyle(color: theme.colorScheme.primary) : null;
        final leading = leadingNumber != null
            ? SizedBox(
                width: tileCoverSize,
                child: Center(child: Text('$leadingNumber', style: theme.textTheme.bodySmall)),
              )
            : CoverArt(song.coverArt);
        final badges = [
          if (song.isYoutube) Icon(Icons.smart_display_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
          if (state.downloads.isDownloaded(song.id))
            Icon(Icons.download_done, size: 16, color: theme.colorScheme.primary),
          if (song.starred) Icon(Icons.favorite, size: 16, color: theme.colorScheme.primary),
        ];
        final actions = [
          ...extraActions,
          if (selection != null && !desktop && !selection.selecting)
            SongAction(Icons.check_box_outlined, 'Select', () async => selection.startSelecting(position!)),
        ];
        void menu(Offset? at) {
          if (scope != null && selection != null && position != null) {
            if (selection.isMultiple && selection.contains(position)) {
              showSelectionMenu(context, scope, songCount, at);
              return;
            }
            if (desktop) selection.selectOnly(position);
          }
          showSongActions(context, song, extraActions: actions, position: at);
        }

        Widget pressable(Widget child) => selection != null && desktop
            ? Listener(onPointerDown: (event) => _desktopPress(event, selection, position!), child: child)
            : child;

        final more = IconButton(icon: const Icon(Icons.more_vert), tooltip: 'More', onPressed: () => menu(null));
        final row = LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < _wideRowWidth) {
              return MenuTarget(
                onMenu: menu,
                child: pressable(
                  Material(
                    color: highlight,
                    child: InkWell(
                      onTap: tap,
                      onDoubleTap: doubleTap,
                      child: ListTile(
                        leading: leading,
                        title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                        subtitle: Text(
                          [song.artist, if (song.album.isNotEmpty) song.album].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [...badges, more]),
                      ),
                    ),
                  ),
                ),
              );
            }
            final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
            return MenuTarget(
              onMenu: menu,
              child: pressable(
                Material(
                  color: highlight,
                  child: InkWell(
                    onTap: tap,
                    onDoubleTap: doubleTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: Row(
                        children: [
                          leading,
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                                Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 4,
                            child: Text(song.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                          ),
                          ...badges,
                          SizedBox(
                            width: _durationWidth,
                            child: Text(
                              song.duration > 0 ? formatDuration(song.duration) : '',
                              textAlign: TextAlign.right,
                              style: muted,
                            ),
                          ),
                          more,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
        if (!desktop || !_mouseDriven || song.isRadio) return row;
        return Draggable<Song>(
          data: song,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: _DragChip(song: song),
          child: row,
        );
      },
    );
  }
}

class _DragChip extends StatelessWidget {
  const _DragChip({required this.song});

  static const _width = 260.0;

  final Song song;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(10),
      color: theme.colorScheme.secondaryContainer,
      child: SizedBox(
        width: _width,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.music_note, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ),
    );
  }
}

class SongAction {
  const SongAction(this.icon, this.label, this.run);

  final IconData icon;
  final String label;
  final Future<void> Function() run;
}

Future<void> showSongActions(
  BuildContext context,
  Song song, {
  List<SongAction> extraActions = const [],
  Offset? position,
}) async {
  if (song.isRadio) return;
  final state = AuxScope.read(context);
  final actions = <SongAction>[
    SongAction(Icons.playlist_play, 'Play next', () => state.player.playNext([song])),
    SongAction(Icons.queue_music, 'Add to queue', () => state.player.addToQueue([song])),
    if (state.online) ...[
      SongAction(
        Icons.sensors,
        'Start radio',
        () => openMix(context, title: '${song.title} radio', load: () => songRadio(state.client, song)),
      ),
      if (song.isYoutube) SongAction(Icons.library_add, 'Save to library', () => state.saveToLibrary([song])),
      SongAction(Icons.playlist_add, 'Add to playlist', () => addSongsToPlaylist(context, [song])),
      if (song.inLibrary)
        SongAction(
          song.starred ? Icons.favorite : Icons.favorite_border,
          song.starred ? 'Unfavorite' : 'Favorite',
          () async => state.toggleStar(song),
        ),
      if (state.downloads.supported && !state.downloads.isDownloaded(song.id))
        SongAction(Icons.download, 'Download', () async => state.downloads.enqueue([song])),
      if (song.albumId != null)
        SongAction(Icons.album, 'Go to album', () async {
          if (context.mounted) await pushPage(context, AlbumScreen(albumId: song.albumId!));
        }),
      if (song.artistId != null)
        SongAction(Icons.person, 'Go to artist', () async {
          if (context.mounted) await pushPage(context, ArtistScreen(artistId: song.artistId!));
        }),
    ],
    if (state.downloads.isDownloaded(song.id))
      SongAction(Icons.delete_outline, 'Remove download', () => state.downloads.removeSong(song.id)),
    ...extraActions,
  ];
  if (position != null) {
    await showItemMenu(context, title: song.title, subtitle: song.artist, actions: actions, position: position);
    return;
  }
  final chosen = await showModalBottomSheet<SongAction>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: CoverArt(song.coverArt),
              title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            for (final action in actions)
              ListTile(
                leading: Icon(action.icon),
                title: Text(action.label),
                onTap: () => Navigator.pop(context, action),
              ),
          ],
        ),
      ),
    ),
  );
  if (chosen == null) return;
  try {
    await chosen.run();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

/// The play or pause icon, with a ring around it while a song from YouTube is being fetched.
class PlayPauseIcon extends StatelessWidget {
  const PlayPauseIcon({super.key, required this.playing, this.size = 24});

  static const _ringRoom = 12.0;

  final bool playing;
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AuxScope.of(context).player.preparing,
    builder: (context, preparing, _) => Stack(
      alignment: Alignment.center,
      children: [
        Icon(playing ? Icons.pause : Icons.play_arrow, size: size),
        if (preparing)
          SizedBox.square(
            dimension: size + _ringRoom,
            child: CircularProgressIndicator(strokeWidth: 2, color: IconTheme.of(context).color),
          ),
      ],
    ),
  );
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    final theme = Theme.of(context);
    if (isDesktopLayout(context)) return const SizedBox.shrink();
    return ValueListenableBuilder<Song?>(
      valueListenable: player.current,
      builder: (context, song, _) {
        if (song == null) return const SizedBox.shrink();
        return Material(
          color: theme.colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => Navigator.of(context).push(nowPlayingRoute()),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StreamBuilder<Duration>(
                  stream: player.positionStream,
                  builder: (context, snapshot) {
                    final position = snapshot.data?.inMilliseconds ?? 0;
                    final total = song.duration * 1000;
                    return ValueListenableBuilder<bool>(
                      valueListenable: player.preparing,
                      builder: (context, preparing, _) => LinearProgressIndicator(
                        value: preparing
                            ? null
                            : song.isRadio
                            ? 1
                            : (total > 0 ? (position / total).clamp(0, 1) : 0),
                        minHeight: 2,
                      ),
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      song.isRadio
                          ? const SizedBox.square(dimension: 40, child: Icon(Icons.radio))
                          : CoverArt(song.coverArt, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ValueListenableBuilder<String?>(
                              valueListenable: player.onAir,
                              builder: (context, onAir, _) => Text(
                                song.isRadio ? (onAir ?? 'Live radio') : song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                      StreamBuilder<bool>(
                        stream: player.playingStream,
                        builder: (context, snapshot) {
                          final playing = snapshot.data ?? false;
                          return IconButton(
                            icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                            tooltip: playing ? 'Pause' : 'Play',
                            onPressed: playing ? player.pause : player.play,
                          );
                        },
                      ),
                      IconButton(icon: const Icon(Icons.skip_next), tooltip: 'Next', onPressed: player.skipToNext),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class AuxPage extends StatelessWidget {
  const AuxPage({super.key, required this.title, required this.body, this.actions = const []});

  final String title;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (isDesktopLayout(context)) {
      return Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopHeader(title: title, actions: actions),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
      body: body,
      bottomNavigationBar: const SafeArea(child: MiniPlayer()),
    );
  }
}

class LoadView<T> extends StatefulWidget {
  const LoadView({super.key, required this.load, required this.builder, this.reloadKey});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Object? reloadKey;

  @override
  State<LoadView<T>> createState() => _LoadViewState<T>();
}

class _LoadViewState<T> extends State<LoadView<T>> {
  late Future<T> _future = widget.load();

  @override
  void didUpdateWidget(LoadView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadKey != widget.reloadKey) _future = widget.load();
  }

  Future<void> _reload() async {
    final next = widget.load();
    setState(() => _future = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${snapshot.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _reload, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        return widget.builder(context, snapshot.data as T, _reload);
      },
    );
  }
}

class PlayShuffleRow extends StatelessWidget {
  const PlayShuffleRow({super.key, required this.songs, this.trailing = const []});

  static const _playButtonSize = 52.0;

  final List<Song> songs;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
      child: Row(
        children: [
          ...trailing,
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.shuffle),
            iconSize: 28,
            tooltip: 'Shuffle',
            onPressed: songs.isEmpty ? null : () => player.playSongs(songs, shuffle: true),
          ),
          const SizedBox(width: 8),
          SizedBox.square(
            dimension: _playButtonSize,
            child: IconButton.filled(
              padding: EdgeInsets.zero,
              iconSize: 32,
              icon: const Icon(Icons.play_arrow),
              tooltip: 'Play',
              onPressed: songs.isEmpty ? null : () => player.playSongs(songs),
            ),
          ),
        ],
      ),
    );
  }
}
