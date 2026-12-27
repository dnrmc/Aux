import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../settings.dart';
import 'cards.dart';
import 'desktop_shell.dart';
import 'item_menus.dart';
import 'playlist_screen.dart';
import 'smart_playlist_editor.dart';
import 'widgets.dart';

class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  static const _page = 'playlists';
  static const _sorts = {'name': 'Name', 'songs': 'Most songs', 'duration': 'Longest', 'smart': 'Smart first'};

  List<Playlist> _sorted(List<Playlist> playlists, String sort) {
    final sorted = List.of(playlists);
    switch (sort) {
      case 'songs':
        sorted.sort((a, b) => b.songCount.compareTo(a.songCount));
      case 'duration':
        sorted.sort((a, b) => b.duration.compareTo(a.duration));
      case 'smart':
        sorted.sort((a, b) => (b.isSmart ? 1 : 0).compareTo(a.isSmart ? 1 : 0));
    }
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final sort = state.settings.sortFor(_page, 'name');
    final grid = state.settings.viewFor(_page) == ViewMode.grid;
    return Scaffold(
      body: Column(
        children: [
          const ViewOptionsBar(page: _page, sorts: _sorts, defaultSort: 'name'),
          Expanded(
            child: LoadView<List<Playlist>>(
              reloadKey: state.libraryVersion,
              load: state.client.playlists,
              builder: (context, loaded, reload) {
                final playlists = _sorted(loaded, sort);
                return RefreshIndicator(
                  onRefresh: reload,
                  child: playlists.isEmpty
                      ? ListView(
                          children: const [
                            Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(child: Text('No playlists yet')),
                            ),
                          ],
                        )
                      : grid
                      ? GridView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          gridDelegate: mediaGridDelegate(),
                          itemCount: playlists.length,
                          itemBuilder: (context, index) => PlaylistCard(playlist: playlists[index]),
                        )
                      : ListView.builder(
                          itemCount: playlists.length,
                          itemBuilder: (context, index) => PlaylistTile(playlist: playlists[index]),
                        ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createPlaylistFlow(context),
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
    );
  }
}

Future<void> createPlaylistFlow(BuildContext context) async {
  final smartPlaylists = AuxScope.read(context).client.supportsNative;
  final kind = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Playlist'),
            subtitle: const Text('Add songs to it yourself'),
            onTap: () => Navigator.pop(context, 'normal'),
          ),
          if (smartPlaylists)
            ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('Smart playlist'),
              subtitle: const Text('Fills itself from rules, like genre or play count'),
              onTap: () => Navigator.pop(context, 'smart'),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted || kind == null) return;
  final state = AuxScope.read(context);
  if (kind == 'smart') {
    final shell = DesktopScope.maybeOf(context);
    if (shell != null) {
      shell.push(const SmartPlaylistEditor());
    } else {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SmartPlaylistEditor()));
    }
    return;
  }
  final name = await askForText(context, title: 'New playlist', label: 'Name');
  if (name == null || name.isEmpty) return;
  try {
    await state.client.createPlaylist(name);
    state.libraryChanged();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

class PlaylistTile extends StatelessWidget {
  const PlaylistTile({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    return MenuTarget(
      onMenu: (position) => showPlaylistMenu(context, playlist, position),
      child: InkWell(
        onTap: () => openPlaylist(context, playlist),
        onDoubleTap: isDesktopLayout(context) ? () => playPlaylist(context, playlist) : null,
        child: ListTile(
          leading: CoverArt(playlist.coverArt),
          title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            '${count(playlist.songCount, 'song')} · ${formatTotal(playlist.duration)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playlist.isSmart) const Icon(Icons.auto_awesome, size: 18),
              IconButton(
                icon: const Icon(Icons.more_vert),
                tooltip: 'More',
                onPressed: () => showPlaylistMenu(context, playlist, null),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void openPlaylist(BuildContext context, Playlist playlist) =>
    pushPage(context, PlaylistScreen(playlistId: playlist.id, title: playlist.name));

class PlaylistCard extends StatelessWidget {
  const PlaylistCard({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) => MenuTarget(
    onMenu: (position) => showPlaylistMenu(context, playlist, position),
    child: MediaCard(
      title: playlist.name,
      subtitle: '${count(playlist.songCount, 'song')}${playlist.isSmart ? ' · smart' : ''}',
      coverArt: playlist.coverArt,
      onTap: () => openPlaylist(context, playlist),
      onDoubleTap: isDesktopLayout(context) ? () => playPlaylist(context, playlist) : null,
    ),
  );
}

Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? note,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: label, helperText: note, helperMaxLines: 3),
        onSubmitted: (value) => Navigator.pop(context, value.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ),
  );
  return result ?? false;
}
