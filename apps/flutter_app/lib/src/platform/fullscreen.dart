// Tela cheia da janela. Usa a implementação nativa que já vem no media_kit_video
// (Windows: remove a borda da janela e ocupa o monitor inteiro; Android/iOS: modo imersivo).
// Conferido no código do media_kit_video 2.0.1 (windows/utils.cc) em 11/11/2026.
import 'package:media_kit_video/media_kit_video.dart' as mkv;

abstract interface class FullscreenPort {
  Future<void> enter();
  Future<void> exit();
}

class NativeFullscreen implements FullscreenPort {
  const NativeFullscreen();

  @override
  Future<void> enter() => mkv.defaultEnterNativeFullscreen();

  @override
  Future<void> exit() => mkv.defaultExitNativeFullscreen();
}
