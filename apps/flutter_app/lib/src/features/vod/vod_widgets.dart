// Peças compartilhadas de Filmes e Séries: capa, grade de capas, lista de categorias, estados de carga.
import 'package:flutter/material.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../theme.dart';

/// Capa (pôster) com carregamento sob demanda e decodificação em tamanho reduzido.
class PosterImage extends StatelessWidget {
  const PosterImage({super.key, required this.url, this.decodeWidth = 300});

  final String? url;

  /// Largura em pixels em que a imagem é decodificada (economiza memória com centenas de capas).
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: AppColors.surfaceHigh,
      alignment: Alignment.center,
      child: const Icon(Icons.movie_outlined, color: AppColors.textSecondary, size: 36),
    );
    final u = url;
    if (u == null) return placeholder;
    return Image.network(
      u,
      cacheWidth: decodeWidth,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      frameBuilder: (_, child, frame, sync) => frame == null && !sync ? placeholder : child,
    );
  }
}

/// Um cartão da grade (capa + título).
class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.title, required this.imageUrl, this.subtitle, required this.onTap});

  final String title;
  final String? imageUrl;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.expand(child: PosterImage(url: imageUrl)),
                ),
              ),
              const SizedBox(height: 6),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              if (subtitle != null)
                Text(subtitle!, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Grade de capas responsiva (mais colunas em janelas largas).
class PosterGrid extends StatelessWidget {
  const PosterGrid({super.key, required this.itemCount, required this.itemBuilder});

  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;

  @override
  Widget build(BuildContext context) => GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 170,
          childAspectRatio: 0.52, // capa 2:3 + espaço do título
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
}

/// Carregando / erro com "Tentar de novo" / conteúdo — padrão das telas de catálogo.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.future, required this.onRetry, required this.builder});

  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext, T) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            final e = snap.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_outlined, size: 44, color: AppColors.textSecondary),
                  const SizedBox(height: 12),
                  Text(e is XtreamException ? e.message : 'Não foi possível carregar. Tente novamente.',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  FilledButton.tonal(onPressed: onRetry, child: const Text('Tentar de novo')),
                ]),
              ),
            );
          }
          return builder(context, snap.data as T);
        },
      );
}

/// Lista de categorias (Filmes ou Séries) com pesquisa.
class CategoryListView extends StatefulWidget {
  const CategoryListView({
    super.key,
    required this.load,
    required this.onOpen,
    required this.emptyText,
    this.header = const [],
  });

  final Future<List<XtreamCategory>> Function() load;

  /// Itens fixos antes das categorias (continuar assistindo, favoritos). Somem durante a pesquisa.
  final List<Widget> header;
  final void Function(XtreamCategory) onOpen;
  final String emptyText;

  @override
  State<CategoryListView> createState() => _CategoryListViewState();
}

class _CategoryListViewState extends State<CategoryListView> {
  late Future<List<XtreamCategory>> _future = widget.load();
  String _q = '';

  @override
  Widget build(BuildContext context) => AsyncView<List<XtreamCategory>>(
        future: _future,
        onRetry: () => setState(() => _future = widget.load()),
        builder: (context, cats) {
          final q = normalizeForSearch(_q);
          final list = q.isEmpty ? cats : [for (final c in cats) if (normalizeForSearch(c.name).contains(q)) c];
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                decoration: const InputDecoration(
                    hintText: 'Pesquisar categoria', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text(cats.isEmpty ? widget.emptyText : 'Nenhuma categoria encontrada.'))
                  : Builder(builder: (context) {
                      final header = q.isEmpty ? widget.header : const <Widget>[];
                      return ListView.builder(
                        itemCount: header.length + list.length,
                        itemBuilder: (_, i) {
                          if (i < header.length) return header[i];
                          final c = list[i - header.length];
                          return ListTile(
                            key: ValueKey('vodcat-${c.id}'),
                            title: Text(c.name),
                            trailing: const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                            onTap: () => widget.onOpen(c),
                          );
                        },
                      );
                    }),
            ),
          ]);
        },
      );
}

/// Minúsculas e sem acentos, para pesquisar "acao" e achar "Ação".
String normalizeForSearch(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().trim();
}
