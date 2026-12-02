import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'playlists_tab.dart';
import 'widgets.dart';

Future<void> addSongsToPlaylist(BuildContext context, List<Song> songs) async {
  final state = AuxScope.read(context);
  final playlists = (await state.client.playlists())
      .where((playlist) => playlist.tracksEditable && playlist.owner == state.client.credentials.username)
      .toList();
  if (!context.mounted) return;
  const newPlaylist = Playlist(id: '', name: '');
  final chosen = await showModalBottomSheet<Playlist>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('New playlist'),
              onTap: () => Navigator.pop(context, newPlaylist),
            ),
            for (final playlist in playlists)
              ListTile(
                leading: CoverArt(playlist.coverArt),
                title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(count(playlist.songCount, 'song')),
                onTap: () => Navigator.pop(context, playlist),
              ),
          ],
        ),
      ),
    ),
  );
  if (chosen == null || !context.mounted) return;
  final ids = songs.map((song) => song.id).toList();
  if (identical(chosen, newPlaylist)) {
    final name = await askForText(context, title: 'New playlist', label: 'Name');
    if (name == null || name.isEmpty) return;
    await state.client.createPlaylist(name, songIds: ids);
    if (context.mounted) showMessage(context, 'Created $name');
  } else {
    await state.client.addToPlaylist(chosen.id, ids);
    if (context.mounted) showMessage(context, 'Added to ${chosen.name}');
  }
  state.libraryChanged();
}
