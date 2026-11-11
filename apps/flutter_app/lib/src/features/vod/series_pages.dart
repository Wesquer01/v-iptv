// Séries: grade de capas de uma categoria -> temporadas e episódios -> assistir.
import 'package:flutter/material.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../theme.dart';
import 'vod_player_page.dart';
import 'vod_widgets.dart';

class SeriesGridPage extends StatefulWidget {
  const SeriesGridPage({super.key, required this.category, required this.catalog});

  final XtreamCategory category;
  final VodCatalog catalog;

  @override
  State<SeriesGridPage> createState() => _SeriesGridPageState();
}

class _SeriesGridPageState extends State<SeriesGridPage> {
  late Future<List<XtreamSeries>> _future = widget.catalog.series(widget.category.id);
  String _q = '';

  void _reload() {
    widget.catalog.refreshSeries(widget.category.id);
    setState(() => _future = widget.catalog.series(widget.category.id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.category.name),
          actions: [IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _reload)],
        ),
        body: AsyncView<List<XtreamSeries>>(
          future: _future,
          onRetry: _reload,
          builder: (context, all) {
            final q = normalizeForSearch(_q);
            final list = q.isEmpty ? all : [for (final s in all) if (normalizeForSearch(s.name).contains(q)) s];
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Pesquisar em ${all.length} séries',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const Center(child: Text('Nenhuma série encontrada.'))
                    : PosterGrid(
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final s = list[i];
                          return PosterCard(
                            key: ValueKey('series-${s.seriesId}'),
                            title: s.name,
                            imageUrl: s.cover,
                            subtitle: s.rating == null || s.rating == 0 ? null : '★ ${s.rating!.toStringAsFixed(1)}',
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SeriesDetailPage(series: s, catalog: widget.catalog),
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

class SeriesDetailPage extends StatefulWidget {
  const SeriesDetailPage({super.key, required this.series, required this.catalog});

  final XtreamSeries series;
  final VodCatalog catalog;

  @override
  State<SeriesDetailPage> createState() => _SeriesDetailPageState();
}

class _SeriesDetailPageState extends State<SeriesDetailPage> {
  late Future<XtreamSeriesDetail> _future = widget.catalog.seriesDetail(widget.series.seriesId);
  int? _season;

  void _playEpisode(List<XtreamEpisode> episodes, int index) {
    final client = widget.catalog.client;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VodPlayerPage(
        initialIndex: index,
        items: [
          for (final e in episodes)
            VodPlayItem(
              title: '${widget.series.name} — T${e.season} E${e.episodeNumber}',
              subtitle: e.title,
              item: PlayableItem(id: 'episode-${e.id}', title: e.title, uri: client.episodeUrl(e), isLive: false),
            ),
        ],
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    return Scaffold(
      appBar: AppBar(title: Text(s.name)),
      body: AsyncView<XtreamSeriesDetail>(
        future: _future,
        onRetry: () => setState(() => _future = widget.catalog.seriesDetail(s.seriesId)),
        builder: (context, d) {
          if (d.seasons.isEmpty) return const Center(child: Text('Esta série ainda não tem episódios.'));
          final season = (_season != null && d.seasons.contains(_season)) ? _season! : d.seasons.first;
          final episodes = d.episodesBySeason[season]!;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 160,
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: PosterImage(url: d.cover ?? s.cover, decodeWidth: 320),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text('${d.seasons.length} ${d.seasons.length == 1 ? 'temporada' : 'temporadas'}',
                        style: const TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(height: 12),
                    if ((d.plot ?? s.plot) != null) Text((d.plot ?? s.plot)!, style: const TextStyle(height: 1.5)),
                  ]),
                ),
              ]),
              const SizedBox(height: 24),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final n in d.seasons)
                  ChoiceChip(
                    key: ValueKey('season-$n'),
                    label: Text('Temporada $n'),
                    selected: n == season,
                    onSelected: (_) => setState(() => _season = n),
                  ),
              ]),
              const SizedBox(height: 12),
              Card(
                child: Column(children: [
                  for (var i = 0; i < episodes.length; i++)
                    ListTile(
                      key: ValueKey('ep-${episodes[i].id}'),
                      leading: SizedBox(
                        width: 36,
                        child: Text('${episodes[i].episodeNumber}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 18, color: AppColors.textSecondary)),
                      ),
                      title: Text(episodes[i].title),
                      subtitle: episodes[i].duration == null
                          ? null
                          : Text('${episodes[i].duration!.inMinutes} min',
                              style: const TextStyle(color: AppColors.textSecondary)),
                      trailing: const Icon(Icons.play_circle_outline),
                      onTap: () => _playEpisode(episodes, i),
                    ),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }
}
