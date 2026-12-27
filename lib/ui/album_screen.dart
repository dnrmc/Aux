import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'playlist_picker.dart';
import 'song_selection.dart';
import 'widgets.dart';

class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.albumId});

  final String albumId;

  static const _coverSize = 200.0;
  static const _coverPixels = 600;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return LoadView<(Album, List<Song>)>(
      reloadKey: state.libraryVersion,
      load: () => state.client.album(albumId),
      builder: (context, data, reload) {
        final (album, songs) = data;
        final theme = Theme.of(context);
        return AuxPage(
          title: album.name,
          actions: [
            PopupMenuButton<String>(
              onSelected: (value) async {
                try {
                  switch (value) {
                    case 'queue':
                      await state.player.addToQueue(songs);
                    case 'playlist':
                      await addSongsToPlaylist(context, songs);
                    case 'download':
                      state.downloads.enqueue(songs);
                    case 'save':
                      await state.saveToLibrary(songs);
                    case 'favorite':
                      await state.client.setStarred(albumId: album.id, starred: !album.starred);
                      state.libraryChanged();
                  }
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'queue', child: Text('Add to queue')),
                if (state.downloads.supported) const PopupMenuItem(value: 'download', child: Text('Download')),
                const PopupMenuItem(value: 'playlist', child: Text('Add to playlist')),
                if (album.isYoutube)
                  const PopupMenuItem(value: 'save', child: Text('Save to library'))
                else
                  PopupMenuItem(value: 'favorite', child: Text(album.starred ? 'Unfavorite' : 'Favorite')),
              ],
            ),
          ],
          body: SelectableSongs(
            songCount: songs.length,
            actions: (positions) => commonSelectionActions(context, songs, positions),
            child: ListView.builder(
              itemCount: songs.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    children: [
                      const SizedBox(height: 16),
                      CoverArt(album.coverArt, size: _coverSize, pixels: _coverPixels, radius: 12),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          album.name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        [album.artist, if (album.year != null) '${album.year}'].join(' · '),
                        style: theme.textTheme.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      PlayShuffleRow(songs: songs),
                    ],
                  );
                }
                final song = songs[index - 1];
                return SongTile(
                  song: song,
                  position: index - 1,
                  songCount: songs.length,
                  leadingNumber: song.track ?? index,
                  onTap: () => state.player.playSongs(songs, start: index - 1),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
