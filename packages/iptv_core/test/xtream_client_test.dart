import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

import 'support/fake_http.dart';

// Dados SINTÉTICOS no formato da API Xtream (nenhum dado real de assinatura).
const _user = 'usuario.teste';
const _pass = 'S3nh@/Secreta 1';

XtreamCredentials creds([String server = 'http://iptv.example.invalid:8080/']) =>
    XtreamCredentials(server: server, username: _user, password: _pass);

// Login com tipos "bagunçados", como em painéis reais: números como texto.
const loginOk = '''
{"user_info":{"username":"usuario.teste","auth":1,"status":"Active","exp_date":"1794528000",
 "is_trial":"0","active_cons":"0","created_at":"1700000000","max_connections":"2",
 "allowed_output_formats":["m3u8","ts","rtmp"]},
 "server_info":{"url":"iptv.example.invalid","port":"8080","https_port":"443",
 "server_protocol":"http","timezone":"America/Sao_Paulo","timestamp_now":1762800000}}
''';

void main() {
  group('endereço do servidor', () {
    test('normaliza o que o usuário costuma digitar', () {
      String n(String s) => normalizeXtreamServer(s).toString();
      expect(n('iptv.example.invalid'), 'http://iptv.example.invalid');
      expect(n('iptv.example.invalid:8080/'), 'http://iptv.example.invalid:8080');
      expect(n('HTTPS://iptv.example.invalid'), 'https://iptv.example.invalid');
      // porta 80 é a padrão do http: o Dart a omite (mesmo endereço)
      expect(n('http://iptv.example.invalid:80/player_api.php?username=a&password=b'),
          'http://iptv.example.invalid');
      expect(n('http://iptv.example.invalid:25461/player_api.php'), 'http://iptv.example.invalid:25461');
      expect(n('http://iptv.example.invalid/get.php?username=a&password=b&type=m3u_plus'),
          'http://iptv.example.invalid');
      expect(n('http://iptv.example.invalid/painel/'), 'http://iptv.example.invalid/painel');
    });

    test('credenciais nunca mostram a senha em texto', () {
      final s = creds().toString();
      expect(s, isNot(contains(_pass)));
      expect(s, contains('***'));
    });
  });

  group('login', () {
    test('conta ativa: lê campos mesmo com números em texto', () async {
      final http = FakeHttp.byAction({'': loginOk});
      final acc = await XtreamClient(creds(), http).login();
      expect(acc.authenticated, isTrue);
      expect(acc.isActive, isTrue);
      expect(acc.maxConnections, 2);
      expect(acc.activeConnections, 0);
      expect(acc.isTrial, isFalse);
      expect(acc.allowedFormats, ['m3u8', 'ts', 'rtmp']);
      expect(acc.serverTimezone, 'America/Sao_Paulo');
      expect(acc.expiresAt, DateTime.utc(2026, 11, 13));
      // URL do login: player_api.php, credenciais codificadas, sem "action"
      final u = http.requests.single;
      expect(u.path, '/player_api.php');
      expect(u.port, 8080);
      expect(u.queryParameters['username'], _user);
      expect(u.queryParameters['password'], _pass);
      expect(u.queryParameters.containsKey('action'), isFalse);
    });

    test('usuário/senha recusados (auth=0)', () async {
      final http = FakeHttp.byAction({'': '{"user_info":{"auth":0}}'});
      await expectLater(XtreamClient(creds(), http).login(),
          throwsA(isA<XtreamException>().having((e) => e.kind, 'kind', XtreamErrorKind.authFailed)));
    });

    test('conta vencida', () async {
      final http = FakeHttp.byAction({'': '{"user_info":{"auth":1,"status":"Expired"}}'});
      await expectLater(
          XtreamClient(creds(), http).login(),
          throwsA(isA<XtreamException>()
              .having((e) => e.kind, 'kind', XtreamErrorKind.accountInactive)
              .having((e) => e.message, 'mensagem', contains('Expired'))));
    });

    test('JSON que não é Xtream', () async {
      final http = FakeHttp.byAction({'': '{"ok":true}'});
      await expectLater(XtreamClient(creds(), http).login(),
          throwsA(isA<XtreamException>().having((e) => e.kind, 'kind', XtreamErrorKind.invalidResponse)));
    });
  });

  group('erros de servidor e rede (mensagens sem dados sigilosos)', () {
    Future<XtreamException> erro(HttpPort http) async {
      try {
        await XtreamClient(creds(), http).login();
      } on XtreamException catch (e) {
        return e;
      }
      fail('deveria ter lançado XtreamException');
    }

    final casos = <String, (HttpPort, XtreamErrorKind)>{
      'Cloudflare 522 (visto no teste real)': (
        FakeHttp((_) => const HttpResponseData(statusCode: 522, body: '<html>error code: 522</html>')),
        XtreamErrorKind.serverUnavailable
      ),
      '503': (FakeHttp((_) => const HttpResponseData(statusCode: 503, body: '')), XtreamErrorKind.serverUnavailable),
      '401': (FakeHttp((_) => const HttpResponseData(statusCode: 401, body: '')), XtreamErrorKind.authFailed),
      '404': (FakeHttp((_) => const HttpResponseData(statusCode: 404, body: '')), XtreamErrorKind.notFound),
      '500': (FakeHttp((_) => const HttpResponseData(statusCode: 500, body: '')), XtreamErrorKind.http),
      'página HTML com status 200': (
        FakeHttp((_) => FakeHttp.ok('<!DOCTYPE html><html>Access denied</html>')),
        XtreamErrorKind.invalidResponse
      ),
      'JSON cortado': (FakeHttp((_) => FakeHttp.ok('{"user_info":{"auth":')), XtreamErrorKind.invalidResponse),
      'tempo esgotado': (ThrowingHttp(HttpTransportFailure.timeout), XtreamErrorKind.network),
      'sem internet': (ThrowingHttp(HttpTransportFailure.noConnection), XtreamErrorKind.network),
      'DNS': (ThrowingHttp(HttpTransportFailure.dnsFailure), XtreamErrorKind.network),
    };

    casos.forEach((nome, c) {
      test(nome, () async {
        final e = await erro(c.$1);
        expect(e.kind, c.$2);
        expect(e.message, isNotEmpty);
        for (final segredo in [_pass, _user, 'iptv.example.invalid', 'password=']) {
          expect(e.message, isNot(contains(segredo)), reason: 'mensagem vazou "$segredo"');
          expect(e.toString(), isNot(contains(segredo)), reason: 'toString vazou "$segredo"');
        }
      });
    });

    test('522 explica que o problema é do provedor', () async {
      final e = await erro(casos['Cloudflare 522 (visto no teste real)']!.$1);
      expect(e.statusCode, 522);
      expect(e.message, contains('provedor'));
    });
  });

  group('categorias e canais ao vivo', () {
    test('categorias: ids número/texto, sem id é ignorada, parent_id 0 vira nulo', () async {
      final http = FakeHttp.byAction({
        'get_live_categories':
            '[{"category_id":"1","category_name":"🧸 24 Horas • Infantil","parent_id":0},'
                '{"category_id":2,"category_name":"Esportes","parent_id":"1"},'
                '{"category_name":"Sem id"}]'
      });
      final cats = await XtreamClient(creds(), http).liveCategories();
      expect(cats.map((c) => c.id), ['1', '2']);
      expect(cats.first.name, '🧸 24 Horas • Infantil');
      expect(cats.first.parentId, isNull);
      expect(cats.last.parentId, '1');
    });

    test('canais ao vivo com tipos variados e filtro de categoria na URL', () async {
      final http = FakeHttp.byAction({
        'get_live_streams': '[{"num":1,"name":"Canal Um HD","stream_type":"live","stream_id":1798,'
            '"stream_icon":"http://img.example.invalid/1.png","epg_channel_id":"canal1.br","added":"1700000000",'
            '"category_id":"1","category_ids":[1,5],"tv_archive":"1","tv_archive_duration":"3"},'
            '{"num":"2","name":"","stream_id":"2983","stream_icon":"","epg_channel_id":null,'
            '"category_id":1,"tv_archive":0}]'
      });
      final client = XtreamClient(creds(), http);
      final live = await client.liveStreams(categoryId: '1');
      expect(http.requests.single.queryParameters['category_id'], '1');
      expect(live, hasLength(2));
      expect(live[0].streamId, '1798');
      expect(live[0].categoryIds, ['1', '5']);
      expect(live[0].hasArchive, isTrue);
      expect(live[0].archiveDays, 3);
      expect(live[1].streamId, '2983');
      expect(live[1].name, 'Canal 2983'); // nome vazio -> nome padrão
      expect(live[1].icon, isNull); // "" -> nulo
      expect(live[1].number, 2);
    });

    test('sem filtro: não envia category_id', () async {
      final http = FakeHttp.byAction({'get_live_streams': '[]'});
      await XtreamClient(creds(), http).liveStreams();
      expect(http.requests.single.queryParameters.containsKey('category_id'), isFalse);
    });

    test('corpo vazio vira lista vazia (alguns painéis fazem isso)', () async {
      final http = FakeHttp.byAction({'get_live_categories': ''});
      expect(await XtreamClient(creds(), http).liveCategories(), isEmpty);
    });
  });

  group('filmes e séries', () {
    test('filmes sempre por categoria (decisão 0002) e URL com a extensão certa', () async {
      final http = FakeHttp.byAction({
        'get_vod_streams': '[{"stream_id":"55","name":"Filme Teste (2020)","rating":"7.5",'
            '"container_extension":"mkv","category_id":"10","stream_icon":"http://img.example.invalid/p.jpg"}]'
      });
      final client = XtreamClient(creds(), http);
      final movies = await client.moviesInCategory('10');
      expect(http.requests.single.queryParameters['category_id'], '10');
      expect(movies.single.rating, 7.5);
      expect(client.movieUrl(movies.single).pathSegments, ['movie', _user, _pass, '55.mkv']);
    });

    test('detalhe do filme: duração em texto ou em segundos', () async {
      final http = FakeHttp.byAction({
        'get_vod_info': '{"info":{"plot":"Sinopse.","duration":"01:42:10","genre":"Drama",'
            '"backdrop_path":["http://img.example.invalid/b.jpg"]},"movie_data":{"container_extension":"mp4"}}'
      });
      final d = await XtreamClient(creds(), http).movieDetail('55');
      expect(d.duration, const Duration(hours: 1, minutes: 42, seconds: 10));
      expect(d.plot, 'Sinopse.');
      expect(d.backdrops, hasLength(1));
      expect(d.containerExtension, 'mp4');
    });

    test('detalhe de "info" vindo como lista vazia não quebra', () async {
      final http = FakeHttp.byAction({'get_vod_info': '{"info":[],"movie_data":[]}'});
      final d = await XtreamClient(creds(), http).movieDetail('1');
      expect(d.plot, isNull);
    });

    test('série: episódios por temporada (formato mapa), ordenados', () async {
      final http = FakeHttp.byAction({
        'get_series_info': '{"info":{"plot":"Sobre a série"},"episodes":{'
            '"2":[{"id":"902","episode_num":"1","title":"T2E1","container_extension":"mp4","season":2}],'
            '"1":[{"id":"802","episode_num":2,"title":"T1E2","container_extension":"mkv","info":{"duration_secs":"1500"}},'
            '{"id":"801","episode_num":1,"title":"T1E1","container_extension":"mkv"}]}}'
      });
      final client = XtreamClient(creds(), http);
      final s = await client.seriesDetail('300');
      expect(s.seasons, [1, 2]);
      expect(s.episodesBySeason[1]!.map((e) => e.title), ['T1E1', 'T1E2']);
      expect(s.episodesBySeason[1]![1].duration, const Duration(minutes: 25));
      expect(client.episodeUrl(s.episodesBySeason[1]!.first).pathSegments, ['series', _user, _pass, '801.mkv']);
    });

    test('série: episódios em lista simples (outro formato de painel)', () async {
      final http = FakeHttp.byAction({
        'get_series_info': '{"info":{},"episodes":[{"id":"1","season":"3","episode_num":"1","title":"A"}]}'
      });
      final s = await XtreamClient(creds(), http).seriesDetail('9');
      expect(s.seasons, [3]);
    });

    test('séries por categoria', () async {
      final http = FakeHttp.byAction({
        'get_series': '[{"series_id":300,"name":"Série X","cover":"http://img.example.invalid/c.jpg",'
            '"rating":"8,1","category_id":"7","last_modified":"1700000000"}]'
      });
      final s = await XtreamClient(creds(), http).seriesInCategory('7');
      expect(s.single.seriesId, '300');
      expect(s.single.rating, 8.1); // vírgula decimal tolerada
    });
  });

  group('EPG curto', () {
    test('decodifica Base64, aceita texto puro e ordena por horário', () async {
      // "Jornal da Manhã" e "Notícias às 8h" em Base64 (UTF-8)
      final http = FakeHttp.byAction({
        'get_short_epg': '{"epg_listings":['
            '{"title":"Tm90w61jaWFzIMOgcyA4aA==","description":"","start_timestamp":"1762797600","stop_timestamp":"1762801200"},'
            '{"title":"Sm9ybmFsIGRhIE1hbmjDow==","description":"QW8gdml2bw==","start_timestamp":"1762794000","stop_timestamp":"1762797600"},'
            '{"title":"Texto puro, sem base64","start_timestamp":"1762801200","stop_timestamp":"1762804800"},'
            '{"title":"sem horário"}]}'
      });
      final epg = await XtreamClient(creds(), http).shortEpg('1798');
      expect(http.requests.single.queryParameters['stream_id'], '1798');
      expect(epg.map((e) => e.title), ['Jornal da Manhã', 'Notícias às 8h', 'Texto puro, sem base64']);
      expect(epg.first.description, 'Ao vivo');
      expect(epg.first.isOnAirAt(DateTime.utc(2025, 11, 10, 17, 30)), isTrue);
    });

    test('palavra curta que "parece" Base64 não vira lixo', () {
      expect(decodeXtreamText('News'), 'News');
      expect(decodeXtreamText('Jogo'), 'Jogo');
      expect(decodeXtreamText(null), isNull);
    });
  });

  group('URLs de reprodução', () {
    test('ao vivo em TS e HLS, com senha com caracteres especiais codificada', () {
      final c = XtreamClient(creds(), FakeHttp.byAction({}));
      final ts = c.liveUrl('1798');
      expect(ts.host, 'iptv.example.invalid');
      expect(ts.port, 8080);
      // Ao ler a URL de volta, a senha aparece intacta e a "/" dela NÃO virou uma pasta a mais.
      expect(ts.pathSegments, ['live', _user, _pass, '1798.ts']);
      expect(ts.toString(), contains('%2F')); // "/" da senha codificada
      expect(ts.toString(), contains('%20')); // espaço codificado
      expect(c.liveUrl('1798', format: 'm3u8').path, endsWith('/1798.m3u8'));
    });

    test('mantém prefixo de caminho do servidor', () {
      final c = XtreamClient(creds('http://iptv.example.invalid/painel'), FakeHttp.byAction({}));
      expect(c.liveUrl('1').path, startsWith('/painel/live/'));
    });
  });
}
