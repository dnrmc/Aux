import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../mixes.dart';
import '../settings.dart';
import 'mix_screen.dart';
import 'playlist_picker.dart';
import 'playlists_tab.dart';
import 'widgets.dart';

typedef MenuOpener = void Function(Offset? position);

class MenuTarget extends StatelessWidget {
  const MenuTarget({super.key, required this.onMenu, required this.child});

  final MenuOpener onMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => onMenu(null),
      onSecondaryTapUp: (details) => onMenu(details.globalPosition),
      child: child,
    );
  }
}

Future<void> showItemMenu(
  BuildContext context, {
  required String title,
  String subtitle = '',
  Widget? leading,
  required List<SongAction> actions,
  Offset? position,
}) async {
  SongAction? chosen;
  if (position != null) {
    final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(position);
    chosen = await showMenu<SongAction>(
      context: context,
      position: RelativeRect.fromRect(local & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        for (final action in actions)
          PopupMenuItem(
            value: action,
            child: ListTile(
              leading: Icon(action.icon),
              title: Text(action.label),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
      ],
    );
  } else {
    chosen = await showModalBottomSheet<SongAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: leading,
                title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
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
  }
  if (chosen == null) return;
  try {
    await chosen.run();
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

Future<void> _play(BuildContext context, Future<List<Song>> Function() load, {bool shuffle = false}) async {
  final player = AuxScope.read(context).player;
  final songs = await load();
  if (songs.isEmpty) {
    if (context.mounted) showMessage(context, 'Nothing to play yet');
    return;
  }
  await player.playSongs(songs, shuffle: shuffle);
}

Future<void> playPlaylist(BuildContext context, Playlist playlist) =>
    _play(context, () async => (await AuxScope.read(context).client.playlist(playlist.id)).$2);

void showPlaylistMenu(BuildContext context, Playlist playlist, Offset? position) {
  final state = AuxScope.read(context);
  final client = state.client;
  Future<List<Song>> songs() async => (await client.playlist(playlist.id)).$2;
  final pinned = state.settings.tabs.any((tab) => tab.type == TabType.playlist && tab.id == playlist.id);
  final owned = playlist.owner == client.credentials.username;
  showItemMenu(
    context,
    title: playlist.name,
    subtitle: count(playlist.songCount, 'song'),
    leading: CoverArt(playlist.coverArt),
    position: position,
    actions: [
      SongAction(Icons.play_arrow, 'Play', () => _play(context, songs)),
      SongAction(Icons.shuffle, 'Shuffle', () => _play(context, songs, shuffle: true)),
      SongAction(
        Icons.sensors,
        'Playlist radio',
        () =>
            openMix(context, title: '${playlist.name} radio', load: () async => collectionRadio(client, await songs())),
      ),
      SongAction(Icons.queue_music, 'Add to queue', () async => state.player.addToQueue(await songs())),
      if (state.downloads.supported)
        SongAction(Icons.download, 'Download', () async {
          final list = await songs();
          await state.downloads.downloadPlaylist(playlist, list);
          if (context.mounted) showMessage(context, 'Downloading ${count(list.length, 'song')}');
        }),
      if (!pinned && state.settings.tabs.length < AuxSettings.maxTabs)
        SongAction(Icons.push_pin_outlined, 'Pin to navigation', () async {
          state.settings.setTabs([...state.settings.tabs, TabSpec(TabType.playlist, playlist.id, playlist.name)]);
        }),
      if (owned && !playlist.isSmart)
        SongAction(Icons.edit_outlined, 'Rename', () async {
          final name = await askForText(context, title: 'Rename playlist', label: 'Name', initial: playlist.name);
          if (name == null || name.isEmpty) return;
          await client.renamePlaylist(playlist.id, name);
          state.libraryChanged();
        }),
      if (owned)
        SongAction(Icons.delete_outline, 'Delete', () async {
          final sure = await confirm(
            context,
            title: 'Delete playlist?',
            message: '"${playlist.name}" will be deleted from the server.',
          );
          if (!sure) return;
          await client.deletePlaylist(playlist.id);
          await state.downloads.removePlaylist(playlist.id);
          state.settings.setTabs([
            for (final tab in state.settings.tabs)
              if (!(tab.type == TabType.playlist && tab.id == playlist.id)) tab,
          ]);
          state.libraryChanged();
          if (context.mounted) showMessage(context, 'Deleted ${playlist.name}');
        }),
    ],
  );
}

void showArtistMenu(BuildContext context, Artist artist, Offset? position) {
  final state = AuxScope.read(context);
  final client = state.client;
  Future<List<Album>> albums() async => (await client.artist(artist.id)).$2;
  Future<List<Song>> songs() async {
    final result = <Song>[];
    for (final album in await albums()) {
      result.addAll((await client.album(album.id)).$2);
    }
    return result;
  }

  showItemMenu(
    context,
    title: artist.name,
    subtitle: count(artist.albumCount, 'album'),
    leading: CoverArt(artist.coverArt ?? 'ar-${artist.id}', radius: tileCoverSize / 2),
    position: position,
    actions: [
      SongAction(Icons.play_arrow, 'Play', () => _play(context, songs)),
      SongAction(Icons.shuffle, 'Shuffle', () => _play(context, songs, shuffle: true)),
      SongAction(
        Icons.sensors,
        'Artist radio',
        () => openMix(
          context,
          title: '${artist.name} radio',
          load: () async => artistRadio(client, artist, await albums()),
        ),
      ),
      SongAction(Icons.queue_music, 'Add to queue', () async => state.player.addToQueue(await songs())),
      SongAction(
        artist.starred ? Icons.favorite : Icons.favorite_border,
        artist.starred ? 'Unfavorite' : 'Favorite',
        () async {
          await client.setStarred(artistId: artist.id, starred: !artist.starred);
          state.libraryChanged();
        },
      ),
    ],
  );
}

void showAlbumMenu(BuildContext context, Album album, Offset? position) {
  final state = AuxScope.read(context);
  final client = state.client;
  Future<List<Song>> songs() async => (await client.album(album.id)).$2;
  showItemMenu(
    context,
    title: album.name,
    subtitle: album.artist,
    leading: CoverArt(album.coverArt),
    position: position,
    actions: [
      SongAction(Icons.play_arrow, 'Play', () => _play(context, songs)),
      SongAction(Icons.shuffle, 'Shuffle', () => _play(context, songs, shuffle: true)),
      SongAction(
        Icons.sensors,
        'Album radio',
        () => openMix(context, title: '${album.name} radio', load: () async => collectionRadio(client, await songs())),
      ),
      SongAction(Icons.queue_music, 'Add to queue', () async => state.player.addToQueue(await songs())),
      if (album.isYoutube)
        SongAction(Icons.library_add, 'Save to library', () async => state.saveToLibrary(await songs())),
      SongAction(Icons.playlist_add, 'Add to playlist', () async {
        final list = await songs();
        if (context.mounted) await addSongsToPlaylist(context, list);
      }),
      if (state.downloads.supported)
        SongAction(Icons.download, 'Download', () async => state.downloads.enqueue(await songs())),
    ],
  );
}
