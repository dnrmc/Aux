import 'dart:convert';

import 'package:http/http.dart' as http;

class DirectoryStation {
  const DirectoryStation({
    required this.name,
    required this.streamUrl,
    this.homePage = '',
    this.country = '',
    this.tags = '',
    this.codec = '',
    this.bitrate = 0,
  });

  final String name;
  final String streamUrl;
  final String homePage;
  final String country;
  final String tags;
  final String codec;
  final int bitrate;

  String get details => [
    if (country.isNotEmpty) country,
    if (codec.isNotEmpty) bitrate > 0 ? '$codec $bitrate kbps' : codec,
    if (tags.isNotEmpty) tags.split(',').take(3).join(', '),
  ].join(' · ');

  factory DirectoryStation.fromJson(Map<String, dynamic> json) => DirectoryStation(
    name: ((json['name'] ?? '') as String).trim(),
    streamUrl: ((json['url_resolved'] as String?)?.isNotEmpty == true ? json['url_resolved'] : json['url']) as String,
    homePage: (json['homepage'] ?? '') as String,
    country: (json['country'] ?? '') as String,
    tags: (json['tags'] ?? '') as String,
    codec: (json['codec'] ?? '') as String,
    bitrate: (json['bitrate'] as num?)?.toInt() ?? 0,
  );
}

class RadioDirectory {
  static const _host = 'https://all.api.radio-browser.info';
  static const _resultLimit = 60;
  static const _userAgent = 'Aux';

  static Future<List<DirectoryStation>> search(String query) async {
    final uri = Uri.parse('$_host/json/stations/search').replace(
      queryParameters: {
        'name': query,
        'limit': '$_resultLimit',
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
      },
    );
    final response = await http.get(uri, headers: {'User-Agent': _userAgent});
    if (response.statusCode != 200) throw Exception('Station directory said ${response.statusCode}');
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return list
        .map((item) => DirectoryStation.fromJson(Map<String, dynamic>.from(item as Map)))
        .where((station) => station.streamUrl.isNotEmpty)
        .toList();
  }
}
