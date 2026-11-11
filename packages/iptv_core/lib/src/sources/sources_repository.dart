/// Assinaturas (fontes) salvas pelo usuário.
///
/// Por enquanto tudo fica no [SecretStore] (cofre do sistema): a lista de fontes num
/// registro, e a SENHA de cada fonte num registro separado. Quando o banco local
/// (SQLite) existir, os dados não sigilosos irão para ele; a senha continua no cofre.
library;

import 'dart:convert';

import '../storage/secret_store.dart';
import '../util/json_read.dart';
import '../xtream/xtream_models.dart';

enum SourceKind { xtream }

class SavedSource {
  const SavedSource({
    required this.id,
    required this.name,
    required this.kind,
    required this.server,
    required this.username,
    required this.createdAt,
  });

  final String id;
  final String name;
  final SourceKind kind;

  /// Endereço normalizado (ex.: http://exemplo.com:8080).
  final String server;
  final String username;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'server': server,
        'username': username,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  static SavedSource? fromJson(Object? raw) {
    final j = readMap(raw);
    final id = readString(j['id']);
    final server = readString(j['server']);
    final user = readString(j['username']);
    if (id == null || server == null || user == null) return null;
    return SavedSource(
      id: id,
      name: readString(j['name']) ?? Uri.tryParse(server)?.host ?? 'Assinatura',
      kind: SourceKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => SourceKind.xtream),
      server: server,
      username: user,
      createdAt: DateTime.tryParse(readString(j['createdAt']) ?? '') ?? DateTime.now().toUtc(),
    );
  }

  /// Nunca mostra a senha (ela nem está aqui).
  @override
  String toString() => 'SavedSource($name, ${Uri.tryParse(server)?.host})';
}

class SourcesRepository {
  SourcesRepository(this._store, {String Function()? idGenerator, DateTime Function()? clock})
      : _newId = idGenerator ?? _defaultId,
        _now = clock ?? DateTime.now;

  final SecretStore _store;
  final String Function() _newId;
  final DateTime Function() _now;

  static const indexKey = 'sources.index.v1';
  static String passwordKey(String id) => 'sources.$id.password';

  Future<List<SavedSource>> list() async {
    final raw = await _store.read(indexKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [for (final e in readList(jsonDecode(raw))) ?SavedSource.fromJson(e)];
    } on FormatException {
      // Registro corrompido: não derruba o app; o usuário pode adicionar de novo.
      return const [];
    }
  }

  /// Salva uma assinatura Xtream. Se já existir uma com o mesmo servidor e usuário,
  /// atualiza (nome e senha) em vez de duplicar.
  Future<SavedSource> saveXtream(XtreamCredentials c, {String? name}) async {
    final all = [...await list()];
    final server = c.server.toString();
    final i = all.indexWhere((s) => s.server == server && s.username == c.username);
    final displayName = (name == null || name.trim().isEmpty) ? c.server.host : name.trim();
    final source = SavedSource(
      id: i >= 0 ? all[i].id : _newId(),
      name: displayName,
      kind: SourceKind.xtream,
      server: server,
      username: c.username,
      createdAt: i >= 0 ? all[i].createdAt : _now().toUtc(),
    );
    if (i >= 0) {
      all[i] = source;
    } else {
      all.add(source);
    }
    // Senha primeiro: se falhar no meio, não fica uma fonte "sem senha" na lista.
    await _store.write(passwordKey(source.id), c.password);
    await _store.write(indexKey, jsonEncode([for (final s in all) s.toJson()]));
    return source;
  }

  Future<XtreamCredentials?> credentialsFor(SavedSource s) async {
    final pass = await _store.read(passwordKey(s.id));
    if (pass == null) return null;
    return XtreamCredentials(server: s.server, username: s.username, password: pass);
  }

  Future<void> remove(String id) async {
    final all = (await list()).where((s) => s.id != id).toList();
    await _store.write(indexKey, jsonEncode([for (final s in all) s.toJson()]));
    await _store.delete(passwordKey(id));
  }
}

int _seq = 0;
// Microssegundos desde 1970 (~1,7e15) ficam abaixo de 2^53: seguro também em JavaScript.
String _defaultId() => '${DateTime.now().microsecondsSinceEpoch}${(_seq++ % 1000).toString().padLeft(3, '0')}';
