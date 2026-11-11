/// "Agora / Depois" de um canal a partir do EPG curto do Xtream, com cache.
///
/// - Cada canal é consultado no máximo uma vez a cada [ttl] (padrão 10 min), e antes
///   disso só se o programa atual já tiver acabado.
/// - Pedidos simultâneos do mesmo canal viram um só (zapear rápido não dispara vários).
/// - Falhas não quebram nada: o player apenas não mostra a programação.
/// - Cache limitado ([maxEntries]) para não crescer em sessões longas.
library;

import 'dart:collection';

import '../xtream/xtream_models.dart';

class NowNext {
  const NowNext({this.now, this.next});

  final XtreamEpgEntry? now;
  final XtreamEpgEntry? next;

  bool get isEmpty => now == null && next == null;

  /// Progresso do programa atual (0..1) no instante [t]; nulo sem programa atual.
  double? progressAt(DateTime t) {
    final n = now;
    if (n == null) return null;
    final total = n.end.difference(n.start).inMilliseconds;
    if (total <= 0) return null;
    return (t.difference(n.start).inMilliseconds / total).clamp(0.0, 1.0);
  }

  static const empty = NowNext();
}

/// Escolhe o programa no ar em [t] e o seguinte. A lista pode vir fora de ordem.
NowNext pickNowNext(List<XtreamEpgEntry> entries, DateTime t) {
  final sorted = [...entries]..sort((a, b) => a.start.compareTo(b.start));
  XtreamEpgEntry? now;
  XtreamEpgEntry? next;
  for (final e in sorted) {
    if (now == null && e.isOnAirAt(t)) {
      now = e;
    } else if (!e.start.isBefore(t) && (now == null || !e.start.isBefore(now.end))) {
      next = e;
      break;
    }
  }
  return NowNext(now: now, next: next);
}

typedef ShortEpgFetcher = Future<List<XtreamEpgEntry>> Function(String streamId);

class NowNextService {
  NowNextService(
    this._fetch, {
    DateTime Function()? clock,
    this.ttl = const Duration(minutes: 10),
    this.failureBackoff = const Duration(minutes: 2),
    this.maxEntries = 300,
  }) : _now = clock ?? DateTime.now;

  final ShortEpgFetcher _fetch;
  final DateTime Function() _now;
  final Duration ttl;

  /// Depois de uma falha, espera isto antes de tentar o mesmo canal de novo.
  final Duration failureBackoff;
  final int maxEntries;

  // LinkedHashMap mantém a ordem de uso: o mais antigo sai primeiro quando enche.
  final LinkedHashMap<String, _Entry> _cache = LinkedHashMap();
  final Map<String, Future<NowNext>> _inFlight = {};

  /// Programação de agora/depois do canal. Nunca lança erro (falha = vazio).
  Future<NowNext> get(String streamId) {
    final t = _now();
    final c = _cache.remove(streamId);
    if (c != null) {
      _cache[streamId] = c; // marca como usado recentemente
      final fresh = t.difference(c.fetchedAt) < (c.failed ? failureBackoff : ttl);
      final stillValid = c.failed || !_currentEnded(c.entries, t);
      if (fresh && stillValid) return Future.value(c.failed ? NowNext.empty : pickNowNext(c.entries, t));
    }
    // ATENÇÃO: o callback NÃO pode devolver o valor de remove() — ele é o próprio Future em
    // andamento, e o whenComplete esperaria por ele mesmo para sempre (travamento encontrado nos testes).
    return _inFlight[streamId] ??= _load(streamId).whenComplete(() {
      _inFlight.remove(streamId);
    });
  }

  /// Só o que já está no cache (sem rede) — para mostrar algo na hora ao trocar de canal.
  NowNext? peek(String streamId) {
    final c = _cache[streamId];
    if (c == null || c.failed) return null;
    return pickNowNext(c.entries, _now());
  }

  int get cachedCount => _cache.length;

  Future<NowNext> _load(String streamId) async {
    List<XtreamEpgEntry> entries;
    var failed = false;
    try {
      entries = await _fetch(streamId);
    } catch (_) {
      entries = const [];
      failed = true;
    }
    _cache.remove(streamId);
    _cache[streamId] = _Entry(entries, _now(), failed: failed);
    while (_cache.length > maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    return failed ? NowNext.empty : pickNowNext(entries, _now());
  }

  /// Verdadeiro quando TODOS os programas conhecidos já terminaram (a grade em cache acabou).
  /// Num "buraco" da grade (nada no ar, mas há programa mais tarde) NÃO busca de novo,
  /// senão cada consulta durante o buraco viraria um pedido ao servidor.
  bool _currentEnded(List<XtreamEpgEntry> entries, DateTime t) =>
      entries.isNotEmpty && entries.every((e) => !e.end.isAfter(t));
}

class _Entry {
  _Entry(this.entries, this.fetchedAt, {required this.failed});
  final List<XtreamEpgEntry> entries;
  final DateTime fetchedAt;
  final bool failed;
}
