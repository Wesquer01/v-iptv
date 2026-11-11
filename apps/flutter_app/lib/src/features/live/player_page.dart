// Tela do player de TV ao vivo.
// Teclado: ↑/PgUp canal anterior · ↓/PgDn próximo · ←/→ volume · M mudo · A áudio · L legenda · Esc voltar.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../platform/mpv_engine.dart';
import '../../providers.dart';
import '../../theme.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.channels,
    required this.initialIndex,
    required this.client,
    required this.format,
  });

  final List<XtreamLiveStream> channels;
  final int initialIndex;
  final XtreamClient client;
  final String format;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final AppPlayerEngine _engine;
  late final PlaybackController _ctl;
  late int _index;
  PlaybackState _state = PlaybackState.idle;
  final _subs = <StreamSubscription<Object?>>[];

  double _volume = 100;
  bool _muted = false;
  bool _overlay = true;
  Timer? _overlayTimer;
  Timer? _zapTimer;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _engine = ref.read(playerEngineFactoryProvider)();
    _ctl = PlaybackController(
      engine: _engine,
      http: ref.read(httpPortProvider),
      delay: ref.read(playbackDelayProvider),
    );
    _subs.add(_ctl.states.listen((s) {
      if (mounted) setState(() => _state = s);
    }));
    _subs.add(_engine.tracksChanged.listen((_) {
      if (mounted) setState(() {});
    }));
    _playCurrent();
    _bumpOverlay();
  }

  XtreamLiveStream get _channel => widget.channels[_index];

  PlayableItem _itemFor(XtreamLiveStream c) => PlayableItem(
        id: c.streamId,
        title: c.name,
        uri: widget.client.liveUrl(c.streamId, format: widget.format),
        isLive: true,
      );

  void _playCurrent() => unawaited(_ctl.play(_itemFor(_channel)));

  /// Troca de canal: o nome muda na hora; a abertura espera 350 ms para que
  /// apertar ↓ várias vezes seguidas não abra cada canal do caminho.
  void _zap(int delta) {
    final n = widget.channels.length;
    if (n < 2) return;
    setState(() => _index = (_index + delta + n) % n);
    _bumpOverlay();
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 350), _playCurrent);
  }

  void _bumpOverlay() {
    setState(() => _overlay = true);
    _overlayTimer?.cancel();
    _overlayTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _overlay = false);
    });
  }

  Future<void> _setVolume(double v) async {
    setState(() {
      _volume = v.clamp(0, 100).toDouble();
      _muted = false;
    });
    await _engine.setVolume(_volume);
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _engine.setVolume(_muted ? 0 : _volume);
  }

  Future<void> _cycleAudio() async {
    final t = _engine.audioTracks;
    if (t.length < 2) return;
    final i = t.indexWhere((x) => x.id == _engine.selectedAudioId);
    await _engine.selectAudio(t[(i + 1) % t.length].id);
  }

  Future<void> _cycleSubtitle() async {
    final t = _engine.subtitleTracks;
    if (t.isEmpty) return;
    final i = t.indexWhere((x) => x.id == _engine.selectedSubtitleId);
    // ... -> última -> desligada -> primeira ...
    await _engine.selectSubtitle(i == t.length - 1 ? null : t[i + 1].id);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    _bumpOverlay();
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.pageUp) {
      _zap(-1);
    } else if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.pageDown) {
      _zap(1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _setVolume(_volume + 10);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _setVolume(_volume - 10);
    } else if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else if (k == LogicalKeyboardKey.keyA) {
      _cycleAudio();
    } else if (k == LogicalKeyboardKey.keyL) {
      _cycleSubtitle();
    } else if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace) {
      Navigator.of(context).maybePop();
    } else if (k == LogicalKeyboardKey.enter && _state.phase == PlaybackPhase.failed) {
      _ctl.retry();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _overlayTimer?.cancel();
    _zapTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    // Liberados de forma independente: o motor (libmpv, que segura memória de vídeo)
    // nunca fica preso esperando o encerramento do controle. O controle para de ouvir o
    // motor já na primeira linha do seu dispose, então a ordem não causa eventos perdidos.
    unawaited(_ctl.dispose());
    unawaited(_engine.dispose());
    super.dispose();
  }

  String? get _statusText => switch (_state.phase) {
        PlaybackPhase.resolving || PlaybackPhase.opening => 'Abrindo canal…',
        PlaybackPhase.buffering => 'Carregando…',
        PlaybackPhase.reconnecting => 'Reconectando… (tentativa ${_state.attempt} de ${_state.maxAttempts})',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final failed = _state.phase == PlaybackPhase.failed;
    final showOverlay = _overlay || failed || _state.isBusy;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) => _bumpOverlay(),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Center(child: _engine.buildVideoView()),
              if (_statusText != null)
                Center(
                  child: _Pill(
                    key: const Key('player-status'),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                      const SizedBox(width: 12),
                      Text(_statusText!),
                    ]),
                  ),
                ),
              if (failed)
                Center(
                  child: _Pill(
                    key: const Key('player-failed'),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.error_outline, color: AppColors.danger, size: 36),
                      const SizedBox(height: 10),
                      Text(_state.message ?? 'Não foi possível reproduzir.', textAlign: TextAlign.center),
                      const SizedBox(height: 14),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        FilledButton(onPressed: _ctl.retry, child: const Text('Tentar de novo')),
                        const SizedBox(width: 10),
                        OutlinedButton(
                            onPressed: () => Navigator.of(context).maybePop(), child: const Text('Voltar')),
                      ]),
                    ]),
                  ),
                ),
              AnimatedOpacity(
                opacity: showOverlay ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(ignoring: !showOverlay, child: _overlayBars(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overlayBars(BuildContext context) {
    final c = _channel;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(8, 12, 20, 28),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC000000), Color(0x00000000)],
            ),
          ),
          child: Row(children: [
            IconButton(
              tooltip: 'Voltar (Esc)',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 6),
            if (c.number != null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Text('${c.number}', style: const TextStyle(color: AppColors.textSecondary, fontSize: 18)),
              ),
            Expanded(
              child: Text(c.name,
                  key: const Key('player-channel-name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
            Text('${_index + 1}/${widget.channels.length}',
                style: const TextStyle(color: AppColors.textSecondary)),
          ]),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 28, 16, 14),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0xCC000000), Color(0x00000000)],
            ),
          ),
          child: Row(children: [
            IconButton(tooltip: 'Canal anterior (↑)', icon: const Icon(Icons.skip_previous), onPressed: () => _zap(-1)),
            IconButton(tooltip: 'Próximo canal (↓)', icon: const Icon(Icons.skip_next), onPressed: () => _zap(1)),
            const SizedBox(width: 12),
            IconButton(
              tooltip: _muted ? 'Ativar som (M)' : 'Mudo (M)',
              icon: Icon(_muted || _volume == 0 ? Icons.volume_off : Icons.volume_up),
              onPressed: _toggleMute,
            ),
            SizedBox(
              width: 140,
              child: Slider(value: _muted ? 0 : _volume, max: 100, onChanged: _setVolume),
            ),
            const Spacer(),
            _TrackMenu(
              tooltip: 'Áudio (A)',
              icon: Icons.audiotrack,
              tracks: _engine.audioTracks,
              selectedId: _engine.selectedAudioId,
              allowOff: false,
              onSelected: (id) => _engine.selectAudio(id!),
            ),
            _TrackMenu(
              tooltip: 'Legendas (L)',
              icon: Icons.subtitles_outlined,
              tracks: _engine.subtitleTracks,
              selectedId: _engine.selectedSubtitleId,
              allowOff: true,
              onSelected: _engine.selectSubtitle,
            ),
          ]),
        ),
      ],
    );
  }
}

class _TrackMenu extends StatelessWidget {
  const _TrackMenu({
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
        if (allowOff) CheckedPopupMenuItem(value: '__off__', checked: selectedId == null, child: const Text('Desligada')),
        for (final t in tracks) CheckedPopupMenuItem(value: t.id, checked: t.id == selectedId, child: Text(t.label)),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(color: const Color(0xD9101216), borderRadius: BorderRadius.circular(14)),
        child: child,
      );
}
