// Testes de tela do fluxo "Adicionar assinatura" -> tela inicial.
// Servidor SIMULADO (sem internet) e cofre em memória.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_app/src/app.dart';
import 'package:iptv_app/src/providers.dart';
import 'package:iptv_core/iptv_core.dart';

class FakeServer implements HttpPort {
  FakeServer({this.login = loginOk, this.status = 200});

  final String login;
  final int status;
  final requests = <Uri>[];

  static const loginOk = '{"user_info":{"auth":1,"status":"Active","exp_date":"4102444800",'
      '"active_cons":"0","max_connections":"2","allowed_output_formats":["m3u8","ts"]},'
      '"server_info":{"timezone":"America/Sao_Paulo"}}';

  @override
  Future<HttpResponseData> get(Uri uri, {Duration timeout = const Duration(seconds: 30)}) async {
    requests.add(uri);
    if (status != 200) return HttpResponseData(statusCode: status, body: '<html>erro</html>');
    final body = switch (uri.queryParameters['action']) {
      null => login,
      'get_live_categories' =>
        '[{"category_id":"1","category_name":"Infantil"},{"category_id":"2","category_name":"Esportes"}]',
      'get_live_streams' => '[{"stream_id":1,"name":"A","category_id":"1"},'
          '{"stream_id":2,"name":"B","category_id":"1"},{"stream_id":3,"name":"C","category_id":"2"}]',
      'get_short_epg' => _epg(uri.queryParameters['stream_id']),
      'get_vod_categories' => '[{"category_id":"10","category_name":"Ação"},{"category_id":"11","category_name":"Comédia"}]',
      'get_vod_streams' => uri.queryParameters['category_id'] == '10'
          ? '[{"stream_id":"55","name":"Filme Um","rating":"7.5","container_extension":"mkv"},'
              '{"stream_id":"56","name":"Filme Dois","container_extension":"mp4"}]'
          : '[]',
      'get_vod_info' => '{"info":{"plot":"Sinopse do filme.","duration":"01:42:10","genre":"Ação",'
          '"releasedate":"2020-01-01"},"movie_data":{"container_extension":"mkv"}}',
      'get_series_categories' => '[{"category_id":"20","category_name":"Drama"}]',
      'get_series' => '[{"series_id":"300","name":"Série X","plot":"Sobre a série."}]',
      'get_series_info' => '{"info":{"plot":"Sobre a série."},"episodes":{'
          '"1":[{"id":"801","episode_num":1,"title":"Piloto","container_extension":"mp4"},'
          '{"id":"802","episode_num":2,"title":"Segundo","container_extension":"mp4"}],'
          '"2":[{"id":"901","episode_num":1,"title":"Volta","container_extension":"mkv"}]}}',
      _ => '[]',
    };
    return HttpResponseData(statusCode: 200, body: body);
  }

  /// EPG curto em Base64, com o programa atual começando 30 min atrás (relativo ao relógio real).
  static String _epg(String? id) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    String b64(String s) => base64.encode(utf8.encode(s));
    return '{"epg_listings":['
        '{"title":"${b64('Programa atual do $id')}","start_timestamp":"${now - 1800}","stop_timestamp":"${now + 1800}"},'
        '{"title":"${b64('Próximo do $id')}","start_timestamp":"${now + 1800}","stop_timestamp":"${now + 5400}"}]}';
  }
}

Future<InMemorySecretStore> pumpApp(WidgetTester tester, FakeServer server, {InMemorySecretStore? store}) async {
  final s = store ?? InMemorySecretStore();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      httpPortProvider.overrideWithValue(server),
      secretStoreProvider.overrideWithValue(s),
    ],
    child: const IptvApp(),
  ));
  await tester.pumpAndSettle();
  return s;
}

Future<void> fill(WidgetTester tester, {String server = 'iptv.example.invalid', String user = 'ana', String pass = 'segredo'}) async {
  await tester.enterText(find.byKey(const Key('field-server')), server);
  await tester.enterText(find.byKey(const Key('field-user')), user);
  await tester.enterText(find.byKey(const Key('field-pass')), pass);
  // Janela de teste pequena (800x600): rola até o botão, como a pessoa faria.
  await tester.ensureVisible(find.byKey(const Key('btn-connect')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sem assinatura salva: mostra a tela de boas-vindas com o formulário', (tester) async {
    await pumpApp(tester, FakeServer());
    expect(find.text('Bem-vindo ao V iptv'), findsOneWidget);
    expect(find.byKey(const Key('btn-connect')), findsOneWidget);
  });

  testWidgets('campos vazios: mostra avisos e não chama o servidor', (tester) async {
    final server = FakeServer();
    await pumpApp(tester, server);
    await tester.ensureVisible(find.byKey(const Key('btn-connect')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-connect')));
    await tester.pumpAndSettle();
    expect(find.text('Informe o endereço do servidor.'), findsOneWidget);
    expect(find.text('Informe o usuário.'), findsOneWidget);
    expect(find.text('Informe a senha.'), findsOneWidget);
    expect(server.requests, isEmpty);
  });

  testWidgets('senha fica escondida e pode ser mostrada', (tester) async {
    await pumpApp(tester, FakeServer());
    EditableText pass() => tester.widget<EditableText>(
        find.descendant(of: find.byKey(const Key('field-pass')), matching: find.byType(EditableText)));
    expect(pass().obscureText, isTrue);
    await tester.tap(find.byTooltip('Mostrar senha'));
    await tester.pump();
    expect(pass().obscureText, isFalse);
  });

  testWidgets('login certo: salva no cofre e mostra conta e categorias com contagem', (tester) async {
    final server = FakeServer();
    final store = await pumpApp(tester, server);
    await fill(tester);
    await tester.tap(find.byKey(const Key('btn-connect')));
    await tester.pumpAndSettle();

    // Tela inicial
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // total de canais
    expect(find.text('Infantil'), findsOneWidget);
    expect(find.text('2 canais'), findsOneWidget);
    expect(find.text('1 canais'), findsOneWidget);
    expect(find.text('0 de 2 em uso'), findsOneWidget);

    // Cofre: senha em registro próprio, fora da lista
    final contents = store.debugContents;
    expect(contents.values.where((v) => v == 'segredo'), hasLength(1));
    expect(contents[SourcesRepository.indexKey], isNot(contains('segredo')));
  });

  testWidgets('senha errada: mensagem em português e nada é salvo', (tester) async {
    final store = await pumpApp(tester, FakeServer(login: '{"user_info":{"auth":0}}'));
    await fill(tester);
    await tester.tap(find.byKey(const Key('btn-connect')));
    await tester.pumpAndSettle();
    expect(find.text('Usuário ou senha incorretos.'), findsOneWidget);
    expect(store.debugContents, isEmpty);
    expect(find.text('Bem-vindo ao V iptv'), findsOneWidget); // continua no formulário
  });

  testWidgets('servidor fora do ar (522): explica que é o provedor e não mostra a senha', (tester) async {
    await pumpApp(tester, FakeServer(status: 522));
    await fill(tester, pass: 'senhaQueNaoPodeAparecer');
    await tester.tap(find.byKey(const Key('btn-connect')));
    await tester.pumpAndSettle();
    final box = find.byKey(const Key('error-box'));
    expect(box, findsOneWidget);
    expect(find.descendant(of: box, matching: find.textContaining('provedor')), findsOneWidget);
    // A senha só pode existir DENTRO do próprio campo de senha, e escondida.
    // (O localizador de texto também enxerga campos de digitação; por isso a checagem é dupla.)
    final matches = find.textContaining('senhaQueNaoPodeAparecer').evaluate().toList();
    expect(matches, hasLength(1));
    final w = matches.single.widget;
    expect(w, isA<EditableText>());
    expect((w as EditableText).obscureText, isTrue);
    expect(find.descendant(of: find.byKey(const Key('field-pass')), matching: find.byWidget(w)), findsOneWidget);
  });

  testWidgets('com assinatura já salva: abre direto na tela inicial', (tester) async {
    final store = InMemorySecretStore();
    await SourcesRepository(store).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'x'),
        name: 'TV da sala');
    await pumpApp(tester, FakeServer(), store: store);
    expect(find.text('TV da sala'), findsOneWidget);
    expect(find.text('Esportes'), findsOneWidget);
  });

  testWidgets('remover assinatura pede confirmação e volta para o formulário', (tester) async {
    final store = InMemorySecretStore();
    await SourcesRepository(store).saveXtream(
        XtreamCredentials(server: 'iptv.example.invalid', username: 'ana', password: 'x'));
    await pumpApp(tester, FakeServer(), store: store);
    await tester.tap(find.byTooltip('Remover assinatura'));
    await tester.pumpAndSettle();
    expect(find.text('Remover assinatura?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remover'));
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo ao V iptv'), findsOneWidget);
    expect(store.debugContents.values.where((v) => v == 'x'), isEmpty);
  });
}
