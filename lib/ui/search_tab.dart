import 'dart:async';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import '../search_merge.dart';
import 'desktop_shell.dart';
import 'library_tab.dart';
import 'widgets.dart';

class SearchTab extends StatefulWidget {
  const SearchTab({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  static const _debounce = Duration(milliseconds: 350);
  static const _settled = Duration(milliseconds: 1500);

  late final _controller = TextEditingController(text: widget.initialQuery);
  Timer? _timer;
  Timer? _prepareTimer;
  SearchResults? _library;
  SearchResults? _youtube;
  bool _youtubeFailed = false;
  bool _loading = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search(widget.initialQuery));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _prepareTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _timer?.cancel();
    _timer = Timer(_debounce, () => _search(text.trim()));
  }

  Future<void> _search(String query) async {
    _timer?.cancel();
    _prepareTimer?.cancel();
    final request = ++_request;
    if (query.isEmpty) {
      setState(() {
        _library = null;
        _youtube = null;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    final client = AuxScope.read(context).client;
    final discover = client.discover;

    void show(VoidCallback change) {
      if (mounted && request == _request) setState(change);
    }

    Future<void> searchLibrary() async {
      try {
        final found = await client.search(query);
        show(() {
          _library = found;
          _youtube = null;
          _error = null;
        });
      } catch (error) {
        show(() {
          _library = null;
          _youtube = null;
          _error = '$error';
        });
      }
    }

    // Shown after the library's own, so that no row moves away from under a finger.
    final library = searchLibrary();
    SearchResults? youtube;
    var failed = false;
    try {
      youtube = await discover?.search(query);
    } catch (error) {
      debugPrint('Search on ${discover?.source}: $error');
      failed = true;
    }
    await library;
    show(() {
      _youtube = youtube;
      _youtubeFailed = failed;
      _loading = false;
    });
    if (!mounted || request != _request || discover == null || youtube == null || youtube.songs.isEmpty) return;
    if (_library?.songs.isNotEmpty ?? false) return;
    final likely = youtube.songs.first.id;
    _prepareTimer = Timer(_settled, () => discover.prepare([likely]).catchError((Object _) {}));
  }

  Widget _body(BuildContext context) {
    final library = _library;
    final youtube = _youtube;
    final error = _error;
    if (library == null && youtube == null) {
      return error == null || _loading ? const SizedBox.shrink() : Center(child: Text(error));
    }
    const nothing = SearchResults();
    final results = mergeSearch(library ?? nothing, youtube ?? nothing);
    final source = AuxScope.of(context).client.discover?.source;
    final problem = _loading
        ? null
        : error ?? (_youtubeFailed && source != null ? '$source did not answer. These are from your library.' : null);
    if (results.isEmpty) {
      return _loading
          ? const SizedBox.shrink()
          : Center(child: Text(problem == null ? 'No results' : 'No results. $problem'));
    }
    return _MergedResults(key: ValueKey(_request), results: results, problem: problem);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SearchBar(
            controller: _controller,
            autoFocus: widget.initialQuery.isEmpty && isDesktopLayout(context),
            hintText: 'Songs, albums, artists',
            leading: const Icon(Icons.search),
            trailing: [
              if (_controller.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear',
                  onPressed: () {
                    _controller.clear();
                    _search('');
                  },
                ),
            ],
            onChanged: _onChanged,
            onSubmitted: (text) => _search(text.trim()),
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(child: _body(context)),
      ],
    );
  }
}

class _MergedResults extends StatefulWidget {
  const _MergedResults({super.key, required this.results, this.problem});

  final SearchResults results;
  final String? problem;

  @override
  State<_MergedResults> createState() => _MergedResultsState();
}

class _MergedResultsState extends State<_MergedResults> {
  static const _songsOfEach = 6;
  static const _albumsOfEach = 3;
  static const _artists = 6;

  final Set<String> _expanded = {};

  List<WidgetBuilder> _section<T>(String title, List<T> all, List<T> preview, Widget Function(T item) tile) {
    if (all.isEmpty) return const [];
    final expanded = _expanded.contains(title);
    return [
      (_) => SectionHeading(
        title,
        trailing: preview.length == all.length
            ? null
            : TextButton(
                onPressed: () => setState(() => expanded ? _expanded.remove(title) : _expanded.add(title)),
                child: Text(expanded ? 'Show fewer' : 'Show all ${all.length}'),
              ),
      ),
      for (final item in expanded ? all : preview) (_) => tile(item),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final player = AuxScope.of(context).player;
    final results = widget.results;
    final problem = widget.problem;
    final rows = <WidgetBuilder>[
      if (problem != null) (_) => ListTile(leading: const Icon(Icons.info_outline), title: Text(problem)),
      ..._section<Song>(
        'Songs',
        results.songs,
        preview(results.songs, (song) => song.isYoutube, _songsOfEach),
        (song) => SongTile(song: song, onTap: () => player.playSongs([song])),
      ),
      ..._section<Album>(
        'Albums',
        results.albums,
        preview(results.albums, (album) => album.isYoutube, _albumsOfEach),
        (album) => AlbumTile(album: album),
      ),
      ..._section<Artist>(
        'Artists',
        results.artists,
        results.artists.take(_artists).toList(),
        (artist) => ArtistTile(artist: artist),
      ),
    ];
    return ListView.builder(itemCount: rows.length, itemBuilder: (context, index) => rows[index](context));
  }
}
