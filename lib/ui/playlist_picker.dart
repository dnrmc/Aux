import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'playlists_tab.dart';
import 'widgets.dart';

/// Null when all songs are in the library already.
String? savedFirstNote(List<Song> songs) {
  final missing = songs.where((song) => song.isYoutube).length;
  if (missing == 0) return null;
  return missing == songs.length && missing == 1
      ? 'This song is saved to your library first.'
      : '${count(missing, 'song')} from YouTube will be saved to your library first.';
}

Future<void> addSongsToPlaylist(BuildContext context, List<Song> songs) async {
  final state = AuxScope.read(context);
  final playlists = (await state.client.playlists())
      .where((playlist) => playlist.tracksEditable && playlist.owner == state.client.credentials.username)
      .toList();
  if (!context.mounted) return;
  final note = savedFirstNote(songs);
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
            if (note != null) ListTile(leading: const Icon(Icons.info_outline), title: Text(note)),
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
  if (identical(chosen, newPlaylist)) {
    final name = await askForText(context, title: 'New playlist', label: 'Name');
    if (name == null || name.isEmpty) return;
    await state.createPlaylist(name, songs);
  } else {
    await state.addToPlaylist(chosen.id, chosen.name, songs);
  }
}
