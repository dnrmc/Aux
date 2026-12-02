import 'desktop_shell.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../download_sync.dart';
import '../downloads.dart';
import '../mixes.dart';
import 'cards.dart';
import 'playlists_tab.dart';
import 'song_selection.dart';
import 'widgets.dart';

Future<void> openMix(
  BuildContext context, {
  required String title,
  required Future<List<Song>> Function() load,
  bool shuffle = false,
  String? mixId,
  bool autoplay = true,
}) => pushPage(
  context,
  MixScreen(title: title, load: load, shuffle: shuffle, mixId: mixId, autoplay: autoplay),
);

class MixScreen extends StatefulWidget {
  const MixScreen({
    super.key,
    required this.title,
    required this.load,
    this.shuffle = false,
    this.mixId,
    this.autoplay = true,
  });

  final String title;
  final Future<List<Song>> Function() load;
  final bool shuffle;
  final String? mixId;
  final bool autoplay;

  @override
  State<MixScreen> createState() => _MixScreenState();
}

class _MixScreenState extends State<MixScreen> {
  static const _headerCoverSize = 120.0;

  late Future<List<Song>> _future;

  @override
  void initState() {
    super.initState();
    _future = _build();
  }

  Future<List<Song>> _build() async {
    final loaded = await widget.load();
    final songs = widget.shuffle ? (List.of(loaded)..shuffle(Random())) : loaded;
    if (widget.autoplay && songs.isNotEmpty && mounted) await AuxScope.read(context).player.playSongs(songs);
    return songs;
  }

  void _regenerate() => setState(() => _future = _build());

  Future<void> _save(List<Song> songs) async {
    final state = AuxScope.read(context);
    final name = await askForText(context, title: 'Save as playlist', label: 'Name', initial: widget.title);
    if (name == null || name.isEmpty) return;
    try {
      await state.client.createPlaylist(name, songIds: songs.map((song) => song.id).toList());
      state.libraryChanged();
      if (mounted) showMessage(context, 'Saved $name');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    return FutureBuilder<List<Song>>(
      future: _future,
      builder: (context, snapshot) {
        final songs = snapshot.data;
        return AuxPage(
          title: widget.title,
          actions: [
            IconButton(icon: const Icon(Icons.refresh), tooltip: 'New mix', onPressed: _regenerate),
            if (songs != null && songs.isNotEmpty && widget.mixId != null && AuxScope.of(context).downloads.supported)
              _MixDownloadButton(mixId: widget.mixId!, title: widget.title, songs: songs),
            if (songs != null && songs.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.playlist_add),
                tooltip: 'Save as playlist',
                onPressed: () => _save(songs),
              ),
          ],
          body: snapshot.hasError
              ? Center(child: Text('${snapshot.error}'))
              : songs == null
              ? const Center(child: CircularProgressIndicator())
              : songs.isEmpty
              ? const Center(child: Text('Nothing to mix from yet'))
              : SelectableSongs(
                  songCount: songs.length,
                  actions: (positions) => commonSelectionActions(context, songs, positions),
                  child: ListView.builder(
                    itemCount: songs.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        final theme = Theme.of(context);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                              child: Row(
                                children: [
                                  CoverCollage(covers: coversOf(songs), size: _headerCoverSize, radius: 12),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${count(songs.length, 'song')} · ${formatTotal(songs.fold(0, (sum, song) => sum + song.duration))}',
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PlayShuffleRow(songs: songs),
                          ],
                        );
                      }
                      return SongTile(
                        song: songs[index - 1],
                        position: index - 1,
                        songCount: songs.length,
                        onTap: () => player.playSongs(songs, start: index - 1),
                      );
                    },
                  ),
                ),
        );
      },
    );
  }
}

class _MixDownloadButton extends StatelessWidget {
  const _MixDownloadButton({required this.mixId, required this.title, required this.songs});

  final String mixId;
  final String title;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    final downloads = AuxScope.of(context).downloads;
    final collectionId = mixCollectionId(mixId);
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final downloaded = downloads.isPlaylistDownloaded(collectionId);
        return IconButton(
          icon: Icon(downloaded ? Icons.download_done : Icons.download),
          tooltip: downloaded ? 'Downloaded, refreshed daily' : 'Download and refresh daily',
          onPressed: downloaded
              ? null
              : () async {
                  await downloads.downloadPlaylist(mixPlaylist(mixId, title, songs), songs, kind: DownloadKind.mix);
                  if (context.mounted) showMessage(context, 'Downloading $title. It refreshes once a day.');
                },
        );
      },
    );
  }
}
