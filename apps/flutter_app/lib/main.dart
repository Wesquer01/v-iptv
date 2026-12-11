import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'src/app.dart';
import 'src/platform/app_paths.dart';
import 'src/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // Limite do cache de imagens (logos/capas) para não crescer sem controle em uso longo.
  PaintingBinding.instance.imageCache
    ..maximumSize = 600
    ..maximumSizeBytes = 60 << 20; // 60 MB
  final dataRoot = await resolveDataRoot();
  runApp(ProviderScope(overrides: [dataRootProvider.overrideWithValue(dataRoot)], child: const IptvApp()));
}
