// Configurações do app.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../providers.dart';
import '../../theme.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    void setDecoding(VideoDecoding? v) {
      if (v != null) ref.read(settingsProvider.notifier).update(s.copyWith(videoDecoding: v));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: RadioGroup<VideoDecoding>(
              groupValue: s.videoDecoding,
              onChanged: setDecoding,
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text('Decodificação de vídeo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                RadioListTile<VideoDecoding>(
                  key: Key('decoding-hardware'),
                  value: VideoDecoding.hardware,
                  title: Text('Placa de vídeo (recomendado)'),
                  subtitle: Text('Usa menos o processador. Melhor na maioria dos computadores.',
                      style: TextStyle(color: AppColors.textSecondary)),
                ),
                RadioListTile<VideoDecoding>(
                  key: Key('decoding-software'),
                  value: VideoDecoding.software,
                  title: Text('Processador'),
                  subtitle: Text(
                      'Usa mais o processador. Em alguns computadores antigos a imagem fica mais fluida '
                      'e o app usa menos memória.',
                      style: TextStyle(color: AppColors.textSecondary)),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Text(
                    'Vale a partir do próximo canal, filme ou episódio que você abrir. '
                    'Se a imagem estiver engasgando, experimente a outra opção.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
