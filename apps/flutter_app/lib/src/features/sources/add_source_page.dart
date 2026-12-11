// Tela "Adicionar assinatura" (Xtream: servidor, usuário, senha).
// Só salva DEPOIS de o login dar certo. A senha vai para o cofre do sistema.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iptv_core/iptv_core.dart';

import '../../providers.dart';
import '../../branding.dart';
import '../../theme.dart';

class AddSourcePage extends ConsumerStatefulWidget {
  const AddSourcePage({super.key, this.isFirst = false});

  /// Primeira assinatura (tela inicial, sem botão de voltar).
  final bool isFirst;

  @override
  ConsumerState<AddSourcePage> createState() => _AddSourcePageState();
}

class _AddSourcePageState extends ConsumerState<AddSourcePage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _hidePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;

    final XtreamCredentials creds;
    try {
      creds = XtreamCredentials(server: _server.text, username: _user.text.trim(), password: _pass.text);
      if (creds.server.host.isEmpty) throw const FormatException();
    } on FormatException {
      setState(() => _error = 'Endereço do servidor inválido.');
      return;
    }

    setState(() => _busy = true);
    try {
      await ref.read(xtreamClientFactoryProvider)(creds).login();
      final saved = await ref.read(sourcesRepositoryProvider).saveXtream(creds, name: _name.text);
      ref.read(selectedSourceProvider.notifier).select(saved.id);
      ref.invalidate(sourcesProvider);
      if (!mounted) return;
      if (!widget.isFirst && Navigator.of(context).canPop()) Navigator.of(context).pop();
    } on XtreamException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      // Detalhes não são mostrados (poderiam conter dados da assinatura).
      if (mounted) setState(() => _error = 'Não foi possível concluir. Tente novamente.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? v, String what) => (v == null || v.trim().isEmpty) ? 'Informe $what.' : null;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: widget.isFirst ? null : AppBar(title: const Text('Adicionar assinatura')),
      body: BrandBackground(
        blur: true,
        dim: 0.55,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.isFirst) ...[
                        const Center(child: BrandEmblem(size: 96)),
                        const SizedBox(height: 12),
                        Text('Bem-vindo ao $appName', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Text(
                          'Adicione a sua assinatura IPTV para começar.',
                          style: t.bodyLarge?.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 28),
                      ],
                      TextFormField(
                        key: const Key('field-server'),
                        controller: _server,
                        autofocus: true,
                        enabled: !_busy,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Endereço do servidor',
                          hintText: 'ex.: http://exemplo.com:8080',
                          prefixIcon: Icon(Icons.dns_outlined),
                        ),
                        validator: (v) => _required(v, 'o endereço do servidor'),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        key: const Key('field-user'),
                        controller: _user,
                        enabled: !_busy,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(labelText: 'Usuário', prefixIcon: Icon(Icons.person_outline)),
                        validator: (v) => _required(v, 'o usuário'),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        key: const Key('field-pass'),
                        controller: _pass,
                        enabled: !_busy,
                        obscureText: _hidePassword,
                        enableSuggestions: false,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _hidePassword ? 'Mostrar senha' : 'Esconder senha',
                            icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.isEmpty) ? 'Informe a senha.' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        key: const Key('field-name'),
                        controller: _name,
                        enabled: !_busy,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          labelText: 'Nome (opcional)',
                          hintText: 'ex.: TV da sala',
                          prefixIcon: Icon(Icons.label_outline),
                        ),
                      ),
                      if (_error != null) ...[const SizedBox(height: 16), _ErrorBox(message: _error!)],
                      const SizedBox(height: 22),
                      FilledButton(
                        key: const Key('btn-connect'),
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : const Text('Conectar e salvar'),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Seus dados ficam só neste computador; a senha é guardada protegida pelo Windows. '
                        'Use apenas assinaturas e conteúdos autorizados.',
                        textAlign: TextAlign.center,
                        style: t.bodySmall?.copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('error-box'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.danger.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.error_outline, color: AppColors.danger, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ],
    ),
  );
}
