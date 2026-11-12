// Lista de canais de uma categoria, com pesquisa instantânea.
import 'package:flutter/material.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../theme.dart';
import '../library/library_widgets.dart';
import '../vod/vod_widgets.dart' show normalizeForSearch;
import 'player_page.dart';

class ChannelsPage extends StatefulWidget {
  const ChannelsPage({
    super.key,
    required this.sourceId,
    required this.categoryName,
    required this.channels,
    required this.client,
    required this.format,
    required this.epg,
  });

  final String sourceId;
  final String categoryName;
  final List<XtreamLiveStream> channels;
  final XtreamClient client;
  final NowNextService epg;

  /// 'm3u8' ou 'ts'.
  final String format;

  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends State<ChannelsPage> {
  String _query = '';

  List<XtreamLiveStream> get _filtered {
    final q = normalizeForSearch(_query);
    if (q.isEmpty) return widget.channels;
    return [for (final c in widget.channels) if (normalizeForSearch(c.name).contains(q)) c];
  }

  void _open(List<XtreamLiveStream> list, int index) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PlayerPage(
          sourceId: widget.sourceId,
          channels: list,
          initialIndex: index,
          client: widget.client,
          format: widget.format,
          epg: widget.epg),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      appBar: AppBar(title: Text(widget.categoryName)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              key: const Key('channel-search'),
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Pesquisar canal',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: (_) {
                if (list.isNotEmpty) _open(list, 0);
              },
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Nenhum canal encontrado.'))
                : ListView.builder(
                    itemCount: list.length,
                    itemExtent: 64,
                    itemBuilder: (context, i) {
                      final c = list[i];
                      return ListTile(
                        key: ValueKey('ch-${c.streamId}'),
                        leading: _Logo(url: c.icon),
                        title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: c.number == null
                            ? null
                            : Text('Nº ${c.number}', style: const TextStyle(color: AppColors.textSecondary)),
                        trailing: FavoriteButton(
                          sourceId: widget.sourceId,
                          kind: FavoriteKind.live,
                          itemId: c.streamId,
                          name: c.name,
                          imageUrl: c.icon,
                          compact: true,
                        ),
                        onTap: () => _open(list, i),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.live_tv_outlined, color: AppColors.textSecondary);
    final u = url;
    return SizedBox(
      width: 48,
      height: 40,
      child: u == null
          ? fallback
          : Image.network(
              u,
              // Decodifica a imagem já pequena: economiza muita memória com centenas de logos.
              cacheWidth: 96,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
