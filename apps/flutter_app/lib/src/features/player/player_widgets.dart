// Peças visuais compartilhadas pelos players (TV ao vivo e filmes/episódios).
import 'package:flutter/material.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../theme.dart';

/// Menu de faixas (áudio ou legenda).
class TrackMenu extends StatelessWidget {
  const TrackMenu({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.tracks,
    required this.selectedId,
    required this.allowOff,
    required this.onSelected,
  });

  final String tooltip;
  final IconData icon;
  final List<MediaTrackInfo> tracks;
  final String? selectedId;
  final bool allowOff;
  final Future<void> Function(String?) onSelected;

  @override
  Widget build(BuildContext context) {
    final enabled = tracks.isNotEmpty;
    return PopupMenuButton<String>(
      tooltip: enabled ? tooltip : '$tooltip — nenhuma disponível',
      enabled: enabled,
      icon: Icon(icon, color: enabled ? null : AppColors.textSecondary.withValues(alpha: 0.4)),
      onSelected: (v) => onSelected(v == '__off__' ? null : v),
      itemBuilder: (_) => [
        if (allowOff)
          CheckedPopupMenuItem(value: '__off__', checked: selectedId == null, child: const Text('Desligada')),
        for (final t in tracks) CheckedPopupMenuItem(value: t.id, checked: t.id == selectedId, child: Text(t.label)),
      ],
    );
  }
}

/// Caixa escura arredondada para avisos sobre o vídeo.
class PlayerPill extends StatelessWidget {
  const PlayerPill({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(color: const Color(0xD9101216), borderRadius: BorderRadius.circular(14)),
        child: child,
      );
}

/// Gradiente escuro atrás das barras de controle (topo ou rodapé).
BoxDecoration playerBarGradient({required bool top}) => BoxDecoration(
      gradient: LinearGradient(
        begin: top ? Alignment.topCenter : Alignment.bottomCenter,
        end: top ? Alignment.bottomCenter : Alignment.topCenter,
        colors: const [Color(0xCC000000), Color(0x00000000)],
      ),
    );

/// 1:02:03 ou 12:34.
String formatClock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
