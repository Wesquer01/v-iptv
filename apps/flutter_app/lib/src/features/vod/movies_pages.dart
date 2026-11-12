// Filmes: grade de capas de uma categoria -> detalhes -> assistir.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../providers.dart';
import '../../theme.dart';
import '../library/library_widgets.dart';
import '../player/player_widgets.dart' show formatClock;
import 'vod_player_page.dart';
import 'vod_widgets.dart';

class MoviesGridPage extends StatefulWidget {
  const MoviesGridPage({super.key, required this.sourceId, required this.category, required this.catalog});

  final String sourceId;
  final XtreamCategory category;
  final VodCatalog catalog;

  @override
  State<MoviesGridPage> createState() => _MoviesGridPageState();
}

class _MoviesGridPageState extends State<MoviesGridPage> {
  late Future<List<XtreamMovie>> _future = widget.catalog.movies(widget.category.id);
  String _q = '';

  void _reload() {
    widget.catalog.refreshMovies(widget.category.id);
    setState(() => _future = widget.catalog.movies(widget.category.id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.category.name),
          actions: [IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _reload)],
        ),
        body: AsyncView<List<XtreamMovie>>(
          future: _future,
          onRetry: _reload,
          builder: (context, movies) {
            final q = normalizeForSearch(_q);
            final list = q.isEmpty ? movies : [for (final m in movies) if (normalizeForSearch(m.name).contains(q)) m];
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  key: const Key('movie-search'),
                  decoration: InputDecoration(
                    hintText: 'Pesquisar em ${movies.length} filmes',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Nenhum filme encontrado.'))
                    : PosterGrid(
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final m = list[i];
                          return PosterCard(
                            key: ValueKey('movie-${m.streamId}'),
                            title: m.name,
                            imageUrl: m.icon,
                            subtitle: m.rating == null || m.rating == 0 ? null : '★ ${m.rating!.toStringAsFixed(1)}',
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) =>
                                  MovieDetailPage(sourceId: widget.sourceId, movie: m, catalog: widget.catalog),
                            )),
                          );
                        },
                      ),
              ),
            ]);
          },
        ),
      );
}

/// Toca um filme. [resume]: começa de onde parou (se houver posição salva).
Future<void> playMovie(
  BuildContext context, {
  required String sourceId,
  required VodCatalog catalog,
  required XtreamMovie movie,
  bool resume = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final startAt = resume
      ? await container.read(libraryProvider).resumePosition(sourceId, WatchKind.movie, movie.streamId)
      : null;
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => VodPlayerPage(
      initialIndex: 0,
      startAt: startAt,
      items: [
        VodPlayItem(
          title: movie.name,
          item: PlayableItem(
            id: 'movie-${movie.streamId}',
            title: movie.name,
            uri: catalog.client.movieUrl(movie),
            isLive: false,
          ),
          watch: WatchEntry(
            sourceId: sourceId,
            kind: WatchKind.movie,
            itemId: movie.streamId,
            name: movie.name,
            imageUrl: movie.icon,
            extension: movie.containerExtension,
            updatedAt: DateTime.now(),
          ),
        ),
      ],
    ),
  ));
}

class MovieDetailPage extends ConsumerStatefulWidget {
  const MovieDetailPage({super.key, required this.sourceId, required this.movie, required this.catalog});

  final String sourceId;
  final XtreamMovie movie;
  final VodCatalog catalog;

  @override
  ConsumerState<MovieDetailPage> createState() => _MovieDetailPageState();
}

class _MovieDetailPageState extends ConsumerState<MovieDetailPage> {
  late final Future<XtreamMovieDetail> _future = widget.catalog.movieDetail(widget.movie.streamId);

  void _play(XtreamMovieDetail? d, {required bool resume}) {
    final m = widget.movie;
    // A extensão do detalhe é a mais confiável; senão, a da lista; senão mp4.
    final withExt = XtreamMovie(
      streamId: m.streamId,
      name: m.name,
      icon: m.icon,
      containerExtension: d?.containerExtension ?? m.containerExtension,
    );
    playMovie(context, sourceId: widget.sourceId, catalog: widget.catalog, movie: withExt, resume: resume);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.movie;
    final t = Theme.of(context).textTheme;
    final progress = ref.watch(movieProgressProvider((widget.sourceId, m.streamId))).value;
    return Scaffold(
      appBar: AppBar(title: Text(m.name)),
      body: FutureBuilder<XtreamMovieDetail>(
        future: _future,
        builder: (context, snap) {
          final d = snap.data;
          final resumeAt = ref.read(libraryProvider).policy.resumeAt(progress);
          final loading = snap.connectionState != ConnectionState.done;
          final facts = [
            if (d?.releaseDate != null) d!.releaseDate!,
            if (d?.duration != null) _durationText(d!.duration!),
            if (d?.genre != null) d!.genre!,
            if (m.rating != null && m.rating! > 0) '★ ${m.rating!.toStringAsFixed(1)}',
          ];
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 220,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: ClipRRect(borderRadius: BorderRadius.circular(10), child: PosterImage(url: m.icon, decodeWidth: 440)),
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.name, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (facts.isNotEmpty)
                    Text(facts.join('  ·  '), style: const TextStyle(color: AppColors.textSecondary)),
                  const SizedBox(height: 20),
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    if (resumeAt != null)
                      FilledButton.icon(
                        key: const Key('btn-resume'),
                        // Só com esta tela na frente (ver o botão "Continuar" das séries).
                        autofocus: ModalRoute.of(context)?.isCurrent ?? true,
                        onPressed: () => _play(d, resume: true),
                        icon: const Icon(Icons.play_arrow),
                        label: Text('Continuar de ${formatClock(resumeAt)}'),
                        style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                      ),
                    if (resumeAt != null)
                      FilledButton.tonalIcon(
                        key: const Key('btn-watch'),
                        onPressed: () => _play(d, resume: false),
                        icon: const Icon(Icons.replay),
                        label: const Text('Do início'),
                        style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                      )
                    else
                      FilledButton.icon(
                        key: const Key('btn-watch'),
                        autofocus: ModalRoute.of(context)?.isCurrent ?? true,
                        onPressed: () => _play(d, resume: false),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Assistir'),
                        style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
                      ),
                    FavoriteButton(
                      sourceId: widget.sourceId,
                      kind: FavoriteKind.movie,
                      itemId: m.streamId,
                      name: m.name,
                      imageUrl: m.icon,
                    ),
                  ]),
                  const SizedBox(height: 24),
                  if (loading) const LinearProgressIndicator(),
                  if (d?.plot != null) Text(d!.plot!, style: t.bodyLarge?.copyWith(height: 1.5)),
                  if (snap.hasError)
                    const Text('Não foi possível carregar a sinopse (o filme pode ser assistido mesmo assim).',
                        style: TextStyle(color: AppColors.textSecondary)),
                  if (d?.cast != null) ...[
                    const SizedBox(height: 16),
                    Text('Elenco: ${d!.cast}', style: const TextStyle(color: AppColors.textSecondary)),
                  ],
                  if (d?.director != null)
                    Text('Direção: ${d!.director}', style: const TextStyle(color: AppColors.textSecondary)),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}

String _durationText(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? '${h}h ${m}min' : '${m}min';
}
