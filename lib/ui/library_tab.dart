import 'desktop_shell.dart';
import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../settings.dart';
import 'album_screen.dart';
import 'artist_screen.dart';
import 'cards.dart';
import 'item_menus.dart';
import 'widgets.dart';

enum LibraryView { artists, albums, favorites }

class LibraryTab extends StatefulWidget {
  const LibraryTab({super.key});

  @override
  State<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends State<LibraryTab> {
  LibraryView _view = LibraryView.artists;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SegmentedButton<LibraryView>(
            segments: const [
              ButtonSegment(value: LibraryView.artists, label: Text('Artists')),
              ButtonSegment(value: LibraryView.albums, label: Text('Albums')),
              ButtonSegment(value: LibraryView.favorites, label: Text('Favorites')),
            ],
            selected: {_view},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => setState(() => _view = selection.single),
          ),
        ),
        Expanded(
          child: switch (_view) {
            LibraryView.artists => const ArtistsPage(),
            LibraryView.albums => const AlbumsPage(),
            LibraryView.favorites => const FavoritesPage(),
          },
        ),
      ],
    );
  }
}

class ArtistsPage extends StatelessWidget {
  const ArtistsPage({super.key});

  static const _page = 'artists';
  static const _sorts = {'name': 'Name', 'albums': 'Most albums'};

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final sort = state.settings.sortFor(_page, 'name');
    final grid = state.settings.viewFor(_page) == ViewMode.grid;
    return Column(
      children: [
        const ViewOptionsBar(page: _page, sorts: _sorts, defaultSort: 'name'),
        Expanded(
          child: LoadView<List<Artist>>(
            load: state.client.artists,
            builder: (context, loaded, reload) {
              final artists = List.of(loaded);
              if (sort == 'albums') artists.sort((a, b) => b.albumCount.compareTo(a.albumCount));
              return RefreshIndicator(
                onRefresh: reload,
                child: grid
                    ? GridView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        gridDelegate: mediaGridDelegate(),
                        itemCount: artists.length,
                        itemBuilder: (context, index) => ArtistCard(artist: artists[index]),
                      )
                    : ListView.builder(
                        itemCount: artists.length,
                        itemBuilder: (context, index) => ArtistTile(artist: artists[index]),
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

void openArtist(BuildContext context, String id) => pushPage(context, ArtistScreen(artistId: id));

void openAlbum(BuildContext context, String id) => pushPage(context, AlbumScreen(albumId: id));

class ArtistTile extends StatelessWidget {
  const ArtistTile({super.key, required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) {
    return MenuTarget(
      onMenu: (position) => showArtistMenu(context, artist, position),
      child: ListTile(
        leading: CoverArt(artist.coverArt ?? 'ar-${artist.id}', radius: tileCoverSize / 2),
        title: Text(artist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(count(artist.albumCount, 'album')),
        trailing: IconButton(
          icon: const Icon(Icons.more_vert),
          tooltip: 'More',
          onPressed: () => showArtistMenu(context, artist, null),
        ),
        onTap: () => openArtist(context, artist.id),
      ),
    );
  }
}

class ArtistCard extends StatelessWidget {
  const ArtistCard({super.key, required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) => MenuTarget(
    onMenu: (position) => showArtistMenu(context, artist, position),
    child: MediaCard(
      title: artist.name,
      subtitle: count(artist.albumCount, 'album'),
      coverArt: artist.coverArt ?? 'ar-${artist.id}',
      round: true,
      onTap: () => openArtist(context, artist.id),
    ),
  );
}

class AlbumTile extends StatelessWidget {
  const AlbumTile({super.key, required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) {
    return MenuTarget(
      onMenu: (position) => showAlbumMenu(context, album, position),
      child: ListTile(
        leading: CoverArt(album.coverArt),
        title: Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [album.artist, if (album.year != null) '${album.year}'].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (album.isYoutube)
              Icon(Icons.smart_display_outlined, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
            IconButton(
              icon: const Icon(Icons.more_vert),
              tooltip: 'More',
              onPressed: () => showAlbumMenu(context, album, null),
            ),
          ],
        ),
        onTap: () => openAlbum(context, album.id),
      ),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) => MenuTarget(
    onMenu: (position) => showAlbumMenu(context, album, position),
    child: MediaCard(
      title: album.name,
      subtitle: album.artist,
      coverArt: album.coverArt,
      onTap: () => openAlbum(context, album.id),
    ),
  );
}

class AlbumsPage extends StatefulWidget {
  const AlbumsPage({super.key});

  @override
  State<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends State<AlbumsPage> {
  static const _page = 'albums';
  static const _defaultSort = 'alphabeticalByName';
  static const _loadAheadPixels = 600.0;
  static const _sorts = {
    'alphabeticalByName': 'Name',
    'alphabeticalByArtist': 'Artist',
    'newest': 'Recently added',
    'byYear': 'Year',
    'frequent': 'Most played',
    'recent': 'Recently played',
    'random': 'Random',
  };

  final List<Album> _albums = [];
  String? _loadedSort;
  bool _loading = false;
  bool _done = false;
  Object? _error;

  String get _sort => AuxScope.read(context).settings.sortFor(_page, _defaultSort);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sort = AuxScope.of(context).settings.sortFor(_page, _defaultSort);
    if (sort != _loadedSort) {
      _loadedSort = sort;
      _albums.clear();
      _done = false;
      _error = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _done || !mounted) return;
    final sort = _sort;
    setState(() => _loading = true);
    try {
      final page = await AuxScope.read(context).client.albums(type: sort, offset: _albums.length);
      if (!mounted || sort != _loadedSort) return;
      setState(() {
        _albums.addAll(page);
        _done = page.isEmpty || sort == 'random';
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reset() async {
    setState(() {
      _albums.clear();
      _done = false;
    });
    await _loadMore();
  }

  Widget _footer() {
    if (_error != null) {
      return ListTile(
        title: Text('$_error'),
        trailing: TextButton(onPressed: _loadMore, child: const Text('Retry')),
      );
    }
    return _done
        ? const SizedBox(height: 24)
        : const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
  }

  @override
  Widget build(BuildContext context) {
    final grid = AuxScope.of(context).settings.viewFor(_page) == ViewMode.grid;
    return Column(
      children: [
        const ViewOptionsBar(page: _page, sorts: _sorts, defaultSort: _defaultSort),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _reset,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.extentAfter < _loadAheadPixels) _loadMore();
                return false;
              },
              child: grid
                  ? CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          sliver: SliverGrid.builder(
                            gridDelegate: mediaGridDelegate(),
                            itemCount: _albums.length,
                            itemBuilder: (context, index) => AlbumCard(album: _albums[index]),
                          ),
                        ),
                        SliverToBoxAdapter(child: _footer()),
                      ],
                    )
                  : ListView.builder(
                      itemCount: _albums.length + 1,
                      itemBuilder: (context, index) =>
                          index < _albums.length ? AlbumTile(album: _albums[index]) : _footer(),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    return LoadView<SearchResults>(
      reloadKey: state.libraryVersion,
      load: state.client.starred,
      builder: (context, results, reload) => RefreshIndicator(
        onRefresh: reload,
        child: results.isEmpty
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: Text('Nothing favorited yet')),
                  ),
                ],
              )
            : ResultsList(results: results, playAllSongs: true),
      ),
    );
  }
}

class ResultsList extends StatelessWidget {
  const ResultsList({super.key, required this.results, this.playAllSongs = false});

  final SearchResults results;
  final bool playAllSongs;

  @override
  Widget build(BuildContext context) {
    final state = AuxScope.of(context);
    final songs = results.songs;
    return ListView(
      children: [
        if (songs.isNotEmpty) ...[
          const SectionHeading('Songs'),
          if (playAllSongs) PlayShuffleRow(songs: songs),
          for (var index = 0; index < songs.length; index++)
            SongTile(
              song: songs[index],
              onTap: () =>
                  playAllSongs ? state.player.playSongs(songs, start: index) : state.player.playSongs([songs[index]]),
            ),
        ],
        if (results.albums.isNotEmpty) ...[
          const SectionHeading('Albums'),
          for (final album in results.albums) AlbumTile(album: album),
        ],
        if (results.artists.isNotEmpty) ...[
          const SectionHeading('Artists'),
          for (final artist in results.artists) ArtistTile(artist: artist),
        ],
      ],
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
