/// Erros do Xtream com motivo claro para a interface mostrar ao usuário.
/// NUNCA contêm usuário, senha ou URL completa.
library;

enum XtreamErrorKind {
  /// Sem internet, DNS, tempo esgotado, falha de TLS.
  network,

  /// Erro 52x do Cloudflare ou 502/503/504: o servidor do provedor não respondeu.
  serverUnavailable,

  /// Usuário/senha recusados (auth = 0, ou HTTP 401/403).
  authFailed,

  /// Conta existe, mas está vencida, banida ou desativada.
  accountInactive,

  /// Endereço errado (404) ou não é um servidor Xtream.
  notFound,

  /// Resposta não é o JSON esperado (ex.: página HTML de bloqueio).
  invalidResponse,

  /// Outro status HTTP.
  http,
}

class XtreamException implements Exception {
  const XtreamException(this.kind, this.message, {this.statusCode});

  final XtreamErrorKind kind;

  /// Mensagem em português, pronta para o usuário.
  final String message;
  final int? statusCode;

  @override
  String toString() =>
      'XtreamException(${kind.name}${statusCode == null ? '' : ', HTTP $statusCode'}): $message';
}
