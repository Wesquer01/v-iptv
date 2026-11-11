import 'dart:convert';

import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemorySecretStore store;
  late SourcesRepository repo;
  var n = 0;

  setUp(() {
    store = InMemorySecretStore();
    n = 0;
    repo = SourcesRepository(store, idGenerator: () => 'id${++n}', clock: () => DateTime.utc(2026, 11, 10));
  });

  XtreamCredentials c({String user = 'ana', String pass = 'segredo1', String server = 'exemplo.invalid:8080'}) =>
      XtreamCredentials(server: server, username: user, password: pass);

  test('começa vazio', () async {
    expect(await repo.list(), isEmpty);
  });

  test('salva, lista e recupera credenciais', () async {
    final s = await repo.saveXtream(c(), name: 'Minha TV');
    expect(s.name, 'Minha TV');
    expect(s.server, 'http://exemplo.invalid:8080');
    final all = await repo.list();
    expect(all.single.id, 'id1');
    final cred = await repo.credentialsFor(all.single);
    expect(cred!.password, 'segredo1');
    expect(cred.username, 'ana');
  });

  test('a senha NÃO fica no registro da lista, só em registro próprio', () async {
    await repo.saveXtream(c(pass: 'SenhaMuitoSecreta'));
    expect(store.debugContents[SourcesRepository.indexKey], isNot(contains('SenhaMuitoSecreta')));
    expect(store.debugContents[SourcesRepository.passwordKey('id1')], 'SenhaMuitoSecreta');
  });

  test('nome vazio usa o endereço do servidor', () async {
    final s = await repo.saveXtream(c(), name: '  ');
    expect(s.name, 'exemplo.invalid');
  });

  test('mesmo servidor e usuário: atualiza em vez de duplicar', () async {
    await repo.saveXtream(c(pass: 'antiga'), name: 'A');
    await repo.saveXtream(c(pass: 'nova', server: 'http://exemplo.invalid:8080/'), name: 'B');
    final all = await repo.list();
    expect(all, hasLength(1));
    expect(all.single.name, 'B');
    expect((await repo.credentialsFor(all.single))!.password, 'nova');
  });

  test('usuários diferentes no mesmo servidor são fontes diferentes', () async {
    await repo.saveXtream(c(user: 'ana'));
    await repo.saveXtream(c(user: 'bia'));
    expect((await repo.list()).map((s) => s.username), ['ana', 'bia']);
  });

  test('remover apaga a fonte e a senha', () async {
    await repo.saveXtream(c());
    await repo.remove('id1');
    expect(await repo.list(), isEmpty);
    expect(store.debugContents.containsKey(SourcesRepository.passwordKey('id1')), isFalse);
  });

  test('registro corrompido não derruba o app', () async {
    await store.write(SourcesRepository.indexKey, '{isso não é json');
    expect(await repo.list(), isEmpty);
  });

  test('item inválido no registro é ignorado', () async {
    await store.write(SourcesRepository.indexKey,
        jsonEncode([{'id': 'x'}, {'id': 'y', 'server': 'http://a.invalid', 'username': 'u'}]));
    expect((await repo.list()).single.id, 'y');
  });

  test('toString da fonte não mostra usuário nem senha', () async {
    final s = await repo.saveXtream(c(user: 'usuarioSecreto'));
    expect(s.toString(), isNot(contains('usuarioSecreto')));
  });
}
