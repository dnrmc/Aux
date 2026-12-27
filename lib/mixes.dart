import 'dart:math';

import 'package:flutter/material.dart';

import 'api/models.dart';
import 'api/navidrome_client.dart';

const _mixSize = 50;
const _genreMixSize = 60;
const _genreMixCount = 4;
const _radioSimilar = 30;
const _radioGenre = 40;
const _similarArtistCount = 12;
const _similarArtistGenres = 2;
const _albumsPerGenre = 100;
const _youtubePicks = 25;
const _youtubeSeeds = 5;
const _youtubeMixSeeds = 8;
const _youtubePatience = Duration(seconds: 6);
const _genericGenres = {'', 'music', 'other', 'unknown', 'misc', 'various'};

class Mix {
  const Mix({
    this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.load,
    this.shuffle = true,
    this.covers = const [],
  });

  final String? id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Future<List<Song>> Function() load;
  final bool shuffle;
  final List<String> covers;
}

const _previewSongs = 12;
const _previewTiles = 4;

List<String> coversOf(Iterable<Song> songs) {
  final covers = <String>[];
  for (final song in songs) {
    final cover = song.coverArt;
    if (cover != null && !covers.contains(cover)) covers.add(cover);
    if (covers.length == _previewTiles) break;
  }
  return covers;
}

Future<List<String>> _preview(Future<List<Song>> songs) => songs.then(coversOf).catchError((Object _) => <String>[]);

bool _meaningfulGenre(String genre) => !_genericGenres.contains(genre.trim().toLowerCase());

Future<List<Mix>> buildMixes(NavidromeClient client) async {
  final genres = (await client.genreCounts())
      .where((genre) => _meaningfulGenre(genre.name))
      .take(_genreMixCount)
      .toList();
  final results = await Future.wait<Object>([
    _personalMixes(client).catchError((Object error) {
      debugPrint('Daily mixes unavailable: $error');
      return <Mix>[];
    }),
    _preview(client.sortedSongs(sort: 'play_count', limit: _previewSongs)),
    _preview(client.randomSongs(size: _previewSongs)),
    _preview(client.sortedSongs(sort: 'created_at', limit: _previewSongs)),
    _preview(client.sortedSongs(sort: 'play_date', descending: false, starredOnly: true, limit: _previewSongs)),
    for (final genre in genres) _preview(client.randomSongs(size: _previewSongs, genre: genre.name)),
  ]);
  final personal = results[0] as List<Mix>;
  List<String> covers(int index) => results[index] as List<String>;
  return [
    ...personal,
    if (client.supportsNative)
      Mix(
        id: 'on-repeat',
        title: 'On repeat',
        subtitle: 'Your most played songs',
        icon: Icons.repeat,
        covers: covers(1),
        load: () => client.sortedSongs(sort: 'play_count', limit: _mixSize),
      ),
    Mix(
      id: 'discover',
      title: 'Discover',
      subtitle: 'Random picks from your library',
      icon: Icons.explore,
      covers: covers(2),
      load: () => client.randomSongs(size: _mixSize),
      shuffle: false,
    ),
    if (client.supportsNative) ...[
      Mix(
        id: 'fresh',
        title: 'Fresh',
        subtitle: 'Newest songs in your library',
        icon: Icons.fiber_new,
        covers: covers(3),
        load: () => client.sortedSongs(sort: 'created_at', limit: _mixSize),
      ),
      Mix(
        id: 'forgotten-favorites',
        title: 'Forgotten favorites',
        subtitle: 'Loved songs you have not played lately',
        icon: Icons.history,
        covers: covers(4),
        load: () => client.sortedSongs(sort: 'play_date', descending: false, starredOnly: true, limit: _mixSize),
      ),
    ],
    for (var index = 0; index < genres.length; index++)
      Mix(
        id: 'genre-${genres[index].name.toLowerCase()}',
        title: '${genres[index].name} mix',
        subtitle: '${genres[index].songs} songs to pick from',
        icon: Icons.graphic_eq,
        covers: covers(5 + index),
        load: () async {
          final songs = await client.randomSongs(size: _genreMixSize, genre: genres[index].name);
          return withoutDoubles(songs, await _similarOnYoutube(client, songs));
        },
      ),
  ];
}

List<Song> _unique(Iterable<Song> songs) {
  final seen = <String>{};
  return [
    for (final song in songs)
      if (seen.add(song.id)) song,
  ];
}

final _artistSeparator = RegExp(r'[,/;&•]');

/// The same song has a different id on YouTube and often an artist or a "(Official Video)" in its title.
String _songKey(Song song) {
  final dash = song.title.indexOf(' - ');
  final artist = dash > 0 ? song.title.substring(0, dash) : song.artist.split(_artistSeparator).first;
  final title = dash > 0 ? song.title.substring(dash + 3) : song.title;
  String plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[(\[].*?[)\]]'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  return '${plain(artist)}|${plain(title)}';
}

Future<List<Song>> _similarOnYoutube(
  NavidromeClient client,
  Iterable<Song> seeds, {
  int count = _youtubePicks,
  int maxSeeds = _youtubeSeeds,
}) async {
  final discover = client.discover;
  final wanted = client.mixInDiscover ? seeds : seeds.where((song) => song.isYoutube);
  if (discover == null) return [];
  final picked = (wanted.toList()..shuffle(Random())).take(maxSeeds).toList();
  final found = await Future.wait(
    picked.map((seed) => discover.similarTo(seed).timeout(_youtubePatience).catchError((Object _) => <Song>[])),
  );
  return takeTurns(found, known: [...seeds, ...?_cachedHistory?.songs.values], count: count);
}

/// Takes one song from each list in turn, leaving out what is already known.
List<Song> takeTurns(List<List<Song>> lists, {Iterable<Song> known = const [], required int count}) {
  final seen = known.map(_songKey).toSet();
  final longest = lists.fold(0, (length, list) => max(length, list.length));
  return [
    for (var index = 0; index < longest; index++)
      for (final list in lists)
        if (index < list.length && seen.add(_songKey(list[index]))) list[index],
  ].take(count).toList();
}

/// Library songs first, so a song that is in both is played from the library.
List<Song> withoutDoubles(Iterable<Song> library, Iterable<Song> youtube) {
  final own = _unique(library);
  final seen = own.map(_songKey).toSet();
  return [
    ...own,
    for (final song in youtube)
      if (seen.add(_songKey(song))) song,
  ];
}

Future<List<Song>> songRadio(NavidromeClient client, Song seed) async {
  final youtube = _similarOnYoutube(client, [seed], count: seed.isYoutube ? _mixSize : _youtubePicks);
  final results = await Future.wait([
    if (seed.inLibrary) client.similarSongs(seed.id, count: _radioSimilar).catchError((_) => <Song>[]),
    if (_meaningfulGenre(seed.genre))
      client.randomSongs(size: _radioGenre, genre: seed.genre).catchError((_) => <Song>[]),
  ]);
  final songs = withoutDoubles([seed, ...results.expand((songs) => songs)], await youtube);
  return [seed, ...songs.skip(1).toList()..shuffle(Random())];
}

Future<List<String>> artistGenres(NavidromeClient client, List<Album> albums) async {
  final counts = <String, int>{};
  for (final album in albums) {
    if (_meaningfulGenre(album.genre)) counts[album.genre] = (counts[album.genre] ?? 0) + 1;
  }
  final ranked = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return ranked;
}

Future<List<Song>> artistRadio(NavidromeClient client, Artist artist, List<Album> albums) async {
  final youtube = _similarOnYoutube(client, [Song(id: '', title: '', artist: artist.name)]);
  final genres = await artistGenres(client, albums);
  final results = await Future.wait([
    client.similarSongs(artist.id, count: _radioSimilar).catchError((_) => <Song>[]),
    if (genres.isNotEmpty) client.randomSongs(size: _radioGenre, genre: genres.first).catchError((_) => <Song>[]),
  ]);
  return withoutDoubles(results.expand((songs) => songs), await youtube)..shuffle(Random());
}

Future<List<Artist>> similarArtists(NavidromeClient client, String artistId, List<Album> albums) async {
  final genres = (await artistGenres(client, albums)).take(_similarArtistGenres).toList();
  if (genres.isEmpty) return [];
  final pages = await Future.wait(
    genres.map(
      (genre) => client.albums(type: 'byGenre', genre: genre, size: _albumsPerGenre).catchError((_) => <Album>[]),
    ),
  );
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final album in pages.expand((page) => page)) {
    final id = album.artistId;
    if (id == null || id == artistId) continue;
    counts[id] = (counts[id] ?? 0) + 1;
    names[id] = album.artist;
  }
  final ranked = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [for (final id in ranked.take(_similarArtistCount)) Artist(id: id, name: names[id]!, albumCount: counts[id]!)];
}

const _collectionPicks = 25;
const _collectionSeeds = 3;
const _collectionSimilar = 15;
const _collectionGenreSongs = 30;
const _collectionGenres = 2;

Future<List<Song>> collectionRadio(NavidromeClient client, List<Song> songs) async {
  if (songs.isEmpty) return [];
  final random = Random();
  final shuffled = List.of(songs)..shuffle(random);
  final counts = <String, int>{};
  for (final song in songs) {
    if (_meaningfulGenre(song.genre)) counts[song.genre] = (counts[song.genre] ?? 0) + 1;
  }
  final genres = (counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!))).take(_collectionGenres);
  final youtube = _similarOnYoutube(client, shuffled);
  final results = await Future.wait([
    for (final seed in shuffled.where((song) => song.inLibrary).take(_collectionSeeds))
      client.similarSongs(seed.id, count: _collectionSimilar).catchError((_) => <Song>[]),
    for (final genre in genres)
      client.randomSongs(size: _collectionGenreSongs, genre: genre).catchError((_) => <Song>[]),
  ]);
  return withoutDoubles([...shuffled.take(_collectionPicks), ...results.expand((list) => list)], await youtube)
    ..shuffle(random);
}

const _historyPlays = 5000;
const _idBatch = 100;
const _historyLifetime = Duration(hours: 6);
const _dailyMixCount = 4;
const _dailyMixMinimumPlays = 15;
const _dailyMixPlayed = 30;
const _dailyMixFresh = 25;
const _dailyMixArtistsShown = 3;
const _weekdayMinimumPlays = 10;
const _weekdayPlayed = 40;
const _weekdayFresh = 15;
const _weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

class ListeningHistory {
  ListeningHistory(this.plays, this.songs, this.loadedAt);

  final List<({String songId, DateTime at})> plays;
  final Map<String, Song> songs;
  final DateTime loadedAt;
}

ListeningHistory? _cachedHistory;

Future<ListeningHistory> listeningHistory(NavidromeClient client) async {
  final cached = _cachedHistory;
  if (cached != null && DateTime.now().difference(cached.loadedAt) < _historyLifetime) return cached;
  final plays = await client.plays(limit: _historyPlays);
  final ids = {for (final play in plays) play.songId}.toList();
  final songs = <String, Song>{};
  for (var start = 0; start < ids.length; start += _idBatch) {
    final batch = ids.sublist(start, min(start + _idBatch, ids.length));
    for (final song in await client.songsByIds(batch)) {
      songs[song.id] = song;
    }
  }
  return _cachedHistory = ListeningHistory(plays, songs, DateTime.now());
}

List<Song> _topSongs(Map<String, int> counts, Map<String, Song> songs, int limit) {
  final ranked = counts.keys.where(songs.containsKey).toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return [for (final id in ranked.take(limit)) songs[id]!];
}

Future<List<Mix>> _personalMixes(NavidromeClient client) async {
  final history = await listeningHistory(client);
  final mixes = <Mix>[];

  final discover = client.discover;
  if (discover != null && client.mixInDiscover && history.songs.isNotEmpty) {
    final counts = <String, int>{};
    for (final play in history.plays) {
      counts[play.songId] = (counts[play.songId] ?? 0) + 1;
    }
    final favorites = _topSongs(counts, history.songs, _mixSize);
    mixes.add(
      Mix(
        id: 'new-to-you',
        title: 'New to you',
        subtitle: 'From ${discover.source}, close to what you play',
        icon: Icons.auto_awesome,
        covers: coversOf(List.of(favorites)..shuffle(Random())),
        load: () => _similarOnYoutube(client, favorites, count: _mixSize, maxSeeds: _youtubeMixSeeds),
      ),
    );
  }

  final today = DateTime.now().weekday;
  final weekdayCounts = <String, int>{};
  for (final play in history.plays) {
    if (play.at.weekday == today) weekdayCounts[play.songId] = (weekdayCounts[play.songId] ?? 0) + 1;
  }
  final weekdayTotal = weekdayCounts.values.fold(0, (sum, value) => sum + value);
  if (weekdayTotal >= _weekdayMinimumPlays) {
    final dayName = _weekdayNames[today - 1];
    mixes.add(
      Mix(
        id: 'weekday',
        title: 'Your $dayName mix',
        subtitle: 'What you usually play on ${dayName}s',
        icon: Icons.today,
        covers: coversOf(_topSongs(weekdayCounts, history.songs, _previewSongs)),
        load: () async {
          final played = _topSongs(weekdayCounts, history.songs, _weekdayPlayed);
          final youtube = _similarOnYoutube(client, played);
          final genres = <String, int>{};
          for (final song in played) {
            if (_meaningfulGenre(song.genre)) genres[song.genre] = (genres[song.genre] ?? 0) + 1;
          }
          final topGenre = genres.isEmpty
              ? null
              : (genres.keys.toList()..sort((a, b) => genres[b]!.compareTo(genres[a]!))).first;
          final fresh = topGenre == null ? <Song>[] : await client.randomSongs(size: _weekdayFresh, genre: topGenre);
          return withoutDoubles([...played, ...fresh], await youtube);
        },
      ),
    );
  }

  final genrePlays = <String, Map<String, int>>{};
  final spellings = <String, Map<String, int>>{};
  for (final play in history.plays) {
    final song = history.songs[play.songId];
    if (song == null || !_meaningfulGenre(song.genre)) continue;
    final key = song.genre.trim().toLowerCase();
    final counts = genrePlays.putIfAbsent(key, () => {});
    counts[song.id] = (counts[song.id] ?? 0) + 1;
    final spelling = spellings.putIfAbsent(key, () => {});
    spelling[song.genre] = (spelling[song.genre] ?? 0) + 1;
  }
  String displayName(String key) {
    final options = spellings[key]!;
    return options.keys.reduce((a, b) => options[a]! >= options[b]! ? a : b);
  }

  int total(Map<String, int> counts) => counts.values.fold(0, (sum, value) => sum + value);
  final ranked = genrePlays.keys.where((genre) => total(genrePlays[genre]!) >= _dailyMixMinimumPlays).toList()
    ..sort((a, b) => total(genrePlays[b]!).compareTo(total(genrePlays[a]!)));
  for (var index = 0; index < min(_dailyMixCount, ranked.length); index++) {
    final key = ranked[index];
    final genre = displayName(key);
    final spellingsForGenre = spellings[key]!.keys.toList();
    final counts = genrePlays[key]!;
    final played = _topSongs(counts, history.songs, _dailyMixPlayed);
    final artists = <String>[];
    for (final song in played) {
      if (!artists.contains(song.artist)) artists.add(song.artist);
      if (artists.length == _dailyMixArtistsShown) break;
    }
    mixes.add(
      Mix(
        id: 'daily-${index + 1}',
        title: 'Daily Mix ${index + 1}',
        subtitle: '$genre: ${artists.join(', ')}',
        icon: Icons.wb_sunny_outlined,
        covers: coversOf(played),
        load: () async {
          final youtube = _similarOnYoutube(client, played);
          final perSpelling = (_dailyMixFresh / spellingsForGenre.length).ceil();
          final fresh = await Future.wait(
            spellingsForGenre.map(
              (name) => client.randomSongs(size: perSpelling, genre: name).catchError((_) => <Song>[]),
            ),
          );
          return withoutDoubles([...played, ...fresh.expand((songs) => songs)], await youtube);
        },
      ),
    );
  }
  return mixes;
}
