// Tela inicial de uma assinatura: TV ao vivo / Filmes / Séries.
// Abre com a lista salva no computador (se houver) e atualiza pelo servidor por trás.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../branding.dart';
import '../../providers.dart';
import '../../theme.dart';
import '../library/library_widgets.dart';
import '../live/channels_page.dart';
import '../vod/movies_pages.dart';
import '../vod/series_pages.dart';
import '../vod/vod_widgets.dart';
import '../settings/settings_page.dart';
import '../sources/add_source_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, required this.source, required this.allSources});

  final SavedSource source;
  final List<SavedSource> allSources;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

/// Objetos ligados à assinatura aberta (um por abertura): cliente e caches de EPG e filmes/séries.
/// Continuam os mesmos quando a lista salva é trocada pela atual (os caches não se perdem).
class _Session {
  _Session(this.client)
      : epg = NowNextService(client.shortEpg),
        catalog = VodCatalog(client);
  final XtreamClient client;

  /// "Agora/Depois" com cache, compartilhado por todas as telas desta assinatura.
  final NowNextService epg;

  /// Filmes e séries sob demanda, com cache (decisão 0002).
  final VodCatalog catalog;
}

class _LiveOverview {
  _LiveOverview(this.session, LiveCatalogSnapshot snap)
      : account = snap.account,
        categories = snap.categories,
        fetchedAt = snap.fetchedAt,
        byId = {for (final s in snap.streams) s.streamId: s},
        byCategory = _group(snap.streams);

  final _Session session;
  XtreamClient get client => session.client;
  NowNextService get epg => session.epg;
  VodCatalog get catalog => session.catalog;
  final XtreamAccount account;
  final List<XtreamCategory> categories;
  final DateTime fetchedAt;
  final Map<String, List<XtreamLiveStream>> byCategory;

  /// Canal pelo id (favoritos e histórico guardam só o id).
  final Map<String, XtreamLiveStream> byId;
  int get totalChannels => byId.length;

  static Map<String, List<XtreamLiveStream>> _group(List<XtreamLiveStream> live) {
    final byCat = <String, List<XtreamLiveStream>>{};
    for (final s in live) {
      final ids = s.categoryIds.isNotEmpty ? s.categoryIds : [?s.categoryId];
      for (final id in ids.toSet()) {
        (byCat[id] ??= []).add(s);
      }
    }
    for (final l in byCat.values) {
      l.sort((a, b) => (a.number ?? 1 << 30).compareTo(b.number ?? 1 << 30));
    }
    return byCat;
  }

  /// Os canais desses ids que ainda existem na lista, na mesma ordem.
  List<XtreamLiveStream> channelsFor(Iterable<String> ids) => [
        for (final id in ids)
          if (byId[id] != null) byId[id]!,
      ];

  /// HLS quando a conta permite: no teste real (10/11/2026) abriu em 2,0 s contra 3,4 s do TS
  /// no mesmo canal. Medido em um canal só — reavaliar com mais canais (ver docs/testes).
  String get format => account.allowedFormats.contains('m3u8') ? 'm3u8' : 'ts';
}

class _HomePageState extends ConsumerState<HomePage> {
  StreamSubscription<LiveCatalogUpdate>? _sub;
  _Session? _session;
  String? _sessionSource;
  _LiveOverview? _data;
  Object? _error; // erro sem lista nenhuma para mostrar
  bool _fromCache = false;
  bool _refreshing = false;
  Object? _refreshError; // a atualização falhou, mas há a lista salva

  /// 0 = TV ao vivo, 1 = Filmes, 2 = Séries.
  int _section = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant HomePage old) {
    super.didUpdateWidget(old);
    if (old.source.id != widget.source.id) _reload(forget: true);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// [forget]: trocou de assinatura -> não mostrar a lista da anterior enquanto carrega.
  void _reload({bool forget = false}) {
    setState(() {
      if (forget) _data = null;
      _error = null;
      _refreshError = null;
    });
    _start();
  }

  Future<void> _start() async {
    await _sub?.cancel();
    final sourceId = widget.source.id;
    final creds = await ref.read(sourcesRepositoryProvider).credentialsFor(widget.source);
    if (!mounted || widget.source.id != sourceId) return;
    if (creds == null) {
      setState(() => _error = const XtreamException(XtreamErrorKind.authFailed,
          'A senha desta assinatura não foi encontrada no cofre. Remova e adicione de novo.'));
      return;
    }
    // Atualizar mantém a sessão (e os caches de EPG/filmes) da mesma assinatura.
    final session = (_session != null && _sessionSource == sourceId)
        ? _session!
        : _Session(ref.read(xtreamClientFactoryProvider)(creds));
    _session = session;
    _sessionSource = sourceId;
    setState(() => _refreshing = true);
    _sub = ref.read(liveCatalogLoaderProvider).load(sourceId, session.client).listen(
      (u) {
        if (!mounted) return;
        setState(() {
          _data = _LiveOverview(session, u.snapshot);
          _fromCache = u.fromCache;
          _refreshing = u.refreshing;
          _refreshError = u.refreshError;
          _error = null;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _refreshing = false;
          if (_data == null) {
            _error = e;
          } else {
            _refreshError = e; // "Atualizar" falhou: continua com a lista da tela
          }
        });
      },
    );
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remover assinatura?'),
        content: Text('"${widget.source.name}", a senha salva, os favoritos, o histórico e a lista salva '
            'dela serão apagados deste computador.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remover')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(sourcesRepositoryProvider).remove(widget.source.id);
    await ref.read(libraryProvider).removeSource(widget.source.id); // favoritos e histórico dela
    await ref.read(catalogCacheProvider).removeCatalog(widget.source.id); // lista salva dela
    ref.read(selectedSourceProvider.notifier).select(null);
    ref.invalidate(sourcesProvider);
  }

  List<Widget> _vodHeader(_LiveOverview data, WatchKind watchKind, FavoriteKind favKind) => [
        ContinueWatchingRow(sourceId: widget.source.id, catalog: data.catalog, kind: watchKind),
        FavoritesTile(
          sourceId: widget.source.id,
          kind: favKind,
          onOpen: (_) => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => FavoritesGridPage(sourceId: widget.source.id, kind: favKind, catalog: data.catalog),
          )),
        ),
        const Divider(height: 1),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: widget.allSources.length > 1
            ? DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: widget.source.id,
                  items: [
                    for (final s in widget.allSources) DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (id) => ref.read(selectedSourceProvider.notifier).select(id),
                ),
              )
            : Text(widget.source.name),
        actions: [
          IconButton(tooltip: 'Atualizar', icon: const Icon(Icons.refresh), onPressed: _reload),
          IconButton(
            tooltip: 'Adicionar assinatura',
            icon: const Icon(Icons.add),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AddSourcePage())),
          ),
          IconButton(tooltip: 'Remover assinatura', icon: const Icon(Icons.delete_outline), onPressed: _remove),
          IconButton(
            key: const Key('btn-settings'),
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Builder(
        builder: (context) {
          final data = _data;
          if (data == null && _error == null) {
            // 1ª abertura (sem lista salva): a logo enquanto os canais chegam.
            return const BrandBackground(
              dim: 0.1,
              child: Align(
                alignment: Alignment(0, 0.75),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('Carregando canais…'),
                ]),
              ),
            );
          }
          if (data == null) {
            final e = _error;
            final msg = e is XtreamException ? e.message : 'Não foi possível carregar. Tente novamente.';
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_outlined, size: 48, color: AppColors.textSecondary),
                  const SizedBox(height: 12),
                  Text(msg, key: const Key('home-error'), textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.tonal(onPressed: _reload, child: const Text('Tentar de novo')),
                ]),
              ),
            );
          }
          return Column(children: [
            if (_refreshError != null || (_fromCache && _refreshing)) _statusBanner(data),
            Expanded(child: _content(context, data)),
          ]);
        },
      ),
    );
  }

  /// Aviso fino no topo: atualizando a lista salva, ou a atualização falhou.
  Widget _statusBanner(_LiveOverview data) {
    final e = _refreshError;
    final when = formatDateTime(data.fetchedAt.toLocal());
    if (e == null) {
      return Container(
        key: const Key('banner-refreshing'),
        width: double.infinity,
        color: AppColors.surfaceHigh,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Atualizando a lista (mostrando a salva de $when)…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          ),
        ]),
      );
    }
    final why = e is XtreamException ? e.message : 'Não foi possível falar com o servidor.';
    return Container(
      key: const Key('banner-offline'),
      width: double.infinity,
      color: AppColors.warning.withValues(alpha: 0.12),
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(children: [
        const Icon(Icons.cloud_off_outlined, size: 18, color: AppColors.warning),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _fromCache ? '$why Mostrando a lista salva de $when.' : '$why A lista na tela pode estar desatualizada.',
            style: const TextStyle(fontSize: 13),
          ),
        ),
        TextButton(onPressed: _reload, child: const Text('Tentar de novo')),
      ]),
    );
  }

  Widget _content(BuildContext context, _LiveOverview data) {
          return Row(children: [
            NavigationRail(
              key: const Key('main-nav'),
              selectedIndex: _section,
              onDestinationSelected: (i) => setState(() => _section = i),
              labelType: NavigationRailLabelType.all,
              backgroundColor: AppColors.background,
              leading: const Padding(padding: EdgeInsets.only(top: 4, bottom: 12), child: BrandEmblem(size: 44)),
              destinations: const [
                NavigationRailDestination(icon: Icon(Icons.live_tv_outlined), selectedIcon: Icon(Icons.live_tv), label: Text('TV ao vivo')),
                NavigationRailDestination(icon: Icon(Icons.movie_outlined), selectedIcon: Icon(Icons.movie), label: Text('Filmes')),
                NavigationRailDestination(icon: Icon(Icons.video_library_outlined), selectedIcon: Icon(Icons.video_library), label: Text('Séries')),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: switch (_section) {
                1 => CategoryListView(
                    key: const Key('movies-section'),
                    load: data.catalog.movieCategories,
                    emptyText: 'Esta assinatura não tem filmes.',
                    header: _vodHeader(data, WatchKind.movie, FavoriteKind.movie),
                    onOpen: (c) => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => MoviesGridPage(sourceId: widget.source.id, category: c, catalog: data.catalog))),
                  ),
                2 => CategoryListView(
                    key: const Key('series-section'),
                    load: data.catalog.seriesCategories,
                    emptyText: 'Esta assinatura não tem séries.',
                    header: _vodHeader(data, WatchKind.episode, FavoriteKind.series),
                    onOpen: (c) => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => SeriesGridPage(sourceId: widget.source.id, category: c, catalog: data.catalog))),
                  ),
                _ => _Overview(sourceId: widget.source.id, data: data),
              },
            ),
          ]);
  }
}

class _Overview extends ConsumerWidget {
  const _Overview({required this.sourceId, required this.data});
  final String sourceId;
  final _LiveOverview data;

  void _openChannels(BuildContext context, String title, List<XtreamLiveStream> channels) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ChannelsPage(
          sourceId: sourceId,
          categoryName: title,
          channels: channels,
          client: data.client,
          format: data.format,
          epg: data.epg,
        ),
      ));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = data.channelsFor([
      for (final f in ref.watch(favoritesProvider((sourceId, FavoriteKind.live))).value ?? const <FavoriteEntry>[])
        f.itemId,
    ]);
    final recent = data.channelsFor([
      for (final w in ref.watch(recentChannelsProvider(sourceId)).value ?? const <WatchEntry>[]) w.itemId,
    ]);
    final t = Theme.of(context).textTheme;
    final a = data.account;
    final exp = a.expiresAt;
    final daysLeft = exp?.difference(DateTime.now()).inDays;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Wrap(
              spacing: 28,
              runSpacing: 12,
              children: [
                _Info(label: 'Status', value: a.status ?? '—', key: const Key('info-status')),
                _Info(label: 'Vence em', value: exp == null ? 'sem data' : formatDate(exp)),
                _Info(
                  label: 'Conexões',
                  value: '${a.activeConnections ?? '?'} de ${a.maxConnections ?? '?'} em uso',
                ),
                _Info(label: 'Canais ao vivo', value: '${data.totalChannels}', key: const Key('info-total')),
              ],
            ),
          ),
        ),
        if (daysLeft != null && daysLeft <= 7) ...[
          const SizedBox(height: 12),
          Container(
            key: const Key('expiry-warning'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              daysLeft <= 0
                  ? 'Sua assinatura vence hoje.'
                  : 'Sua assinatura vence em $daysLeft ${daysLeft == 1 ? 'dia' : 'dias'}.',
            ),
          ),
        ],
        const SizedBox(height: 24),
        Card(
          child: Column(children: [
            ListTile(
              key: const Key('live-favorites'),
              leading: const Icon(Icons.star, color: AppColors.warning),
              title: const Text('Canais favoritos'),
              subtitle: favs.isEmpty
                  ? const Text('Use a estrela na lista de canais', style: TextStyle(color: AppColors.textSecondary))
                  : null,
              trailing: Text('${favs.length}', style: const TextStyle(color: AppColors.textSecondary)),
              enabled: favs.isNotEmpty,
              onTap: () => _openChannels(context, 'Canais favoritos', favs),
            ),
            ListTile(
              key: const Key('live-recent'),
              leading: const Icon(Icons.history),
              title: const Text('Vistos recentemente'),
              trailing: Text('${recent.length}', style: const TextStyle(color: AppColors.textSecondary)),
              enabled: recent.isNotEmpty,
              onTap: () => _openChannels(context, 'Vistos recentemente', recent),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        Text('TV ao vivo — ${data.categories.length} categorias',
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              for (final c in data.categories)
                ListTile(
                  key: ValueKey('cat-${c.id}'),
                  title: Text(c.name),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${data.byCategory[c.id]?.length ?? 0} canais',
                        style: const TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                  ]),
                  enabled: (data.byCategory[c.id]?.isNotEmpty ?? false),
                  onTap: () => _openChannels(context, c.name, data.byCategory[c.id] ?? const []),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.label, required this.value, super.key});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ],
      );
}
