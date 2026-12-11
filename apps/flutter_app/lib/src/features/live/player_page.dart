// Tela do player de TV ao vivo.
// Teclado: ↑/PgUp canal anterior · ↓/PgDn próximo · ←/→ volume · M mudo · A áudio · L legenda ·
//          F tela cheia · Esc sai da tela cheia (ou volta, se não estiver em tela cheia).
// Mouse: clique duplo no vídeo alterna tela cheia.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../platform/fullscreen.dart';
import '../player/player_widgets.dart';
import '../../platform/mpv_engine.dart';
import '../../providers.dart';
import '../../theme.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    this.sourceId,
    required this.channels,
    required this.initialIndex,
    required this.client,
    required this.format,
    required this.epg,
  });

  /// Assinatura (para o histórico de canais). Nulo = não registra.
  final String? sourceId;
  final List<XtreamLiveStream> channels;
  final int initialIndex;
  final XtreamClient client;
  final String format;
  final NowNextService epg;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  late final AppPlayerEngine _engine;
  late final PlaybackController _ctl;
  late int _index;
  late final WatchRecorder _rec;
  PlaybackState _state = PlaybackState.idle;
  final _subs = <StreamSubscription<Object?>>[];

  double _volume = 100;
  bool _muted = false;
  bool _overlay = true;
  Timer? _overlayTimer;
  Timer? _zapTimer;
  final _focus = FocusNode();

  bool _fullscreen = false;
  late final FullscreenPort _fs;
  NowNext _nowNext = NowNext.empty;
  Timer? _epgTimer;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _fs = ref.read(fullscreenProvider); // guardado aqui: o dispose também precisa dele
    _engine = ref.read(playerEngineFactoryProvider)();
    _ctl = PlaybackController(
      engine: _engine,
      http: ref.read(httpPortProvider),
      delay: ref.read(playbackDelayProvider),
    );
    _rec = ref.read(libraryProvider).recorder();
    final eventLog = ref.read(playbackEventLogProvider);
    _subs.add(_ctl.states.listen((s) {
      eventLog?.record(s);
      if (mounted) setState(() => _state = s);
    }));
    _subs.add(_engine.tracksChanged.listen((_) {
      if (mounted) setState(() {});
    }));
    _playCurrent();
    _bumpOverlay();
    _loadEpg();
    // Atualiza a barra de progresso e troca "agora" quando o programa acaba (usa o cache;
    // só vai à rede quando o cache vence).
    _epgTimer = Timer.periodic(const Duration(seconds: 30), (_) => _loadEpg());
  }

  Future<void> _loadEpg() async {
    final id = _channel.streamId;
    final nn = await widget.epg.get(id);
    if (mounted && _channel.streamId == id) setState(() => _nowNext = nn);
  }

  Future<void> _toggleFullscreen() async {
    final goFull = !_fullscreen;
    setState(() => _fullscreen = goFull);
    await (goFull ? _fs.enter() : _fs.exit());
  }

  XtreamLiveStream get _channel => widget.channels[_index];

  PlayableItem _itemFor(XtreamLiveStream c) => PlayableItem(
        id: c.streamId,
        title: c.name,
        uri: widget.client.liveUrl(c.streamId, format: widget.format),
        isLive: true,
      );

  void _playCurrent() {
    final c = _channel;
    final src = widget.sourceId;
    if (src != null) {
      unawaited(_rec.start(WatchEntry(
          sourceId: src, kind: WatchKind.live, itemId: c.streamId, name: c.name, imageUrl: c.icon, updatedAt: DateTime.now())));
    }
    unawaited(_ctl.play(_itemFor(c)));
  }

  /// Troca de canal: o nome muda na hora; a abertura espera 350 ms para que
  /// apertar ↓ várias vezes seguidas não abra cada canal do caminho.
  void _zap(int delta) {
    final n = widget.channels.length;
    if (n < 2) return;
    setState(() {
      _index = (_index + delta + n) % n;
      // Mostra na hora o que já estiver no cache; o resto chega quando o canal abrir.
      _nowNext = widget.epg.peek(_channel.streamId) ?? NowNext.empty;
    });
    _bumpOverlay();
    _zapTimer?.cancel();
    _zapTimer = Timer(const Duration(milliseconds: 350), () {
      _playCurrent();
      _loadEpg();
    });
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
      _bumpOverlay();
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
    _zapTimer?.cancel();
    _epgTimer?.cancel();
    // Saiu do player em tela cheia (ex.: botão voltar): devolve a janela ao normal.
    if (_fullscreen) unawaited(_fs.exit());
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    unawaited(_rec.stop());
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
                      const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                      const SizedBox(width: 12),
                      Text(_statusText!),
                    ]),
                  ),
                ),
              if (failed)
                Center(
                  child: PlayerPill(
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
                child: IgnorePointer(ignoring: !showOverlay, child: _touchKeepsOverlay(_overlayBars(context))),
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
        if (!_nowNext.isEmpty)
          Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(62, 0, 20, 0),
              child: _NowNextView(data: _nowNext),
            ),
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
            // Celular em pé: não cabe; o volume fica nos botões do aparelho.
            if (MediaQuery.sizeOf(context).width >= 600)
              SizedBox(
                width: 140,
                child: Slider(value: _muted ? 0 : _volume, max: 100, onChanged: _setVolume),
              ),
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
              key: const Key('btn-fullscreen'),
              tooltip: _fullscreen ? 'Sair da tela cheia (F)' : 'Tela cheia (F)',
              icon: Icon(_fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
              onPressed: _toggleFullscreen,
            ),
          ]),
        ),
      ],
    );
  }
}

class _NowNextView extends StatelessWidget {
  const _NowNextView({required this.data});
  final NowNext data;

  static String _hm(DateTime d) {
    final l = d.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final now = data.now;
    final next = data.next;
    final progress = data.progressAt(DateTime.now());
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        key: const Key('now-next'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (now != null) ...[
            Text.rich(TextSpan(children: [
              const TextSpan(text: 'Agora  ', style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.w600)),
              TextSpan(text: '${_hm(now.start)}–${_hm(now.end)}  ', style: const TextStyle(color: AppColors.textSecondary)),
              TextSpan(text: now.title),
            ]), maxLines: 1, overflow: TextOverflow.ellipsis),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ),
          ],
          if (next != null)
            Text.rich(TextSpan(children: [
              const TextSpan(text: 'Depois  ', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
              TextSpan(text: '${_hm(next.start)}  ', style: const TextStyle(color: AppColors.textSecondary)),
              TextSpan(text: next.title, style: const TextStyle(color: AppColors.textSecondary)),
            ]), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

