const youtubeIdPrefix = 'yt-';

bool isYoutubeId(String id) => id.startsWith(youtubeIdPrefix);

class Song {
  const Song({
    required this.id,
    required this.title,
    this.artist = '',
    this.artistId,
    this.album = '',
    this.albumId,
    this.coverArt,
    this.duration = 0,
    this.track,
    this.year,
    this.suffix = 'mp3',
    this.size = 0,
    this.bitRate = 0,
    this.starred = false,
    this.radioUrl,
    this.genre = '',
    this.trackGain,
    this.trackPeak,
  });

  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String album;
  final String? albumId;
  final String? coverArt;
  final int duration;
  final int? track;
  final int? year;
  final String suffix;
  final int size;
  final int bitRate;
  final bool starred;
  final String? radioUrl;
  final String genre;
  final double? trackGain;
  final double? trackPeak;

  bool get isRadio => radioUrl != null;
  bool get isYoutube => isYoutubeId(id);
  bool get inLibrary => !isRadio && !isYoutube;

  static const _bitsPerByte = 8;
  static const _bitsPerKilobit = 1000;

  int get sourceKbps => bitRate > 0
      ? bitRate
      : duration > 0
      ? size * _bitsPerByte ~/ duration ~/ _bitsPerKilobit
      : 0;

  factory Song.fromNative(Map<String, dynamic> json) => Song(
    id: json['id'] as String,
    title: (json['title'] ?? '') as String,
    artist: (json['artist'] ?? '') as String,
    artistId: json['artistId'] as String?,
    album: (json['album'] ?? '') as String,
    albumId: json['albumId'] as String?,
    coverArt: 'mf-${json['id']}',
    duration: (json['duration'] as num?)?.round() ?? 0,
    track: (json['trackNumber'] as num?)?.toInt(),
    year: (json['year'] as num?)?.toInt(),
    suffix: (json['suffix'] ?? 'mp3') as String,
    size: (json['size'] as num?)?.toInt() ?? 0,
    bitRate: (json['bitRate'] as num?)?.toInt() ?? 0,
    starred: json['starred'] == true,
    genre: (json['genre'] ?? '') as String,
    trackGain: (json['rgTrackGain'] as num?)?.toDouble(),
    trackPeak: (json['rgTrackPeak'] as num?)?.toDouble(),
  );

  factory Song.fromRadio(RadioStation station) =>
      Song(id: 'radio-${station.id}', title: station.name, artist: 'Radio', radioUrl: station.streamUrl);

  factory Song.fromJson(Map<String, dynamic> json) => Song(
    id: json['id'] as String,
    title: (json['title'] ?? json['name'] ?? '') as String,
    artist: (json['artist'] ?? '') as String,
    artistId: json['artistId'] as String?,
    album: (json['album'] ?? '') as String,
    albumId: json['albumId'] as String?,
    coverArt: json['coverArt'] as String?,
    duration: (json['duration'] as num?)?.round() ?? 0,
    track: (json['track'] as num?)?.toInt(),
    year: (json['year'] as num?)?.toInt(),
    suffix: (json['suffix'] ?? 'mp3') as String,
    size: (json['size'] as num?)?.toInt() ?? 0,
    bitRate: (json['bitRate'] as num?)?.toInt() ?? 0,
    starred: json['starred'] != null && json['starred'] != false,
    genre: (json['genre'] ?? '') as String,
    trackGain: _replayGain(json, 'trackGain'),
    trackPeak: _replayGain(json, 'trackPeak'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'artistId': artistId,
    'album': album,
    'albumId': albumId,
    'coverArt': coverArt,
    'duration': duration,
    'track': track,
    'year': year,
    'suffix': suffix,
    'size': size,
    if (bitRate > 0) 'bitRate': bitRate,
    if (starred) 'starred': true,
    if (genre.isNotEmpty) 'genre': genre,
    'trackGain': ?trackGain,
    'trackPeak': ?trackPeak,
  };

  Song copyWith({bool? starred}) => Song(
    id: id,
    title: title,
    artist: artist,
    artistId: artistId,
    album: album,
    albumId: albumId,
    coverArt: coverArt,
    duration: duration,
    track: track,
    year: year,
    suffix: suffix,
    size: size,
    bitRate: bitRate,
    starred: starred ?? this.starred,
    radioUrl: radioUrl,
    genre: genre,
    trackGain: trackGain,
    trackPeak: trackPeak,
  );

  static double? _replayGain(Map<String, dynamic> json, String key) {
    final nested = json['replayGain'];
    final value = nested is Map ? nested[key] : json[key];
    return (value as num?)?.toDouble();
  }
}

class Album {
  const Album({
    required this.id,
    required this.name,
    this.artist = '',
    this.artistId,
    this.coverArt,
    this.songCount = 0,
    this.year,
    this.starred = false,
    this.genre = '',
  });

  final String id;
  final String name;
  final String artist;
  final String? artistId;
  final String? coverArt;
  final int songCount;
  final int? year;
  final bool starred;
  final String genre;

  bool get isYoutube => isYoutubeId(id);

  factory Album.fromJson(Map<String, dynamic> json) => Album(
    id: json['id'] as String,
    name: (json['name'] ?? json['title'] ?? '') as String,
    artist: (json['artist'] ?? '') as String,
    artistId: json['artistId'] as String?,
    coverArt: json['coverArt'] as String?,
    songCount: (json['songCount'] as num?)?.toInt() ?? 0,
    year: (json['year'] as num?)?.toInt(),
    starred: json['starred'] != null,
    genre: (json['genre'] ?? '') as String,
  );
}

class Artist {
  const Artist({required this.id, required this.name, this.albumCount = 0, this.coverArt, this.starred = false});

  final String id;
  final String name;
  final int albumCount;
  final String? coverArt;
  final bool starred;

  factory Artist.fromJson(Map<String, dynamic> json) => Artist(
    id: json['id'] as String,
    name: (json['name'] ?? '') as String,
    albumCount: (json['albumCount'] as num?)?.toInt() ?? 0,
    coverArt: json['coverArt'] as String?,
    starred: json['starred'] != null,
  );
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.songCount = 0,
    this.duration = 0,
    this.owner = '',
    this.coverArt,
    this.isSmart = false,
    this.readonly = false,
  });

  final String id;
  final String name;
  final int songCount;
  final int duration;
  final String owner;
  final String? coverArt;
  final bool isSmart;
  final bool readonly;

  bool get tracksEditable => !isSmart && !readonly;

  factory Playlist.fromJson(Map<String, dynamic> json) => Playlist(
    id: json['id'] as String,
    name: (json['name'] ?? '') as String,
    songCount: (json['songCount'] as num?)?.toInt() ?? 0,
    duration: (json['duration'] as num?)?.round() ?? 0,
    owner: (json['owner'] ?? '') as String,
    coverArt: json['coverArt'] as String?,
    isSmart: json['validUntil'] != null || json['isSmart'] == true,
    readonly: json['readonly'] == true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'songCount': songCount,
    'duration': duration,
    'owner': owner,
    'coverArt': coverArt,
    'isSmart': isSmart,
    'readonly': readonly,
  };
}

class SearchResults {
  const SearchResults({this.artists = const [], this.albums = const [], this.songs = const []});

  final List<Artist> artists;
  final List<Album> albums;
  final List<Song> songs;

  bool get isEmpty => artists.isEmpty && albums.isEmpty && songs.isEmpty;
}

class RadioStation {
  const RadioStation({required this.id, required this.name, required this.streamUrl, this.homePageUrl = ''});

  final String id;
  final String name;
  final String streamUrl;
  final String homePageUrl;

  factory RadioStation.fromJson(Map<String, dynamic> json) => RadioStation(
    id: json['id'] as String,
    name: (json['name'] ?? '') as String,
    streamUrl: (json['streamUrl'] ?? '') as String,
    homePageUrl: (json['homePageUrl'] ?? '') as String,
  );
}
