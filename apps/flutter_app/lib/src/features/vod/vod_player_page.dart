// Player de filmes e episódios.
// Teclado: Espaço/K pausar · ←/→ voltar/avançar 10 s · ↑/↓ volume · M mudo · A áudio · L legenda ·
//          N próximo episódio · F tela cheia · Esc sai da tela cheia (ou volta).
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../platform/fullscreen.dart';
import '../../platform/mpv_engine.dart';
import '../../providers.dart';
import '../../theme.dart';
import '../player/player_widgets.dart';

class VodPlayItem {
  const VodPlayItem({required this.title, required this.item, this.subtitle, this.watch});

  final String title;
  final String? subtitle;
  final PlayableItem item;

  /// Dados para o histórico / "continuar assistindo" (sem URL). Nulo = não registra.
  final WatchEntry? watch;
}

class VodPlayerPage extends ConsumerStatefulWidget {
  const VodPlayerPage({super.key, required this.items, required this.initialIndex, this.startAt});

  /// Um filme, ou os episódios de uma temporada (para "próximo episódio").
  final List<VodPlayItem> items;
  final int initialIndex;

  /// Posição inicial do primeiro item (retomar de onde parou).
  final Duration? startAt;

  @override
  ConsumerState<VodPlayerPage> createState() => _VodPlayerPageState();
}

class _VodPlayerPageState extends ConsumerState<VodPlayerPage> {
  late final AppPlayerEngine _engine;
  late final PlaybackController _ctl;
  late final FullscreenPort _fs;
  late int _index;
  late final WatchRecorder _rec;
  bool _firstPlay = true;
  PlaybackState _state = PlaybackState.idle;
  PlaybackProgress _progress = PlaybackProgress.zero;
  final _subs = <StreamSubscription<Object?>>[];
  final _focus = FocusNode();

  double _volume = 100;
  bool _muted = false;
  bool _fullscreen = false;
  bool _overlay = true;
  Timer? _overlayTimer;

  /// Enquanto o usuário arrasta a barra, mostra a posição do dedo/mouse, não a do vídeo.
  double? _dragFraction;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _fs = ref.read(fullscreenProvider);
    _engine = ref.read(playerEngineFactoryProvider)();
    _ctl = PlaybackController(engine: _engine, http: ref.read(httpPortProvider), delay: ref.read(playbackDelayProvider));
    _rec = ref.read(libraryProvider).recorder();
    final eventLog = ref.read(playbackEventLogProvider);
    _subs.add(_ctl.states.listen((s) {
      eventLog?.record(s);
      // Chegou ao fim: conta como assistido (sai de "continuar assistindo").
      if (s.phase == PlaybackPhase.ended && _progress.duration > Duration.zero) {
        _rec.onProgress(_progress.duration, _progress.duration);
        unawaited(_rec.flush());
      }
      if (mounted) setState(() => _state = s);
    }));
    _subs.add(_engine.progress.listen((p) {
      _rec.onProgress(p.position, p.duration);
      if (p.paused && !_progress.paused) unawaited(_rec.flush()); // pausou: grava já
      if (mounted) setState(() => _progress = p);
    }));
    _subs.add(_engine.tracksChanged.listen((_) {
      if (mounted) setState(() {});
    }));
    _playCurrent();
    _bumpOverlay();
  }

  VodPlayItem get _current => widget.items[_index];
  bool get _hasNext => _index < widget.items.length - 1;

  void _playCurrent() {
    _progress = PlaybackProgress.zero;
    final at = _firstPlay ? widget.startAt : null;
    _firstPlay = false;
    final w = _current.watch;
    if (w != null) unawaited(_rec.start(w.copyWith(position: at ?? Duration.zero, finished: false)));
    unawaited(_ctl.play(_current.item, startAt: at));
  }

  void _next() {
    if (!_hasNext) return;
    setState(() => _index++);
    _playCurrent();
    _bumpOverlay();
  }

  void _bumpOverlay() {
    setState(() => _overlay = true);
    _overlayTimer?.cancel();
    _overlayTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _overlayPointers == 0) setState(() => _overlay = false);
    });
  }

  /// Toque/clique no vídeo. Mouse: pausa/continua (como no PC). Toque (celular/tablet): mostra ou esconde
  /// os controles — no celular não existe "passar o mouse", então era a única forma de trazê-los de volta.
  void _onVideoTap(TapUpDetails d) {
    if (d.kind == PointerDeviceKind.mouse) {
      _togglePause();
    } else {
      _toggleOverlay();
    }
  }

  void _toggleOverlay() {
    if (_overlay) {
      _overlayTimer?.cancel();
      setState(() => _overlay = false);
    } else {
      _bumpOverlay();
    }
  }

  // Dedos encostados nos controles: enquanto houver algum (ex.: arrastando a linha do tempo), não esconde.
  int _overlayPointers = 0;

  void _overlayPointerDown(PointerDownEvent _) {
    _overlayPointers++;
    _overlayTimer?.cancel();
  }

  void _overlayPointerUp(PointerEvent _) {
    if (_overlayPointers > 0) _overlayPointers--;
    if (_overlayPointers == 0) _bumpOverlay();
  }

  Widget _touchKeepsOverlay(Widget child) => Listener(
        onPointerDown: _overlayPointerDown,
        onPointerUp: _overlayPointerUp,
        onPointerCancel: _overlayPointerUp,
        child: child,
      );

  Future<void> _togglePause() => _progress.paused ? _engine.resume() : _engine.pause();

  Future<void> _seekBy(Duration d) async {
    final dur = _progress.duration;
    var target = _progress.position + d;
    if (target < Duration.zero) target = Duration.zero;
    if (dur > Duration.zero && target > dur) target = dur - const Duration(seconds: 1);
    await _engine.seek(target);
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

  Future<void> _toggleFullscreen() async {
    final goFull = !_fullscreen;
    setState(() => _fullscreen = goFull);
    await (goFull ? _fs.enter() : _fs.exit());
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
    await _engine.selectSubtitle(i == t.length - 1 ? null : t[i + 1].id);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    _bumpOverlay();
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      _togglePause();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(const Duration(seconds: -10));
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 10);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 10);
    } else if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else if (k == LogicalKeyboardKey.keyA) {
      _cycleAudio();
    } else if (k == LogicalKeyboardKey.keyL) {
      _cycleSubtitle();
    } else if (k == LogicalKeyboardKey.keyN) {
      _next();
    } else if (k == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
    } else if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace) {
      if (_fullscreen) {
        _toggleFullscreen();
      } else {
        Navigator.of(context).maybePop();
      }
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
    if (_fullscreen) unawaited(_fs.exit());
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    unawaited(_rec.stop());
    unawaited(_ctl.dispose());
    unawaited(_engine.dispose());
    super.dispose();
  }

  String? get _statusText => switch (_state.phase) {
        PlaybackPhase.resolving || PlaybackPhase.opening => 'Abrindo…',
        PlaybackPhase.buffering => 'Carregando…',
        PlaybackPhase.reconnecting => 'Reconectando…',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final failed = _state.phase == PlaybackPhase.failed;
    final ended = _state.phase == PlaybackPhase.ended;
    final show = _overlay || failed || ended || _state.isBusy || _progress.paused;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) => _bumpOverlay(),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            GestureDetector(
              key: const Key('video-area'),
              behavior: HitTestBehavior.opaque,
              onTapUp: _onVideoTap,
              onDoubleTap: _toggleFullscreen,
              child: Center(child: _engine.buildVideoView()),
            ),
            if (_statusText != null)
              Center(
                child: PlayerPill(
                  key: const Key('player-status'),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                    const SizedBox(width: 12),
                    Text(_statusText!),
                  ]),
                ),
              ),
            if (failed || ended)
              Center(
                child: PlayerPill(
                  key: Key(failed ? 'player-failed' : 'player-ended'),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (failed) const Icon(Icons.error_outline, color: AppColors.danger, size: 36),
                    const SizedBox(height: 8),
                    Text(failed ? (_state.message ?? 'Não foi possível reproduzir.') : 'Terminou.',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    Wrap(spacing: 10, children: [
                      if (failed) FilledButton(onPressed: _ctl.retry, child: const Text('Tentar de novo')),
                      if (ended && _hasNext)
                        FilledButton.icon(
                          key: const Key('btn-next-episode'),
                          autofocus: true,
                          onPressed: _next,
                          icon: const Icon(Icons.skip_next),
                          label: const Text('Próximo episódio'),
                        ),
                      OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Voltar')),
                    ]),
                  ]),
                ),
              ),
            AnimatedOpacity(
              opacity: show ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(ignoring: !show, child: _touchKeepsOverlay(_bars(context))),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _bars(BuildContext context) {
    final pos = _progress.position, dur = _progress.duration;
    final hasDur = dur > Duration.zero;
    final fraction = _dragFraction ?? (hasDur ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0) : 0.0);
    final shownPos = _dragFraction != null && hasDur ? dur * _dragFraction! : pos;
    return Column(children: [
      Container(
        padding: const EdgeInsets.fromLTRB(8, 12, 20, 28),
        decoration: playerBarGradient(top: true),
        child: Row(children: [
          IconButton(
              tooltip: 'Voltar (Esc)', icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).maybePop()),
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_current.title,
                  key: const Key('vod-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              if (_current.subtitle != null)
                Text(_current.subtitle!, style: const TextStyle(color: AppColors.textSecondary)),
            ]),
          ),
        ]),
      ),
      const Spacer(),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
        decoration: playerBarGradient(top: false),
        child: Column(children: [
          Row(children: [
            Text(formatClock(shownPos), key: const Key('vod-position')),
            Expanded(
              child: Slider(
                key: const Key('vod-seek'),
                value: fraction,
                onChanged: hasDur ? (v) => setState(() => _dragFraction = v) : null,
                onChangeEnd: hasDur
                    ? (v) {
                        setState(() => _dragFraction = null);
                        _engine.seek(dur * v);
                      }
                    : null,
              ),
            ),
            Text(hasDur ? formatClock(dur) : '--:--', style: const TextStyle(color: AppColors.textSecondary)),
          ]),
          Row(children: [
            IconButton(
              key: const Key('btn-play-pause'),
              tooltip: _progress.paused ? 'Continuar (Espaço)' : 'Pausar (Espaço)',
              icon: Icon(_progress.paused ? Icons.play_arrow : Icons.pause),
              onPressed: _togglePause,
            ),
            IconButton(
                tooltip: 'Voltar 10 s (←)',
                icon: const Icon(Icons.replay_10),
                onPressed: () => _seekBy(const Duration(seconds: -10))),
            IconButton(
                tooltip: 'Avançar 10 s (→)',
                icon: const Icon(Icons.forward_10),
                onPressed: () => _seekBy(const Duration(seconds: 10))),
            if (widget.items.length > 1)
              IconButton(
                  tooltip: 'Próximo episódio (N)', icon: const Icon(Icons.skip_next), onPressed: _hasNext ? _next : null),
            const SizedBox(width: 12),
            IconButton(
              tooltip: _muted ? 'Ativar som (M)' : 'Mudo (M)',
              icon: Icon(_muted || _volume == 0 ? Icons.volume_off : Icons.volume_up),
              onPressed: _toggleMute,
            ),
            // Celular em pé: não cabe; o volume fica nos botões do aparelho.
            if (MediaQuery.sizeOf(context).width >= 600)
              SizedBox(width: 120, child: Slider(value: _muted ? 0 : _volume, max: 100, onChanged: _setVolume)),
            const Spacer(),
            TrackMenu(
              tooltip: 'Áudio (A)',
              icon: Icons.audiotrack,
              tracks: _engine.audioTracks,
              selectedId: _engine.selectedAudioId,
              allowOff: false,
              onSelected: (id) => _engine.selectAudio(id!),
            ),
            TrackMenu(
              tooltip: 'Legendas (L)',
              icon: Icons.subtitles_outlined,
              tracks: _engine.subtitleTracks,
              selectedId: _engine.selectedSubtitleId,
              allowOff: true,
              onSelected: _engine.selectSubtitle,
            ),
            IconButton(
              tooltip: _fullscreen ? 'Sair da tela cheia (F)' : 'Tela cheia (F)',
              icon: Icon(_fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
              onPressed: _toggleFullscreen,
            ),
          ]),
        ]),
      ),
    ]);
  }
}
