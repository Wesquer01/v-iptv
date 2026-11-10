/// "Porta" de rede: o núcleo descreve O QUE precisa (um GET), e cada plataforma
/// fornece COMO (Windows/Android/iOS com um cliente HTTP nativo; webOS com fetch).
/// Assim o núcleo continua sem `dart:io` e fica fácil de testar com respostas falsas.
library;

class HttpResponseData {
  const HttpResponseData({required this.statusCode, required this.body, this.headers = const {}});

  final int statusCode;

  /// Corpo já decodificado como texto (UTF-8, tolerando bytes inválidos).
  final String body;
  final Map<String, String> headers;
}

/// Falha de rede antes de existir resposta HTTP (sem internet, DNS, tempo esgotado, TLS...).
class HttpTransportException implements Exception {
  const HttpTransportException(this.kind, [this.detail]);

  final HttpTransportFailure kind;

  /// Detalhe técnico. ATENÇÃO: quem implementa a porta NÃO deve colocar a URL aqui
  /// (URLs de IPTV contêm usuário e senha).
  final String? detail;

  @override
  String toString() => 'HttpTransportException(${kind.name}${detail == null ? '' : ': $detail'})';
}

enum HttpTransportFailure { timeout, noConnection, dnsFailure, tlsFailure, other }

abstract interface class HttpPort {
  /// Faz um GET. Deve lançar [HttpTransportException] em falhas de rede e devolver
  /// [HttpResponseData] para QUALQUER status HTTP (inclusive 4xx/5xx).
  Future<HttpResponseData> get(Uri uri, {Duration timeout});
}
