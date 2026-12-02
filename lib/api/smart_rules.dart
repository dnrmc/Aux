enum FieldKind { text, number, boolean, date, playlist }

class SmartField {
  const SmartField(this.key, this.label, this.kind);

  final String key;
  final String label;
  final FieldKind kind;
}

const playlistFieldKey = 'id';

const smartFields = [
  SmartField('title', 'Title', FieldKind.text),
  SmartField('artist', 'Artist', FieldKind.text),
  SmartField('albumartist', 'Album artist', FieldKind.text),
  SmartField('album', 'Album', FieldKind.text),
  SmartField('genre', 'Genre', FieldKind.text),
  SmartField('comment', 'Comment', FieldKind.text),
  SmartField('filepath', 'File path', FieldKind.text),
  SmartField('filetype', 'File type', FieldKind.text),
  SmartField('year', 'Year', FieldKind.number),
  SmartField('rating', 'Rating', FieldKind.number),
  SmartField('playcount', 'Play count', FieldKind.number),
  SmartField('duration', 'Duration (seconds)', FieldKind.number),
  SmartField('bpm', 'BPM', FieldKind.number),
  SmartField('bitrate', 'Bitrate', FieldKind.number),
  SmartField('tracknumber', 'Track number', FieldKind.number),
  SmartField('loved', 'Loved', FieldKind.boolean),
  SmartField('compilation', 'Compilation', FieldKind.boolean),
  SmartField('dateadded', 'Date added', FieldKind.date),
  SmartField('lastplayed', 'Last played', FieldKind.date),
  SmartField('dateloved', 'Date loved', FieldKind.date),
  SmartField(playlistFieldKey, 'Playlist', FieldKind.playlist),
];

const operatorLabels = {
  'is': 'is',
  'isNot': 'is not',
  'contains': 'contains',
  'notContains': 'does not contain',
  'startsWith': 'starts with',
  'endsWith': 'ends with',
  'gt': 'greater than',
  'lt': 'less than',
  'inTheRange': 'between',
  'before': 'before',
  'after': 'after',
  'inTheLast': 'in the last (days)',
  'notInTheLast': 'not in the last (days)',
  'inPlaylist': 'in playlist',
  'notInPlaylist': 'not in playlist',
};

const operatorsByKind = {
  FieldKind.text: ['contains', 'notContains', 'is', 'isNot', 'startsWith', 'endsWith'],
  FieldKind.number: ['is', 'isNot', 'gt', 'lt', 'inTheRange'],
  FieldKind.boolean: ['is'],
  FieldKind.date: ['inTheLast', 'notInTheLast', 'before', 'after'],
  FieldKind.playlist: ['inPlaylist', 'notInPlaylist'],
};

const sortFields = {
  'dateadded': 'Date added',
  'title': 'Title',
  'artist': 'Artist',
  'album': 'Album',
  'year': 'Year',
  'playcount': 'Play count',
  'lastplayed': 'Last played',
  'rating': 'Rating',
  'random': 'Random',
};

SmartField fieldFor(String key) =>
    smartFields.firstWhere((field) => field.key == key, orElse: () => SmartField(key, key, FieldKind.text));

String _canonicalOperator(String key) =>
    operatorLabels.keys.firstWhere((op) => op.toLowerCase() == key.toLowerCase(), orElse: () => key);

sealed class SmartItem {
  Map<String, dynamic> toJson();
}

class SmartRule extends SmartItem {
  SmartRule({required this.operator, required this.field, required this.value});

  String operator;
  String field;
  Object? value;

  SmartField get smartField => fieldFor(field);

  @override
  Map<String, dynamic> toJson() => {
    operator: {field: _encodedValue()},
  };

  Object? _encodedValue() {
    final kind = smartField.kind;
    final raw = value;
    if (operator == 'inTheRange' && raw is List) {
      return raw.map((part) => num.tryParse('$part') ?? part).toList();
    }
    if (kind == FieldKind.number || operator == 'inTheLast' || operator == 'notInTheLast') {
      return num.tryParse('$raw') ?? raw;
    }
    if (kind == FieldKind.boolean) return raw == true || raw == 'true';
    return raw;
  }
}

class RawSmartItem extends SmartItem {
  RawSmartItem(this.json);

  final Map<String, dynamic> json;

  @override
  Map<String, dynamic> toJson() => json;
}

class SmartRules {
  SmartRules({this.matchAll = true, List<SmartItem>? items, this.sort = '-dateadded', this.limit})
    : items = items ?? [];

  bool matchAll;
  final List<SmartItem> items;
  String sort;
  int? limit;
  final Map<String, dynamic> preserved = {};

  static const _knownKeys = {'all', 'any', 'sort', 'order', 'limit'};
  static const _conjunctions = {'all', 'any'};

  factory SmartRules.fromJson(Map<String, dynamic> json) {
    final matchAll = json['any'] == null;
    final rawItems = (json[matchAll ? 'all' : 'any'] as List?) ?? const [];
    final rules = SmartRules(
      matchAll: matchAll,
      items: rawItems.map((item) => _parseItem(Map<String, dynamic>.from(item as Map))).toList(),
      sort: _parseSort(json['sort'] as String?, json['order'] as String?),
      limit: (json['limit'] as num?)?.toInt(),
    );
    for (final entry in json.entries) {
      if (!_knownKeys.contains(entry.key)) rules.preserved[entry.key] = entry.value;
    }
    return rules;
  }

  static SmartItem _parseItem(Map<String, dynamic> item) {
    if (item.length != 1) return RawSmartItem(item);
    final operatorKey = item.keys.single;
    if (_conjunctions.contains(operatorKey.toLowerCase())) return RawSmartItem(item);
    final body = item[operatorKey];
    if (body is! Map || body.length != 1) return RawSmartItem(item);
    final field = body.keys.single as String;
    return SmartRule(operator: _canonicalOperator(operatorKey), field: field.toLowerCase(), value: body[field]);
  }

  static String _parseSort(String? sort, String? order) {
    if (sort == null || sort.isEmpty) return '-dateadded';
    if (sort.startsWith('-') || sort.startsWith('+')) return sort.split(',').first;
    return '${order == 'desc' ? '-' : '+'}$sort';
  }

  String get sortField => sort.substring(1);

  bool get sortDescending => sort.startsWith('-');

  Map<String, dynamic> toJson() => {
    ...preserved,
    matchAll ? 'all' : 'any': items.map((item) => item.toJson()).toList(),
    'sort': sort,
    if (limit != null && limit! > 0) 'limit': limit,
  };
}
