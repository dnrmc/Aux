import 'api/models.dart';

final _artistSeparator = RegExp(r'[,/;&•]');
final _notInName = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// Brackets that do not make it another recording. "(Live)" or "(Slowed)" do, and someone may be looking for just that.
final _videoNoise = RegExp(
  r'[(\[][^)\]]*\b(official|video|audio|lyrics?|visuali[sz]er|feat|ft|remaster(ed)?|hd|hq)\b[^)\]]*[)\]]',
  caseSensitive: false,
);

String _plain(String text) {
  final plain = text.replaceAll(_videoNoise, '').toLowerCase().replaceAll(_notInName, '');
  return plain.isEmpty ? text.toLowerCase().trim() : plain;
}

String _key(String artist, String title) => '${_plain(artist.split(_artistSeparator).first)}|${_plain(title)}';

String _songKey(Song song) {
  final dash = song.title.indexOf(' - ');
  return dash > 0 ? _key(song.title.substring(0, dash), song.title.substring(dash + 3)) : _key(song.artist, song.title);
}

/// What was found in the library, then what only YouTube has.
SearchResults mergeSearch(SearchResults library, SearchResults youtube) {
  final songs = library.songs.map(_songKey).toSet();
  final albums = library.albums.map((album) => _key(album.artist, album.name)).toSet();
  return SearchResults(
    artists: library.artists,
    albums: [
      ...library.albums,
      for (final album in youtube.albums)
        if (albums.add(_key(album.artist, album.name))) album,
    ],
    songs: [
      ...library.songs,
      for (final song in youtube.songs)
        if (songs.add(_songKey(song))) song,
    ],
  );
}

/// The first few of both kinds, so a long list from the library does not push the rest out of sight.
List<T> preview<T>(List<T> items, bool Function(T) isYoutube, int ofEach) => [
  ...items.where((item) => !isYoutube(item)).take(ofEach),
  ...items.where(isYoutube).take(ofEach),
];
