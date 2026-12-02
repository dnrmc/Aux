import 'package:flutter/material.dart';

import '../settings.dart';
import 'downloads_tab.dart';
import 'home_tab.dart';
import 'library_tab.dart';
import 'playlist_screen.dart';
import 'playlists_tab.dart';
import 'radio_tab.dart';
import 'search_tab.dart';

class PageInfo {
  const PageInfo(this.label, this.icon, this.selectedIcon, this.build, {this.needsServer = true});

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() build;
  final bool needsServer;
}

final pages = <PageKind, PageInfo>{
  PageKind.home: PageInfo('Home', Icons.home_outlined, Icons.home, () => const HomeTab()),
  PageKind.playlists: PageInfo('Playlists', Icons.queue_music_outlined, Icons.queue_music, () => const PlaylistsTab()),
  PageKind.library: PageInfo('Library', Icons.library_music_outlined, Icons.library_music, () => const LibraryTab()),
  PageKind.artists: PageInfo('Artists', Icons.person_outline, Icons.person, () => const ArtistsPage()),
  PageKind.albums: PageInfo('Albums', Icons.album_outlined, Icons.album, () => const AlbumsPage()),
  PageKind.favorites: PageInfo('Favorites', Icons.favorite_border, Icons.favorite, () => const FavoritesPage()),
  PageKind.search: PageInfo('Search', Icons.search_outlined, Icons.search, () => const SearchTab()),
  PageKind.radio: PageInfo('Radio', Icons.radio_outlined, Icons.radio, () => const RadioTab()),
  PageKind.downloads: PageInfo(
    'Downloads',
    Icons.download_outlined,
    Icons.download,
    () => const DownloadsTab(),
    needsServer: false,
  ),
};

String tabLabel(TabSpec tab) => tab.page != null ? pages[tab.page]!.label : tab.label;

IconData tabIcon(TabSpec tab, {bool selected = false}) => switch (tab.type) {
  TabType.page => selected ? pages[tab.page]!.selectedIcon : pages[tab.page]!.icon,
  TabType.playlist => selected ? Icons.playlist_play : Icons.playlist_play_outlined,
  TabType.station => Icons.sensors,
};

Widget buildTab(TabSpec tab) => switch (tab.type) {
  TabType.page => pages[tab.page]!.build(),
  TabType.playlist => PlaylistScreen(playlistId: tab.id, title: tab.label, embedded: true),
  TabType.station => const SizedBox.shrink(),
};

bool tabNeedsServer(TabSpec tab) => tab.page == null || pages[tab.page]!.needsServer;

const homeSectionLabels = {
  HomeSectionType.mixes: 'Mixes for you',
  HomeSectionType.playlists: 'Playlists',
  HomeSectionType.recentlyAdded: 'Recently added',
  HomeSectionType.mostPlayed: 'Most played',
  HomeSectionType.recentlyPlayed: 'Recently played',
  HomeSectionType.randomAlbums: 'Random albums',
  HomeSectionType.favoriteSongs: 'Favorite songs',
  HomeSectionType.radio: 'Radio',
};
