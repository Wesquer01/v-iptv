/// Modelos de dados da API Xtream (player_api.php), já normalizados.
library;

import '../util/json_read.dart';

/// Dados de acesso. `toString` nunca mostra a senha.
class XtreamCredentials {
  XtreamCredentials({required String server, required this.username, required this.password})
      : server = normalizeXtreamServer(server);

  /// Endereço base normalizado, ex.: `http://exemplo.com:8080` (sem barra final).
  final Uri server;
  final String username;
  final String password;

  @override
  String toString() => 'XtreamCredentials(${server.host}, usuário: $username, senha: ***)';
}

/// Aceita o que o usuário costuma digitar/colar:
///  "exemplo.com", "exemplo.com:8080", "http://exemplo.com/", ".../player_api.php",
///  ".../get.php?username=...". Devolve só esquema + host + porta + prefixo de caminho.
Uri normalizeXtreamServer(String input) {
  var s = input.trim();
  if (!s.contains('://')) s = 'http://$s';
  var u = Uri.parse(s);
  var path = u.path;
  for (final end in ['/player_api.php', '/get.php', '/xmltv.php', '/panel_api.php']) {
    final i = path.indexOf(end);
    if (i >= 0) path = path.substring(0, i);
  }
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  u = Uri(scheme: u.scheme.toLowerCase(), host: u.host, port: u.hasPort ? u.port : null, path: path);
  return u;
}

class XtreamAccount {
  XtreamAccount({
    required this.authenticated,
    this.status,
    this.expiresAt,
    this.isTrial = false,
    this.activeConnections,
    this.maxConnections,
    this.allowedFormats = const [],
    this.serverTimezone,
    this.serverTimestamp,
  });

  factory XtreamAccount.fromJson(Map<String, Object?> json) {
    final u = readMap(json['user_info']);
    final s = readMap(json['server_info']);
    return XtreamAccount(
      authenticated: readBool(u['auth']),
      status: readString(u['status']),
      expiresAt: readUnixSeconds(u['exp_date']),
      isTrial: readBool(u['is_trial']),
      activeConnections: readInt(u['active_cons']),
      maxConnections: readInt(u['max_connections']),
      allowedFormats: readStringList(u['allowed_output_formats']),
      serverTimezone: readString(s['timezone']),
      serverTimestamp: readUnixSeconds(s['timestamp_now']),
    );
  }

  final bool authenticated;

  /// Texto do painel: "Active", "Expired", "Banned", "Disabled"...
  final String? status;
  final DateTime? expiresAt;
  final bool isTrial;
  final int? activeConnections;
  final int? maxConnections;

  /// Ex.: ["m3u8", "ts", "rtmp"].
  final List<String> allowedFormats;
  final String? serverTimezone;
  final DateTime? serverTimestamp;

  bool get isActive => (status ?? 'active').toLowerCase() == 'active';
}

class XtreamCategory {
  const XtreamCategory({required this.id, required this.name, this.parentId});

  final String id;
  final String name;
  final String? parentId;

  static XtreamCategory? fromJson(Object? raw) {
    final j = readMap(raw);
    final id = readId(j['category_id']);
    if (id == null) return null;
    return XtreamCategory(
      id: id,
      name: readString(j['category_name']) ?? 'Sem nome',
      parentId: readId(j['parent_id']) == '0' ? null : readId(j['parent_id']),
    );
  }
}

class XtreamLiveStream {
  const XtreamLiveStream({
    required this.streamId,
    required this.name,
    this.number,
    this.icon,
    this.epgChannelId,
    this.categoryId,
    this.categoryIds = const [],
    this.hasArchive = false,
    this.archiveDays,
    this.addedAt,
  });

  final String streamId;
  final String name;
  final int? number;
  final String? icon;
  final String? epgChannelId;
  final String? categoryId;

  /// Alguns painéis colocam o canal em várias categorias ("category_ids": [1, 5]).
  final List<String> categoryIds;
  final bool hasArchive;
  final int? archiveDays;
  final DateTime? addedAt;

  static XtreamLiveStream? fromJson(Object? raw) {
    final j = readMap(raw);
    final id = readId(j['stream_id']);
    if (id == null) return null;
    return XtreamLiveStream(
      streamId: id,
      name: readString(j['name']) ?? 'Canal $id',
      number: readInt(j['num']),
      icon: readString(j['stream_icon']),
      epgChannelId: readString(j['epg_channel_id']),
      categoryId: readId(j['category_id']),
      categoryIds: [for (final c in readList(j['category_ids'])) ?readId(c)],
      hasArchive: readBool(j['tv_archive']),
      archiveDays: readInt(j['tv_archive_duration']),
      addedAt: readUnixSeconds(j['added']),
    );
  }
}

class XtreamMovie {
  const XtreamMovie({
    required this.streamId,
    required this.name,
    this.icon,
    this.rating,
    this.containerExtension,
    this.categoryId,
    this.addedAt,
  });

  final String streamId;
  final String name;
  final String? icon;
  final double? rating;

  /// Extensão do arquivo (mp4, mkv...) — necessária para montar a URL do filme.
  final String? containerExtension;
  final String? categoryId;
  final DateTime? addedAt;

  static XtreamMovie? fromJson(Object? raw) {
    final j = readMap(raw);
    final id = readId(j['stream_id']);
    if (id == null) return null;
    return XtreamMovie(
      streamId: id,
      name: readString(j['name']) ?? 'Filme $id',
      icon: readString(j['stream_icon']),
      rating: readDouble(j['rating']),
      containerExtension: readString(j['container_extension']),
      categoryId: readId(j['category_id']),
      addedAt: readUnixSeconds(j['added']),
    );
  }
}

class XtreamMovieDetail {
  const XtreamMovieDetail({
    required this.streamId,
    this.plot,
    this.cast,
    this.director,
    this.genre,
    this.releaseDate,
    this.duration,
    this.backdrops = const [],
    this.containerExtension,
  });

  final String streamId;
  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final Duration? duration;
  final List<String> backdrops;
  final String? containerExtension;

  static XtreamMovieDetail fromJson(String streamId, Map<String, Object?> json) {
    final info = readMap(json['info']);
    final movie = readMap(json['movie_data']);
    return XtreamMovieDetail(
      streamId: streamId,
      plot: readString(info['plot']) ?? readString(info['description']),
      cast: readString(info['cast']) ?? readString(info['actors']),
      director: readString(info['director']),
      genre: readString(info['genre']),
      releaseDate: readString(info['releasedate']) ?? readString(info['release_date']),
      duration: _duration(info),
      backdrops: readStringList(info['backdrop_path']),
      containerExtension: readString(movie['container_extension']),
    );
  }
}

class XtreamSeries {
  const XtreamSeries({
    required this.seriesId,
    required this.name,
    this.cover,
    this.plot,
    this.rating,
    this.categoryId,
    this.lastModified,
  });

  final String seriesId;
  final String name;
  final String? cover;
  final String? plot;
  final double? rating;
  final String? categoryId;
  final DateTime? lastModified;

  static XtreamSeries? fromJson(Object? raw) {
    final j = readMap(raw);
    final id = readId(j['series_id']);
    if (id == null) return null;
    return XtreamSeries(
      seriesId: id,
      name: readString(j['name']) ?? 'Série $id',
      cover: readString(j['cover']),
      plot: readString(j['plot']),
      rating: readDouble(j['rating']),
      categoryId: readId(j['category_id']),
      lastModified: readUnixSeconds(j['last_modified']),
    );
  }
}

class XtreamEpisode {
  const XtreamEpisode({
    required this.id,
    required this.season,
    required this.episodeNumber,
    required this.title,
    this.containerExtension,
    this.plot,
    this.image,
    this.duration,
  });

  final String id;
  final int season;
  final int episodeNumber;
  final String title;
  final String? containerExtension;
  final String? plot;
  final String? image;
  final Duration? duration;
}

class XtreamSeriesDetail {
  const XtreamSeriesDetail({required this.seriesId, this.plot, this.cover, required this.episodesBySeason});

  final String seriesId;
  final String? plot;
  final String? cover;

  /// Temporada -> episódios em ordem.
  final Map<int, List<XtreamEpisode>> episodesBySeason;

  List<int> get seasons => episodesBySeason.keys.toList()..sort();

  static XtreamSeriesDetail fromJson(String seriesId, Map<String, Object?> json) {
    final info = readMap(json['info']);
    final bySeason = <int, List<XtreamEpisode>>{};
    final rawEpisodes = json['episodes'];
    // Formato comum: {"1": [ep, ep], "2": [...]}. Alguns painéis: lista simples [ep, ep].
    final groups = <(int?, List<Object?>)>[];
    if (rawEpisodes is Map) {
      rawEpisodes.forEach((k, v) => groups.add((readInt(k), readList(v))));
    } else {
      groups.add((null, readList(rawEpisodes)));
    }
    for (final (seasonKey, list) in groups) {
      for (final raw in list) {
        final e = readMap(raw);
        final id = readId(e['id']);
        if (id == null) continue;
        final eInfo = readMap(e['info']);
        final season = readInt(e['season']) ?? seasonKey ?? 1;
        final num = readInt(e['episode_num']) ?? (bySeason[season]?.length ?? 0) + 1;
        (bySeason[season] ??= []).add(XtreamEpisode(
          id: id,
          season: season,
          episodeNumber: num,
          title: readString(e['title']) ?? 'Episódio $num',
          containerExtension: readString(e['container_extension']),
          plot: readString(eInfo['plot']),
          image: readString(eInfo['movie_image']),
          duration: _duration(eInfo),
        ));
      }
    }
    for (final l in bySeason.values) {
      l.sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
    }
    return XtreamSeriesDetail(
      seriesId: seriesId,
      plot: readString(info['plot']),
      cover: readString(info['cover']),
      episodesBySeason: bySeason,
    );
  }
}

class XtreamEpgEntry {
  const XtreamEpgEntry({required this.title, this.description, required this.start, required this.end});

  final String title;
  final String? description;
  final DateTime start;
  final DateTime end;

  bool isOnAirAt(DateTime t) => !t.isBefore(start) && t.isBefore(end);
}

Duration? _duration(Map<String, Object?> info) {
  final secs = readInt(info['duration_secs']);
  if (secs != null && secs > 0) return Duration(seconds: secs);
  // "duration": "01:42:10"
  final d = readString(info['duration']);
  if (d != null) {
    final p = d.split(':').map(int.tryParse).toList();
    if (p.length == 3 && !p.contains(null)) {
      return Duration(hours: p[0]!, minutes: p[1]!, seconds: p[2]!);
    }
  }
  return null;
}
