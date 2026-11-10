/// Cliente da API Xtream (`player_api.php`), usado pela maioria dos provedores IPTV.
///
/// - Não depende de plataforma: a rede vem pela [HttpPort].
/// - Filmes e séries por categoria (decisão 0002): nunca baixa o catálogo inteiro sem pedir.
/// - Mensagens de erro em português, sem usuário/senha/URL.
library;

import 'dart:convert';

import '../net/http_port.dart';
import '../util/json_read.dart';
import 'xtream_errors.dart';
import 'xtream_models.dart';

class XtreamClient {
  XtreamClient(this.credentials, this._http, {this.timeout = const Duration(seconds: 30)});

  final XtreamCredentials credentials;
  final HttpPort _http;
  final Duration timeout;

  // ---------------- conta ----------------

  /// Faz login e valida a conta. Lança [XtreamException] se recusada ou inativa.
  Future<XtreamAccount> login() async {
    final json = readMap(await _call(null));
    if (!json.containsKey('user_info')) {
      throw const XtreamException(XtreamErrorKind.invalidResponse,
          'O servidor respondeu, mas não parece ser um servidor Xtream. Confira o endereço.');
    }
    final acc = XtreamAccount.fromJson(json);
    if (!acc.authenticated) {
      throw const XtreamException(XtreamErrorKind.authFailed, 'Usuário ou senha incorretos.');
    }
    if (!acc.isActive) {
      throw XtreamException(XtreamErrorKind.accountInactive,
          'A assinatura não está ativa (status: ${acc.status}). Fale com o seu provedor.');
    }
    return acc;
  }

  // ---------------- categorias ----------------

  Future<List<XtreamCategory>> liveCategories() => _categories('get_live_categories');
  Future<List<XtreamCategory>> movieCategories() => _categories('get_vod_categories');
  Future<List<XtreamCategory>> seriesCategories() => _categories('get_series_categories');

  Future<List<XtreamCategory>> _categories(String action) async => [
        for (final raw in readList(await _call(action))) ?XtreamCategory.fromJson(raw)
      ];

  // ---------------- conteúdo ----------------

  /// Canais ao vivo (todos, ou só de uma categoria). A lista ao vivo costuma ser leve
  /// (teste real: 2.094 canais = 650 KB em 2,5 s).
  Future<List<XtreamLiveStream>> liveStreams({String? categoryId}) async => [
        for (final raw in readList(await _call('get_live_streams', {'category_id': ?categoryId})))
          ?XtreamLiveStream.fromJson(raw)
      ];

  /// Filmes de UMA categoria. (Todos de uma vez: 35 MB / 118 s no teste real — decisão 0002.)
  Future<List<XtreamMovie>> moviesInCategory(String categoryId) async => [
        for (final raw in readList(await _call('get_vod_streams', {'category_id': categoryId})))
          ?XtreamMovie.fromJson(raw)
      ];

  /// Séries de UMA categoria.
  Future<List<XtreamSeries>> seriesInCategory(String categoryId) async => [
        for (final raw in readList(await _call('get_series', {'category_id': categoryId})))
          ?XtreamSeries.fromJson(raw)
      ];

  Future<XtreamMovieDetail> movieDetail(String streamId) async =>
      XtreamMovieDetail.fromJson(streamId, readMap(await _call('get_vod_info', {'vod_id': streamId})));

  Future<XtreamSeriesDetail> seriesDetail(String seriesId) async => XtreamSeriesDetail.fromJson(
      seriesId, readMap(await _call('get_series_info', {'series_id': seriesId})));

  /// Programação atual e próxima de um canal (EPG curto).
  Future<List<XtreamEpgEntry>> shortEpg(String streamId, {int limit = 4}) async {
    final json = readMap(await _call('get_short_epg', {'stream_id': streamId, 'limit': '$limit'}));
    final out = <XtreamEpgEntry>[];
    for (final raw in readList(json['epg_listings'])) {
      final e = readMap(raw);
      final start = readUnixSeconds(e['start_timestamp']);
      final end = readUnixSeconds(e['stop_timestamp']);
      if (start == null || end == null) continue;
      out.add(XtreamEpgEntry(
        title: decodeXtreamText(readString(e['title'])) ?? 'Sem título',
        description: decodeXtreamText(readString(e['description'])),
        start: start,
        end: end,
      ));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  // ---------------- URLs de reprodução ----------------
  // ATENÇÃO: estas URLs CONTÊM usuário e senha (é como o protocolo Xtream funciona).
  // Nunca gravar em log, relatório de erro ou analytics.

  /// [format]: 'ts' ou 'm3u8' (conforme `allowedFormats` da conta).
  Uri liveUrl(String streamId, {String format = 'ts'}) => _mediaUrl('live', '$streamId.$format');

  Uri movieUrl(XtreamMovie m) => _mediaUrl('movie', '${m.streamId}.${m.containerExtension ?? 'mp4'}');

  Uri episodeUrl(XtreamEpisode e) => _mediaUrl('series', '${e.id}.${e.containerExtension ?? 'mp4'}');

  Uri _mediaUrl(String kind, String file) {
    final s = credentials.server;
    return s.replace(pathSegments: [
      ...s.pathSegments.where((p) => p.isNotEmpty),
      kind,
      credentials.username,
      credentials.password,
      file,
    ]);
  }

  // ---------------- chamada à API ----------------

  Future<Object?> _call(String? action, [Map<String, String> params = const {}]) async {
    final s = credentials.server;
    final uri = s.replace(
      pathSegments: [...s.pathSegments.where((p) => p.isNotEmpty), 'player_api.php'],
      queryParameters: {
        'username': credentials.username,
        'password': credentials.password,
        'action': ?action,
        ...params,
      },
    );

    final HttpResponseData r;
    try {
      r = await _http.get(uri, timeout: timeout);
    } on HttpTransportException catch (e) {
      throw XtreamException(XtreamErrorKind.network, switch (e.kind) {
        HttpTransportFailure.timeout => 'O servidor demorou demais para responder.',
        HttpTransportFailure.noConnection => 'Sem conexão com a internet.',
        HttpTransportFailure.dnsFailure => 'Endereço do servidor não encontrado. Confira se foi digitado certo.',
        HttpTransportFailure.tlsFailure => 'Falha na conexão segura (HTTPS) com o servidor.',
        HttpTransportFailure.other => 'Não foi possível conectar ao servidor.',
      });
    }

    final code = r.statusCode;
    if (code == 401 || code == 403) {
      throw XtreamException(XtreamErrorKind.authFailed,
          'Acesso negado pelo servidor. Confira usuário e senha ou se a assinatura está ativa.',
          statusCode: code);
    }
    if (code == 404) {
      throw XtreamException(XtreamErrorKind.notFound,
          'Endereço não encontrado no servidor. Confira o endereço (e a porta, se houver).',
          statusCode: code);
    }
    if ((code >= 520 && code <= 530) || code == 502 || code == 503 || code == 504) {
      throw XtreamException(XtreamErrorKind.serverUnavailable,
          'O servidor do seu provedor não respondeu (erro $code). Tente mais tarde ou fale com o provedor.',
          statusCode: code);
    }
    if (code < 200 || code >= 300) {
      throw XtreamException(XtreamErrorKind.http, 'O servidor respondeu com erro $code.', statusCode: code);
    }

    final body = r.body.trimLeft();
    if (body.isEmpty) {
      // Alguns painéis devolvem corpo vazio para listas vazias.
      return const <Object?>[];
    }
    if (!(body.startsWith('{') || body.startsWith('['))) {
      throw const XtreamException(XtreamErrorKind.invalidResponse,
          'O servidor devolveu uma página em vez dos dados esperados (possível bloqueio ou endereço errado).');
    }
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const XtreamException(XtreamErrorKind.invalidResponse, 'Resposta do servidor corrompida ou incompleta.');
    }
  }
}

/// Textos do EPG Xtream normalmente vêm em Base64. Alguns painéis mandam texto puro.
/// Tenta decodificar; se o resultado não for UTF-8 válido, mantém o texto original.
String? decodeXtreamText(String? s) {
  if (s == null) return null;
  final t = s.trim();
  final looksBase64 = t.length % 4 == 0 && RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(t);
  if (!looksBase64) return t;
  try {
    return utf8.decode(base64.decode(t)).trim();
  } on FormatException {
    return t;
  }
}
