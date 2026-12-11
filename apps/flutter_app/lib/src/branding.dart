// Marca do app (logo "V iptv"). Arquivos gerados por tools/make_branding.py a partir de
// branding/logo_original.jpg.
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

const appName = 'V iptv';

/// Emblema "V" (fundo transparente).
class BrandEmblem extends StatelessWidget {
  const BrandEmblem({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/branding/emblem.png',
    width: size,
    height: size,
    // Decodifica já no tamanho usado (o arquivo tem 512 px): economiza memória.
    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
    filterQuality: FilterQuality.medium,
    semanticLabel: appName,
  );
}

/// Papel de parede com a logo. [blur]: desfocado (vira só um degradê com as cores da marca),
/// para telas com conteúdo por cima. [dim]: escurece (0 = nada, 1 = preto).
class BrandBackground extends StatelessWidget {
  const BrandBackground({super.key, required this.child, this.blur = false, this.dim = 0.35});
  final Widget child;
  final bool blur;
  final double dim;

  @override
  Widget build(BuildContext context) {
    Widget img = Image.asset(
      'assets/branding/background.jpg',
      fit: BoxFit.cover,
      // A imagem tem 2000x2000 (16 MB decodificada); 1280 px bastam para fundo (6 MB).
      cacheWidth: 1280,
      excludeFromSemantics: true,
    );
    if (blur) img = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40), child: img);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: Colors.black, child: img),
        ColoredBox(color: Colors.black.withValues(alpha: dim)),
        child,
      ],
    );
  }
}
