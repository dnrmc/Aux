import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../mixes.dart';
import '../settings.dart';
import 'cards.dart';
import 'customize_screen.dart';
import 'library_tab.dart';
import 'mix_screen.dart';
import 'pages.dart';
import 'playlists_tab.dart';
import 'widgets.dart';

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final sections = state.settings.homeSections;
    return RefreshIndicator(
      onRefresh: () async => state.libraryChanged(),
      child: ListView(
        children: [
          for (final section in sections)
            _HomeSection(key: ValueKey('${section.name}-${state.libraryVersion}'), type: section),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.edit),
                label: Text(sections.isEmpty ? 'Add sections to Home' : 'Edit Home'),
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const CustomizeScreen(focus: CustomizeFocus.home))),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({super.key, required this.type});

  static const _albumCount = 20;
  static const _favoritePreview = 5;
  static const _playlistShelfLimit = 10;

  final HomeSectionType type;

  static const _albumTypes = {
    HomeSectionType.recentlyAdded: 'newest',
    HomeSectionType.mostPlayed: 'frequent',
    HomeSectionType.recentlyPlayed: 'recent',
    HomeSectionType.randomAlbums: 'random',
  };

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final title = homeSectionLabels[type]!;
    final albumType = _albumTypes[type];
    Widget section<T>(Future<T> Function() load, Widget Function(BuildContext, T) builder, bool Function(T) empty) =>
        _SectionLoader<T>(title: title, load: load, builder: builder, empty: empty);
    if (albumType != null) {
      return section<List<Album>>(
        () => state.client.albums(type: albumType, size: _albumCount),
        (context, albums) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(title),
            Shelf(
              itemCount: albums.length,
              itemBuilder: (context, index) => AlbumCard(album: albums[index]),
            ),
          ],
        ),
        (albums) => albums.isEmpty,
      );
    }
    return switch (type) {
      HomeSectionType.mixes => section<List<Mix>>(
        () => buildMixes(state.client),
        (context, mixes) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(title),
            Shelf(
              itemCount: mixes.length,
              itemBuilder: (context, index) => MediaCard(
                title: mixes[index].title,
                subtitle: mixes[index].subtitle,
                icon: mixes[index].icon,
                covers: mixes[index].covers,
                onTap: () => playMix(context, mixes[index]),
              ),
            ),
          ],
        ),
        (mixes) => mixes.isEmpty,
      ),
      HomeSectionType.playlists => section<List<Playlist>>(
        state.client.playlists,
        (context, playlists) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(
              title,
              trailing: playlists.length > _playlistShelfLimit
                  ? TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const AuxPage(title: 'Playlists', body: PlaylistsTab()),
                        ),
                      ),
                      child: Text('See all ${playlists.length}'),
                    )
                  : null,
            ),
            Shelf(
              itemCount: playlists.length.clamp(0, _playlistShelfLimit),
              itemBuilder: (context, index) => PlaylistCard(playlist: playlists[index]),
            ),
          ],
        ),
        (playlists) => playlists.isEmpty,
      ),
      HomeSectionType.radio => section<List<RadioStation>>(
        state.client.radioStations,
        (context, stations) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(title),
            Shelf(
              itemCount: stations.length,
              itemBuilder: (context, index) => MediaCard(
                title: stations[index].name,
                subtitle: 'Radio',
                icon: Icons.radio,
                onTap: () => state.player.playSongs(stations.map(Song.fromRadio).toList(), start: index),
              ),
            ),
          ],
        ),
        (stations) => stations.isEmpty,
      ),
      HomeSectionType.favoriteSongs => section<SearchResults>(state.client.starred, (context, results) {
        final songs = results.songs;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(
              title,
              trailing: TextButton.icon(
                icon: const Icon(Icons.shuffle, size: 18),
                label: Text('Shuffle ${songs.length}'),
                onPressed: () => state.player.playSongs(songs, shuffle: true),
              ),
            ),
            for (var index = 0; index < songs.length && index < _favoritePreview; index++)
              SongTile(
                song: songs[index],
                onTap: () => state.player.playSongs(songs, start: index),
              ),
          ],
        );
      }, (results) => results.songs.isEmpty),
      _ => const SizedBox.shrink(),
    };
  }
}

class _SectionLoader<T> extends StatefulWidget {
  const _SectionLoader({required this.title, required this.load, required this.builder, required this.empty});

  final String title;
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  final bool Function(T) empty;

  @override
  State<_SectionLoader<T>> createState() => _SectionLoaderState<T>();
}

class _SectionLoaderState<T> extends State<_SectionLoader<T>> {
  late final Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const SizedBox.shrink();
        if (!snapshot.hasData) {
          return Column(
            children: [
              SectionHeading(widget.title),
              const SizedBox(height: shelfHeight),
            ],
          );
        }
        final data = snapshot.data as T;
        if (widget.empty(data)) return const SizedBox.shrink();
        return widget.builder(context, data);
      },
    );
  }
}

Future<void> playMix(BuildContext context, Mix mix) =>
    openMix(context, title: mix.title, load: mix.load, shuffle: mix.shuffle, mixId: mix.id, autoplay: false);
