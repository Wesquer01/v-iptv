// Configurações do app (valem para todas as assinaturas).
// Guardadas como texto chave -> valor: um valor desconhecido (ex.: de uma versão mais nova do app)
// cai no padrão, nunca quebra.

/// Quem decodifica o vídeo.
enum VideoDecoding {
  /// Placa de vídeo (padrão): menos CPU. Em alguns PCs antigos mostra menos quadros
  /// (ver docs/testes/2026-11-12-ajuste-buffer-e-decodificacao.md).
  hardware,

  /// Processador: mais CPU; em alguns PCs, imagem mais fluida e menos memória.
  software,
}

class AppSettings {
  const AppSettings({this.videoDecoding = VideoDecoding.hardware});

  final VideoDecoding videoDecoding;

  static const _kVideoDecoding = 'video.decoding';

  factory AppSettings.fromMap(Map<String, String> m) => AppSettings(
        videoDecoding: VideoDecoding.values.asNameMap()[m[_kVideoDecoding]] ?? VideoDecoding.hardware,
      );

  Map<String, String> toMap() => {_kVideoDecoding: videoDecoding.name};

  AppSettings copyWith({VideoDecoding? videoDecoding}) =>
      AppSettings(videoDecoding: videoDecoding ?? this.videoDecoding);
}

abstract interface class SettingsStore {
  Future<Map<String, String>> readSettings();
  Future<void> writeSettings(Map<String, String> values);
}

class InMemorySettingsStore implements SettingsStore {
  final _m = <String, String>{};

  @override
  Future<Map<String, String>> readSettings() async => Map.of(_m);

  @override
  Future<void> writeSettings(Map<String, String> values) async => _m.addAll(values);
}
