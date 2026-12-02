import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'playlists_tab.dart';
import 'smart_playlist_editor.dart';
import 'song_selection.dart';
import 'widgets.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.playlistId, required this.title, this.embedded = false});

  final String playlistId;
  final String title;
  final bool embedded;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  int _version = 0;
  final _selection = SongSelection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  void _changed() {
    _selection.clear();
    setState(() => _version++);
    AuxScope.read(context).libraryChanged();
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return LoadView<(Playlist, List<Song>)>(
      reloadKey: (_version, state.libraryVersion),
      load: () => state.client.playlist(widget.playlistId),
      builder: (context, data, reload) {
        final (playlist, songs) = data;
        final list = RefreshIndicator(
          onRefresh: () async {
            _selection.clear();
            await reload();
          },
          child: ListView.builder(
            itemCount: songs.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) return _header(context, playlist, songs, embedded: widget.embedded);
              final position = index - 1;
              final song = songs[position];
              return SongTile(
                key: ValueKey('$position-${song.id}'),
                song: song,
                position: position,
                songCount: songs.length,
                onTap: () => state.player.playSongs(songs, start: position),
                extraActions: [
                  if (playlist.tracksEditable)
                    SongAction(Icons.remove_circle_outline, 'Remove from playlist', () async {
                      await state.client.removeFromPlaylist(playlist.id, [position]);
                      _changed();
                    }),
                ],
              );
            },
          ),
        );
        final body = SelectableSongs(
          selection: _selection,
          songCount: songs.length,
          actions: (positions) => _selectionActions(context, playlist, songs, positions),
          child: list,
        );
        if (widget.embedded) return body;
        return AuxPage(title: playlist.name, actions: [_menu(context, playlist, songs)], body: body);
      },
    );
  }

  List<SelectionAction> _selectionActions(
    BuildContext context,
    Playlist playlist,
    List<Song> songs,
    List<int> positions,
  ) {
    final state = AuxScope.read(context);
    return [
      if (playlist.tracksEditable && state.online)
        SelectionAction(Icons.remove_circle_outline, 'Remove from playlist', () async {
          final removed = count(positions.length, 'song');
          if (positions.length > 1) {
            final sure = await confirm(
              context,
              title: 'Remove $removed?',
              message: '$removed will be removed from "${playlist.name}".',
            );
            if (!sure) return;
          }
          await state.client.removeFromPlaylist(playlist.id, positions);
          _changed();
          if (context.mounted) showMessage(context, 'Removed $removed');
        }, isRemoval: true),
      ...commonSelectionActions(context, songs, positions),
    ];
  }

  Widget _header(BuildContext context, Playlist playlist, List<Song> songs, {bool embedded = false}) {
    final state = AuxScope.of(context);
    final theme = Theme.of(context);
    final downloaded = state.downloads.isPlaylistDownloaded(playlist.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              if (playlist.isSmart) ...[
                Icon(Icons.auto_awesome, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  '${count(songs.length, 'song')} · ${formatTotal(playlist.duration)}'
                  '${playlist.isSmart ? ' · smart' : ''}',
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (embedded) _menu(context, playlist, songs),
            ],
          ),
        ),
        PlayShuffleRow(
          songs: songs,
          trailing: [
            if (state.downloads.supported)
              IconButton(
                tooltip: downloaded ? 'Update download' : 'Download',
                icon: Icon(downloaded ? Icons.download_done : Icons.download),
                onPressed: () async {
                  await state.downloads.downloadPlaylist(playlist, songs);
                  if (context.mounted) showMessage(context, 'Downloading ${count(songs.length, 'song')}');
                  setState(() {});
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _menu(BuildContext context, Playlist playlist, List<Song> songs) {
    final state = AuxScope.of(context);
    final owned = playlist.owner == state.client.credentials.username;
    return PopupMenuButton<String>(
      onSelected: (value) async {
        try {
          switch (value) {
            case 'rules':
              final saved = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => SmartPlaylistEditor(playlistId: playlist.id, initialName: playlist.name),
                ),
              );
              if (saved == true) _changed();
            case 'rename':
              final name = await askForText(context, title: 'Rename playlist', label: 'Name', initial: playlist.name);
              if (name == null || name.isEmpty) return;
              await state.client.renamePlaylist(playlist.id, name);
              _changed();
            case 'queue':
              await state.player.addToQueue(songs);
            case 'removeDownload':
              await state.downloads.removePlaylist(playlist.id);
              setState(() {});
            case 'delete':
              if (!context.mounted) return;
              final sure = await confirm(
                context,
                title: 'Delete playlist?',
                message: '"${playlist.name}" will be deleted from the server.',
              );
              if (!sure) return;
              await state.client.deletePlaylist(playlist.id);
              await state.downloads.removePlaylist(playlist.id);
              state.libraryChanged();
              if (context.mounted) Navigator.of(context).pop();
          }
        } catch (error) {
          if (context.mounted) showError(context, error);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(value: 'queue', child: Text('Add all to queue')),
        if (playlist.isSmart && owned) const PopupMenuItem(value: 'rules', child: Text('Edit rules')),
        if (owned && !playlist.isSmart) const PopupMenuItem(value: 'rename', child: Text('Rename')),
        if (state.downloads.isPlaylistDownloaded(playlist.id))
          const PopupMenuItem(value: 'removeDownload', child: Text('Remove download')),
        if (owned) const PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
  }
}
