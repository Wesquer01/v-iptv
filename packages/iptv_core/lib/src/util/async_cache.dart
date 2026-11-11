/// Cache genérico em memória para respostas da rede (categorias de filmes, séries, detalhes).
///
/// - Guarda o resultado por [ttl]; pedidos simultâneos da mesma chave viram um só.
/// - ERROS NÃO são guardados: a próxima tentativa vai de novo à rede (o usuário pode "tentar de novo").
/// - Limitado a [maxEntries] (sai o usado há mais tempo) para não crescer em sessões longas.
library;

import 'dart:collection';

class AsyncCache<K, V> {
  AsyncCache({this.ttl = const Duration(minutes: 30), this.maxEntries = 100, DateTime Function()? clock})
      : _now = clock ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _now;

  final LinkedHashMap<K, (V, DateTime)> _data = LinkedHashMap();
  final Map<K, Future<V>> _inFlight = {};

  Future<V> get(K key, Future<V> Function() load) {
    final hit = _data.remove(key);
    if (hit != null && _now().difference(hit.$2) < ttl) {
      _data[key] = hit; // usado agora: vai para o fim da fila
      return Future.value(hit.$1);
    }
    final pending = _inFlight[key];
    if (pending != null) return pending;
    final f = _load(key, load);
    _inFlight[key] = f;
    // Callback em bloco: devolver o valor de remove() (o próprio Future) travaria o whenComplete
    // (mesmo problema encontrado no NowNextService).
    f.whenComplete(() {
      _inFlight.remove(key);
    }).ignore();
    return f;
  }

  Future<V> _load(K key, Future<V> Function() load) async {
    final v = await load();
    _data.remove(key);
    _data[key] = (v, _now());
    while (_data.length > maxEntries) {
      _data.remove(_data.keys.first);
    }
    return v;
  }

  /// Descarta uma chave (ex.: botão "atualizar").
  void invalidate(K key) => _data.remove(key);
  void clear() => _data.clear();
  int get length => _data.length;
}
