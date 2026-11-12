import 'package:iptv_core/iptv_core.dart';
import 'package:test/test.dart';

void main() {
  test('padrão: placa de vídeo', () {
    expect(const AppSettings().videoDecoding, VideoDecoding.hardware);
    expect(AppSettings.fromMap(const {}).videoDecoding, VideoDecoding.hardware);
  });

  test('ida e volta pelo texto guardado', () async {
    final store = InMemorySettingsStore();
    await store.writeSettings(const AppSettings(videoDecoding: VideoDecoding.software).toMap());
    expect(AppSettings.fromMap(await store.readSettings()).videoDecoding, VideoDecoding.software);
  });

  test('valor desconhecido (versão mais nova do app) cai no padrão', () {
    expect(AppSettings.fromMap(const {'video.decoding': 'quantico'}).videoDecoding, VideoDecoding.hardware);
  });
}
