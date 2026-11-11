/// Catálogo de filmes e séries de uma assinatura, carregado sob demanda (decisão 0002)
/// e guardado em memória enquanto o app está aberto.
library;

import '../util/async_cache.dart';
import 'xtream_client.dart';
import 'xtream_models.dart';

class VodCatalog {
  VodCatalog(this.client, {Duration ttl = const Duration(minutes: 30)})
      : _movieCats = AsyncCache(ttl: ttl, maxEntries: 1),
        _seriesCats = AsyncCache(ttl: ttl, maxEntries: 1),
        _movies = AsyncCache(ttl: ttl, maxEntries: 40),
        _series = AsyncCache(ttl: ttl, maxEntries: 40),
        _movieDetail = AsyncCache(ttl: ttl, maxEntries: 60),
        _seriesDetail = AsyncCache(ttl: ttl, maxEntries: 60);

  final XtreamClient client;
  final AsyncCache<String, List<XtreamCategory>> _movieCats;
  final AsyncCache<String, List<XtreamCategory>> _seriesCats;
  final AsyncCache<String, List<XtreamMovie>> _movies;
  final AsyncCache<String, List<XtreamSeries>> _series;
  final AsyncCache<String, XtreamMovieDetail> _movieDetail;
  final AsyncCache<String, XtreamSeriesDetail> _seriesDetail;

  Future<List<XtreamCategory>> movieCategories() => _movieCats.get('', client.movieCategories);
  Future<List<XtreamCategory>> seriesCategories() => _seriesCats.get('', client.seriesCategories);

  Future<List<XtreamMovie>> movies(String categoryId) =>
      _movies.get(categoryId, () => client.moviesInCategory(categoryId));

  Future<List<XtreamSeries>> series(String categoryId) =>
      _series.get(categoryId, () => client.seriesInCategory(categoryId));

  Future<XtreamMovieDetail> movieDetail(String streamId) =>
      _movieDetail.get(streamId, () => client.movieDetail(streamId));

  Future<XtreamSeriesDetail> seriesDetail(String seriesId) =>
      _seriesDetail.get(seriesId, () => client.seriesDetail(seriesId));

  /// Botão "atualizar" de uma categoria.
  void refreshMovies(String categoryId) => _movies.invalidate(categoryId);
  void refreshSeries(String categoryId) => _series.invalidate(categoryId);
}
