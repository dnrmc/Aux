import 'dart:async';

import 'package:flutter/material.dart';

import '../api/models.dart';
import '../app_state.dart';
import 'desktop_shell.dart';
import 'library_tab.dart';

class SearchTab extends StatefulWidget {
  const SearchTab({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  static const _debounce = Duration(milliseconds: 350);

  late final _controller = TextEditingController(text: widget.initialQuery);
  Timer? _timer;
  SearchResults? _results;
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
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _timer?.cancel();
    _timer = Timer(_debounce, () => _search(text.trim()));
  }

  Future<void> _search(String query) async {
    if (query.isEmpty) {
      setState(() => _results = null);
      return;
    }
    final request = ++_request;
    setState(() => _loading = true);
    try {
      final results = await AuxScope.read(context).client.search(query);
      if (request == _request) setState(() => _results = results);
      _error = null;
    } catch (error) {
      if (request == _request) setState(() => _error = '$error');
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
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
        Expanded(
          child: _error != null
              ? Center(child: Text(_error!))
              : results == null
              ? const SizedBox.shrink()
              : results.isEmpty
              ? const Center(child: Text('No results'))
              : ResultsList(results: results),
        ),
      ],
    );
  }
}
