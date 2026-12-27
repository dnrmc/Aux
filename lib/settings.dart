import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/models.dart';

enum PageKind { home, playlists, library, artists, albums, favorites, search, radio, downloads }

enum TabType { page, playlist, station }

class TabSpec {
  const TabSpec(this.type, this.id, this.label);

  TabSpec.page(PageKind page) : this(TabType.page, page.name, '');

  final TabType type;
  final String id;
  final String label;

  PageKind? get page => type == TabType.page ? PageKind.values.asNameMap()[id] : null;

  String get key => '${type.name}:$id';

  Map<String, dynamic> toJson() => {'type': type.name, 'id': id, 'label': label};

  static TabSpec? fromJson(Map<String, dynamic> json) {
    final type = TabType.values.asNameMap()[json['type']];
    final id = json['id'] as String?;
    if (type == null || id == null) return null;
    final spec = TabSpec(type, id, (json['label'] ?? '') as String);
    return type == TabType.page && spec.page == null ? null : spec;
  }
}

enum HomeSectionType { mixes, playlists, recentlyAdded, mostPlayed, recentlyPlayed, randomAlbums, favoriteSongs, radio }

enum ViewMode { list, grid }

class AuxSettings extends ChangeNotifier {
  AuxSettings._(this._prefs);

  static const _storageKey = 'aux.settings';
  static const _schemaVersion = 3;
  static const _downloadLimitSchemaVersion = 3;
  static const _mixesSchemaVersion = 2;
  static const minTabs = 2;
  static const maxTabs = 5;
  static const defaultAccent = 0xFFFF7A45;
  static const accentChoices = [
    0xFFFF7A45,
    0xFFE53935,
    0xFFD81B60,
    0xFF8E24AA,
    0xFF3949AB,
    0xFF1E88E5,
    0xFF00ACC1,
    0xFF43A047,
    0xFFC0CA33,
    0xFFFFB300,
  ];
  static final defaultTabs = [
    TabSpec.page(PageKind.home),
    TabSpec.page(PageKind.playlists),
    TabSpec.page(PageKind.library),
    TabSpec.page(PageKind.search),
    TabSpec.page(PageKind.radio),
  ];
  static const maxWidgetShortcuts = 4;
  static const megabyte = 1024 * 1024;
  static const gigabyte = 1024 * megabyte;
  static const unlimited = 0;
  static const originalQuality = 0;
  static const defaultCacheLimit = 2 * gigabyte;
  static const defaultDownloadLimit = 5 * gigabyte;
  static const downloadLimitChoices = [
    unlimited,
    2 * gigabyte,
    5 * gigabyte,
    10 * gigabyte,
    20 * gigabyte,
    50 * gigabyte,
  ];
  static const cacheLimitChoices = [512 * megabyte, gigabyte, 2 * gigabyte, 5 * gigabyte, 10 * gigabyte];
  static const crossfadeChoices = [0, 2, 4, 6, 8, 10, 12];
  static const replayGainReference = -18;
  static const loudnessChoices = {-19: 'Quiet', -14: 'Normal', -11: 'Loud'};
  static const defaultLoudness = -11;
  static const bitrateChoices = [originalQuality, 320, 192, 128, 96];
  static const downloadQualityChoices = [originalQuality, 256, 192, 160, 128];
  static const defaultDownloadQuality = 192;
  static const shrinkThreshold = 1.25;
  static const defaultHomeSections = [
    HomeSectionType.mixes,
    HomeSectionType.playlists,
    HomeSectionType.recentlyAdded,
    HomeSectionType.mostPlayed,
    HomeSectionType.radio,
  ];

  final SharedPreferences? _prefs;
  List<TabSpec> _tabs = List.of(defaultTabs);
  List<HomeSectionType> _homeSections = List.of(defaultHomeSections);
  List<TabSpec> _widgetShortcuts = [];
  final Map<String, String> _sorts = {};
  final Map<String, ViewMode> _views = {};
  ThemeMode _themeMode = ThemeMode.dark;
  bool _wifiOnlyDownloads = true;
  int _downloadLimitBytes = defaultDownloadLimit;
  bool _cacheEnabled = true;
  int _cacheLimitBytes = defaultCacheLimit;
  int _mobileBitrate = originalQuality;
  int _downloadQuality = defaultDownloadQuality;
  int _crossfadeSeconds = 0;
  bool _volumeLevelling = true;
  int _loudness = defaultLoudness;
  bool _mixInDiscover = true;
  int _accent = defaultAccent;

  List<TabSpec> get tabs => List.unmodifiable(_tabs);
  List<HomeSectionType> get homeSections => List.unmodifiable(_homeSections);
  List<TabSpec> get widgetShortcuts => List.unmodifiable(_widgetShortcuts);
  ThemeMode get themeMode => _themeMode;
  Color get accent => Color(_accent);
  bool get wifiOnlyDownloads => _wifiOnlyDownloads;
  int get downloadLimitBytes => _downloadLimitBytes;
  bool get cacheEnabled => _cacheEnabled;
  int get cacheLimitBytes => _cacheLimitBytes;
  int get mobileBitrate => _mobileBitrate;
  int get downloadQuality => _downloadQuality;

  int get shrinkAboveKbps => (_downloadQuality * shrinkThreshold).round();

  int encodingFor(Song song) =>
      _downloadQuality == originalQuality || song.isYoutube || song.sourceKbps < shrinkAboveKbps
      ? originalQuality
      : _downloadQuality;
  int get crossfadeSeconds => _crossfadeSeconds;
  bool get volumeLevelling => _volumeLevelling;
  int get loudness => _loudness;
  bool get mixInDiscover => _mixInDiscover;

  static Future<AuxSettings> load() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (error) {
      debugPrint('Settings storage unavailable: $error');
    }
    final settings = AuxSettings._(prefs);
    final raw = prefs?.getString(_storageKey);
    if (raw != null) {
      try {
        settings._read(jsonDecode(raw) as Map<String, dynamic>);
      } catch (error) {
        debugPrint('Ignoring unreadable settings: $error');
      }
    }
    return settings;
  }

  void _read(Map<String, dynamic> json) {
    final tabs = [
      for (final item in (json['tabs'] as List? ?? const [])) ?TabSpec.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
    if (tabs.length >= minTabs) _tabs = tabs.take(maxTabs).toList();
    _widgetShortcuts = [
      for (final item in (json['widgetShortcuts'] as List? ?? const []))
        ?TabSpec.fromJson(Map<String, dynamic>.from(item as Map)),
    ].take(maxWidgetShortcuts).toList();
    final sections = json['homeSections'] as List?;
    if (sections != null) {
      _homeSections = [for (final name in sections) ?HomeSectionType.values.asNameMap()[name]];
    }
    final version = (json['version'] as num?)?.toInt() ?? 1;
    if (version < _mixesSchemaVersion && !_homeSections.contains(HomeSectionType.mixes)) {
      _homeSections.insert(0, HomeSectionType.mixes);
    }
    (json['sorts'] as Map? ?? const {}).forEach((key, value) => _sorts['$key'] = '$value');
    (json['views'] as Map? ?? const {}).forEach((key, value) {
      final mode = ViewMode.values.asNameMap()[value];
      if (mode != null) _views['$key'] = mode;
    });
    _themeMode = ThemeMode.values.asNameMap()[json['themeMode']] ?? _themeMode;
    _accent = (json['accent'] as num?)?.toInt() ?? _accent;
    _wifiOnlyDownloads = json['wifiOnlyDownloads'] as bool? ?? _wifiOnlyDownloads;
    _downloadLimitBytes = (json['downloadLimitBytes'] as num?)?.toInt() ?? _downloadLimitBytes;
    _cacheEnabled = json['cacheEnabled'] as bool? ?? _cacheEnabled;
    _cacheLimitBytes = (json['cacheLimitBytes'] as num?)?.toInt() ?? _cacheLimitBytes;
    _mobileBitrate = (json['mobileBitrate'] as num?)?.toInt() ?? _mobileBitrate;
    _downloadQuality = (json['downloadQuality'] as num?)?.toInt() ?? _downloadQuality;
    _crossfadeSeconds = (json['crossfadeSeconds'] as num?)?.toInt() ?? _crossfadeSeconds;
    _volumeLevelling = json['volumeLevelling'] as bool? ?? _volumeLevelling;
    _loudness = (json['loudness'] as num?)?.toInt() ?? _loudness;
    _mixInDiscover = json['mixInDiscover'] as bool? ?? _mixInDiscover;
    if (version < _downloadLimitSchemaVersion && _downloadLimitBytes == unlimited) {
      _downloadLimitBytes = defaultDownloadLimit;
    }
  }

  void _changed() {
    notifyListeners();
    final json = {
      'version': _schemaVersion,
      'tabs': _tabs.map((tab) => tab.toJson()).toList(),
      'homeSections': _homeSections.map((section) => section.name).toList(),
      'widgetShortcuts': _widgetShortcuts.map((tab) => tab.toJson()).toList(),
      'sorts': _sorts,
      'views': _views.map((key, value) => MapEntry(key, value.name)),
      'themeMode': _themeMode.name,
      'accent': _accent,
      'wifiOnlyDownloads': _wifiOnlyDownloads,
      'downloadLimitBytes': _downloadLimitBytes,
      'cacheEnabled': _cacheEnabled,
      'cacheLimitBytes': _cacheLimitBytes,
      'mobileBitrate': _mobileBitrate,
      'downloadQuality': _downloadQuality,
      'crossfadeSeconds': _crossfadeSeconds,
      'volumeLevelling': _volumeLevelling,
      'loudness': _loudness,
      'mixInDiscover': _mixInDiscover,
    };
    _prefs?.setString(_storageKey, jsonEncode(json));
  }

  void setTabs(List<TabSpec> tabs) {
    if (tabs.length < minTabs || tabs.length > maxTabs) return;
    _tabs = List.of(tabs);
    _changed();
  }

  void setWidgetShortcuts(List<TabSpec> shortcuts) {
    _widgetShortcuts = shortcuts.take(maxWidgetShortcuts).toList();
    _changed();
  }

  void setHomeSections(List<HomeSectionType> sections) {
    _homeSections = List.of(sections);
    _changed();
  }

  String sortFor(String page, String fallback) => _sorts[page] ?? fallback;

  void setSort(String page, String sort) {
    _sorts[page] = sort;
    _changed();
  }

  ViewMode viewFor(String page) => _views[page] ?? ViewMode.list;

  void setView(String page, ViewMode mode) {
    _views[page] = mode;
    _changed();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _changed();
  }

  void setAccent(Color color) {
    _accent = color.toARGB32();
    _changed();
  }

  void setWifiOnlyDownloads(bool value) {
    _wifiOnlyDownloads = value;
    _changed();
  }

  void setDownloadLimit(int bytes) {
    _downloadLimitBytes = bytes;
    _changed();
  }

  void setCacheEnabled(bool value) {
    _cacheEnabled = value;
    _changed();
  }

  void setCacheLimit(int bytes) {
    _cacheLimitBytes = bytes;
    _changed();
  }

  void setCrossfade(int seconds) {
    _crossfadeSeconds = seconds;
    _changed();
  }

  void setLoudness(int lufs) {
    _loudness = lufs;
    _changed();
  }

  void setMixInDiscover(bool value) {
    _mixInDiscover = value;
    _changed();
  }

  void setVolumeLevelling(bool value) {
    _volumeLevelling = value;
    _changed();
  }

  void setDownloadQuality(int kbps) {
    _downloadQuality = kbps;
    _changed();
  }

  void setMobileBitrate(int kbps) {
    _mobileBitrate = kbps;
    _changed();
  }

  void reset() {
    _tabs = List.of(defaultTabs);
    _homeSections = List.of(defaultHomeSections);
    _sorts.clear();
    _views.clear();
    _themeMode = ThemeMode.dark;
    _accent = defaultAccent;
    _changed();
  }
}
