import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'branding.dart';
import 'features/home/home_page.dart';
import 'features/sources/add_source_page.dart';
import 'providers.dart';
import 'theme.dart';

class IptvApp extends StatelessWidget {
  const IptvApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: buildDarkTheme(),
        home: const _Bootstrap(),
      );
}

/// Decide a primeira tela: sem assinatura -> "Adicionar"; com assinatura -> início.
class _Bootstrap extends ConsumerWidget {
  const _Bootstrap();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(sourcesProvider);
    ref.watch(settingsProvider); // carrega as configurações salvas já na abertura
    final selectedId = ref.watch(selectedSourceProvider);
    return sources.when(
      loading: () => const Scaffold(body: BrandBackground(dim: 0.1, child: SizedBox.shrink())),
      error: (_, _) => const Scaffold(
        body: Center(child: Text('Não foi possível ler as assinaturas salvas.')),
      ),
      data: (list) {
        if (list.isEmpty) return const AddSourcePage(isFirst: true);
        final current = list.firstWhere((s) => s.id == selectedId, orElse: () => list.first);
        return HomePage(key: ValueKey(current.id), source: current, allSources: list);
      },
    );
  }
}
