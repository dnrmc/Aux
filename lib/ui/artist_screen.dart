import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../mixes.dart';
import 'cards.dart';
import 'library_tab.dart';
import 'mix_screen.dart';
import 'widgets.dart';

class ArtistScreen extends StatelessWidget {
  const ArtistScreen({super.key, required this.artistId});

  final String artistId;

  Future<List<Song>> _allSongs(BuildContext context, List<Album> albums) async {
    final client = AuxScope.read(context).client;
    final songs = <Song>[];
    for (final album in albums) {
      songs.addAll((await client.album(album.id)).$2);
    }
    return songs;
  }

  Future<void> _play(BuildContext context, Future<List<Song>> Function() load, {bool shuffle = false}) async {
    final player = AuxScope.read(context).player;
    try {
      final songs = await load();
      if (songs.isEmpty) {
        if (context.mounted) showMessage(context, 'Nothing to play yet');
        return;
      }
      await player.playSongs(songs, shuffle: shuffle);
    } catch (error) {
      if (context.mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return LoadView<(Artist, List<Album>)>(
      load: () => state.client.artist(artistId),
      builder: (context, data, reload) {
        final (artist, albums) = data;
        return AuxPage(
          title: artist.name,
          body: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _play(context, () => _allSongs(context, albums)),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Play'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _play(context, () => _allSongs(context, albums), shuffle: true),
                        icon: const Icon(Icons.shuffle),
                        label: const Text('Shuffle'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => openMix(
                          context,
                          title: '${artist.name} radio',
                          load: () => artistRadio(state.client, artistId, albums),
                        ),
                        icon: const Icon(Icons.sensors),
                        label: const Text('Radio'),
                      ),
                    ),
                  ],
                ),
              ),
              const SectionHeading('Albums'),
              for (final album in albums) AlbumTile(album: album),
              _SimilarArtists(artistId: artistId, albums: albums),
            ],
          ),
        );
      },
    );
  }
}

class _SimilarArtists extends StatefulWidget {
  const _SimilarArtists({required this.artistId, required this.albums});

  final String artistId;
  final List<Album> albums;

  @override
  State<_SimilarArtists> createState() => _SimilarArtistsState();
}

class _SimilarArtistsState extends State<_SimilarArtists> {
  late final Future<List<Artist>> _future = similarArtists(
    AuxScope.read(context).client,
    widget.artistId,
    widget.albums,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Artist>>(
      future: _future,
      builder: (context, snapshot) {
        final artists = snapshot.data ?? const <Artist>[];
        if (artists.isEmpty) return const SizedBox(height: 24);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeading('Similar artists'),
            Shelf(
              itemCount: artists.length,
              itemBuilder: (context, index) => ArtistCard(artist: artists[index]),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}
