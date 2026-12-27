import 'desktop_shell.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'widgets.dart';

const _openDuration = Duration(milliseconds: 280);
const _dismissVelocity = 600.0;

Route<void> nowPlayingRoute() => PageRouteBuilder<void>(
  transitionDuration: _openDuration,
  reverseTransitionDuration: _openDuration,
  pageBuilder: (context, animation, secondary) => const NowPlayingScreen(),
  transitionsBuilder: (context, animation, secondary, child) => SlideTransition(
    position: Tween(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
    child: child,
  ),
);

class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({super.key});

  static const _maxCoverSize = 420.0;
  static const _coverPixels = 800;
  static const _sidePadding = 24.0;
  static const _wideLayoutWidth = 900.0;
  static const _maxWideCoverSize = 560.0;
  static const _maxWideControlsWidth = 520.0;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final player = state.player;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.expand_more),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.queue_music),
            tooltip: 'Queue',
            onPressed: () => pushPage(context, const QueueScreen()),
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > _dismissVelocity) Navigator.pop(context);
        },
        child: SafeArea(
          child: ValueListenableBuilder<Song?>(
            valueListenable: player.current,
            builder: (context, song, _) {
              if (song == null) return const Center(child: Text('Nothing playing'));
              return LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= _wideLayoutWidth;
                  final coverSize = wide
                      ? (constraints.maxHeight - _sidePadding * 2).clamp(0.0, _maxWideCoverSize)
                      : (constraints.maxWidth - _sidePadding * 2).clamp(0.0, _maxCoverSize);
                  final parts = <Widget>[
                    if (song.isRadio)
                      Container(
                        width: coverSize,
                        height: coverSize,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(Icons.radio, size: coverSize / 3, color: theme.colorScheme.primary),
                      )
                    else
                      CoverArt(song.coverArt, size: coverSize, pixels: _coverPixels, radius: 16),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.title,
                                style: theme.textTheme.titleLarge,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (song.isRadio)
                                ValueListenableBuilder<String?>(
                                  valueListenable: player.onAir,
                                  builder: (context, onAir, _) => Text(
                                    onAir ?? 'Live radio',
                                    style: theme.textTheme.bodyLarge,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )
                              else ...[
                                Text(
                                  song.artist,
                                  style: theme.textTheme.bodyLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  song.album,
                                  style: theme.textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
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
                            tooltip: song.starred ? 'Unfavorite' : 'Favorite',
                            color: song.starred ? theme.colorScheme.primary : null,
                            onPressed: () async {
                              try {
                                await state.toggleStar(song);
                              } catch (error) {
                                if (context.mounted) showError(context, error);
                              }
                            },
                          ),
                        if (!song.isRadio)
                          IconButton(
                            icon: const Icon(Icons.more_vert),
                            tooltip: 'More',
                            onPressed: () => showSongActions(context, song),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (song.isRadio)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Chip(avatar: const Icon(Icons.sensors, size: 18), label: const Text('LIVE')),
                      )
                    else
                      _SeekBar(songDuration: song.duration),
                    const _Controls(),
                  ];
                  if (wide) {
                    return Padding(
                      padding: const EdgeInsets.all(_sidePadding),
                      child: Row(
                        children: [
                          Expanded(child: Center(child: parts.first)),
                          const SizedBox(width: _sidePadding * 2),
                          Expanded(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: _maxWideControlsWidth),
                                child: SingleChildScrollView(
                                  child: Column(mainAxisSize: MainAxisSize.min, children: parts.skip(1).toList()),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: _sidePadding),
                    child: Column(children: [const SizedBox(height: 8), ...parts]),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.songDuration});

  final int songDuration;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    return StreamBuilder<Duration?>(
      stream: player.durationStream,
      builder: (context, durationSnapshot) {
        final total = durationSnapshot.data?.inMilliseconds ?? widget.songDuration * 1000;
        return StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, positionSnapshot) {
            final position = (positionSnapshot.data?.inMilliseconds ?? 0).toDouble();
            final max = total > 0 ? total.toDouble() : 1.0;
            final value = (_dragging ?? position).clamp(0.0, max);
            return Column(
              children: [
                Slider(
                  value: value,
                  max: max,
                  onChanged: (next) => setState(() => _dragging = next),
                  onChangeEnd: (next) {
                    player.seek(Duration(milliseconds: next.round()));
                    setState(() => _dragging = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [Text(formatDuration(value ~/ 1000)), Text(formatDuration(total ~/ 1000))],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  static const _playButtonSize = 72.0;

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    final theme = Theme.of(context);
    return StreamBuilder<PlaybackState>(
      stream: player.playbackState,
      builder: (context, snapshot) {
        final playing = snapshot.data?.playing ?? false;
        final shuffle = snapshot.data?.shuffleMode == AudioServiceShuffleMode.all;
        final repeat = snapshot.data?.repeatMode ?? AudioServiceRepeatMode.none;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              icon: const Icon(Icons.shuffle),
              tooltip: 'Shuffle',
              color: shuffle ? theme.colorScheme.primary : null,
              onPressed: player.toggleShuffle,
            ),
            IconButton(
              icon: const Icon(Icons.skip_previous),
              iconSize: 36,
              tooltip: 'Previous',
              onPressed: player.skipToPrevious,
            ),
            SizedBox.square(
              dimension: _playButtonSize,
              child: FilledButton(
                style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
                onPressed: playing ? player.pause : player.play,
                child: PlayPauseIcon(playing: playing, size: 40),
              ),
            ),
            IconButton(icon: const Icon(Icons.skip_next), iconSize: 36, tooltip: 'Next', onPressed: player.skipToNext),
            IconButton(
              icon: Icon(repeat == AudioServiceRepeatMode.one ? Icons.repeat_one : Icons.repeat),
              tooltip: 'Repeat',
              color: repeat == AudioServiceRepeatMode.none ? null : theme.colorScheme.primary,
              onPressed: player.cycleRepeat,
            ),
          ],
        );
      },
    );
  }
}

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  static const _rowHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    return Scaffold(
      appBar: AppBar(title: const Text('Queue')),
      body: ValueListenableBuilder<List<Song>>(
        valueListenable: player.upNext,
        builder: (context, songs, _) => ValueListenableBuilder<int>(
          valueListenable: player.currentIndex,
          builder: (context, current, _) => ListView.builder(
            controller: ScrollController(initialScrollOffset: current > 0 ? (current - 1) * _rowHeight : 0),
            itemExtent: _rowHeight,
            itemCount: songs.length,
            itemBuilder: (context, index) => SongTile(
              key: ValueKey('$index-${songs[index].id}'),
              song: songs[index],
              leadingNumber: index + 1,
              onTap: () => player.skipToQueueItem(index),
              extraActions: [
                if (index != current)
                  SongAction(
                    Icons.remove_circle_outline,
                    'Remove from queue',
                    () async => player.removeFromQueue(index),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
