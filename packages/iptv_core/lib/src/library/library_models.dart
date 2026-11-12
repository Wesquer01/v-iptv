// Biblioteca pessoal: favoritos, histórico e "continuar assistindo".
//
// PRIVACIDADE: aqui só entram ids, nomes, capas e posições. NUNCA a URL de reprodução
// (as URLs Xtream contêm usuário e senha). A URL é montada na hora a partir do id.

/// O que pode ser favoritado.
enum FavoriteKind { live, movie, series }

/// O que pode ser assistido (e entrar no histórico).
enum WatchKind { live, movie, episode }

class FavoriteEntry {
  const FavoriteEntry({
    required this.sourceId,
    required this.kind,
    required this.itemId,
    required this.name,
    this.imageUrl,
    required this.addedAt,
  });

  /// Assinatura (SavedSource.id) a que o item pertence.
  final String sourceId;
  final FavoriteKind kind;

  /// stream_id (canal/filme) ou series_id.
  final String itemId;
  final String name;
  final String? imageUrl;
  final DateTime addedAt;

  @override
  String toString() => 'FavoriteEntry($kind $itemId $name)';
}

class WatchEntry {
  const WatchEntry({
    required this.sourceId,
    required this.kind,
    required this.itemId,
    required this.name,
    this.imageUrl,
    this.seriesId,
    this.seriesName,
    this.season,
    this.episodeNumber,
    this.extension,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    required this.updatedAt,
    this.finished = false,
  });

  final String sourceId;
  final WatchKind kind;

  /// stream_id do canal/filme ou id do episódio.
  final String itemId;

  /// Nome do canal/filme, ou título do episódio.
  final String name;
  final String? imageUrl;

  /// Só para episódios.
  final String? seriesId;
  final String? seriesName;
  final int? season;
  final int? episodeNumber;

  /// Extensão do arquivo (filmes/episódios), para montar a URL de novo.
  final String? extension;

  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  /// Assistido até o fim (não aparece em "continuar assistindo").
  final bool finished;

  /// 0..1 (0 se a duração for desconhecida).
  double get fraction {
    final d = duration.inMilliseconds;
    if (d <= 0) return 0;
    return (position.inMilliseconds / d).clamp(0.0, 1.0);
  }

  WatchEntry copyWith({Duration? position, Duration? duration, DateTime? updatedAt, bool? finished}) => WatchEntry(
        sourceId: sourceId,
        kind: kind,
        itemId: itemId,
        name: name,
        imageUrl: imageUrl,
        seriesId: seriesId,
        seriesName: seriesName,
        season: season,
        episodeNumber: episodeNumber,
        extension: extension,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        updatedAt: updatedAt ?? this.updatedAt,
        finished: finished ?? this.finished,
      );

  @override
  String toString() => 'WatchEntry($kind $itemId $name ${position.inSeconds}/${duration.inSeconds}s'
      '${finished ? ' fim' : ''})';
}
