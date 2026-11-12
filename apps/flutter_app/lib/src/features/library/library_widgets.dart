// Peças da biblioteca pessoal usadas em várias telas: estrela de favorito e
// a faixa "Continuar assistindo".
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../providers.dart';
import '../../theme.dart';
import '../vod/movies_pages.dart';
import '../vod/series_pages.dart';
import '../vod/vod_widgets.dart';

/// Estrela que liga/desliga um favorito.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton({
    super.key,
    required this.sourceId,
    required this.kind,
    required this.itemId,
    required this.name,
    this.imageUrl,
    this.compact = false,
  });

  final String sourceId;
  final FavoriteKind kind;
  final String itemId;
  final String name;
  final String? imageUrl;

  /// Só o ícone (listas); senão, botão com texto (telas de detalhe).
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(favoriteIdsProvider((sourceId, kind))).value?.contains(itemId) ?? false;
    Future<void> toggle() =>
        ref.read(libraryProvider).toggleFavorite(sourceId, kind, itemId, name: name, imageUrl: imageUrl);
    final icon = Icon(on ? Icons.star : Icons.star_border, color: on ? AppColors.warning : null);
    final label = on ? 'Remover dos favoritos' : 'Adicionar aos favoritos';
    if (compact) {
      return IconButton(key: Key('fav-$itemId'), tooltip: label, icon: icon, onPressed: toggle);
    }
    return OutlinedButton.icon(
      key: Key('fav-$itemId'),
      onPressed: toggle,
      icon: icon,
      label: Text(on ? 'Favorito' : 'Favoritar'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(140, 48)),
    );
  }
}

/// Faixa horizontal com filmes ou episódios começados. Some quando não há nada.
class ContinueWatchingRow extends ConsumerWidget {
  const ContinueWatchingRow({super.key, required this.sourceId, required this.catalog, required this.kind});

  final String sourceId;
  final VodCatalog catalog;

  /// movie ou episode.
  final WatchKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(continueWatchingProvider(sourceId)).value ?? const <WatchEntry>[];
    final list = [for (final e in all) if (e.kind == kind) e];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      key: Key('continue-${kind.name}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 16, 6),
          child: Text('Continuar assistindo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        SizedBox(
          height: 250,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: list.length,
            itemBuilder: (context, i) {
              final e = list[i];
              final title = e.kind == WatchKind.episode ? (e.seriesName ?? e.name) : e.name;
              final sub = e.kind == WatchKind.episode
                  ? 'T${e.season ?? '?'} E${e.episodeNumber ?? '?'} · ${_left(e)}'
                  : _left(e);
              return SizedBox(
                width: 130,
                child: Column(children: [
                  Expanded(
                    child: PosterCard(
                      key: ValueKey('cw-${e.kind.name}-${e.itemId}'),
                      title: title,
                      imageUrl: e.imageUrl,
                      subtitle: sub,
                      onTap: () => openWatchEntry(context, e, catalog),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                    child: LinearProgressIndicator(value: e.fraction, minHeight: 3),
                  ),
                ]),
              );
            },
          ),
        ),
        const Divider(height: 20),
      ],
    );
  }

  static String _left(WatchEntry e) {
    final left = e.duration - e.position;
    if (e.duration <= Duration.zero || left <= Duration.zero) return 'começado';
    final m = left.inMinutes;
    return m >= 60 ? 'faltam ${m ~/ 60}h ${m % 60}min' : 'faltam ${m}min';
  }
}

/// Abre um item do histórico: filme -> toca de onde parou; episódio -> tela da série
/// (que mostra o botão "Continuar" e mantém o "próximo episódio" funcionando).
void openWatchEntry(BuildContext context, WatchEntry e, VodCatalog catalog) {
  if (e.kind == WatchKind.movie) {
    final movie = XtreamMovie(streamId: e.itemId, name: e.name, icon: e.imageUrl, containerExtension: e.extension);
    playMovie(context, sourceId: e.sourceId, catalog: catalog, movie: movie, resume: true);
  } else if (e.kind == WatchKind.episode && e.seriesId != null) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SeriesDetailPage(
        sourceId: e.sourceId,
        series: XtreamSeries(seriesId: e.seriesId!, name: e.seriesName ?? e.name, cover: e.imageUrl),
        catalog: catalog,
      ),
    ));
  }
}

/// Item "Favoritos" no topo das listas de categorias de filmes/séries.
class FavoritesTile extends ConsumerWidget {
  const FavoritesTile({super.key, required this.sourceId, required this.kind, required this.onOpen});

  final String sourceId;
  final FavoriteKind kind;
  final void Function(List<FavoriteEntry>) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(favoritesProvider((sourceId, kind))).value ?? const <FavoriteEntry>[];
    return ListTile(
      key: Key('favorites-${kind.name}'),
      leading: const Icon(Icons.star, color: AppColors.warning),
      title: const Text('Favoritos'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${list.length}', style: const TextStyle(color: AppColors.textSecondary)),
        const SizedBox(width: 6),
        const Icon(Icons.chevron_right, color: AppColors.textSecondary),
      ]),
      enabled: list.isNotEmpty,
      onTap: () => onOpen(list),
    );
  }
}

/// Grade com os filmes ou séries favoritos (atualiza sozinha ao desfavoritar).
class FavoritesGridPage extends ConsumerWidget {
  const FavoritesGridPage({super.key, required this.sourceId, required this.kind, required this.catalog});

  final String sourceId;
  final FavoriteKind kind;
  final VodCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(favoritesProvider((sourceId, kind))).value ?? const <FavoriteEntry>[];
    return Scaffold(
      appBar: AppBar(title: Text(kind == FavoriteKind.movie ? 'Filmes favoritos' : 'Séries favoritas')),
      body: list.isEmpty
          ? const Center(child: Text('Nenhum favorito ainda. Use a estrela na tela do título.'))
          : PosterGrid(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final f = list[i];
                return PosterCard(
                  key: ValueKey('favgrid-${f.itemId}'),
                  title: f.name,
                  imageUrl: f.imageUrl,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => kind == FavoriteKind.movie
                        ? MovieDetailPage(
                            sourceId: sourceId,
                            movie: XtreamMovie(streamId: f.itemId, name: f.name, icon: f.imageUrl),
                            catalog: catalog,
                          )
                        : SeriesDetailPage(
                            sourceId: sourceId,
                            series: XtreamSeries(seriesId: f.itemId, name: f.name, cover: f.imageUrl),
                            catalog: catalog,
                          ),
                  )),
                );
              },
            ),
    );
  }
}
