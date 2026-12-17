import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/cloud.dart';
import '../widgets/common.dart';
import '../widgets/update_ui.dart';

/// Botão redondo da conta (inicial do nome quando logado).
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) {
      final a = Account.instance;
      void open() => Navigator.of(
        context,
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen()));
      if (!a.signedIn) {
        return GlassIconButton(icon: Icons.person_outline_rounded, tooltip: 'Entrar', size: 40, onTap: open);
      }
      final initial = a.name.isEmpty ? '?' : a.name.characters.first.toUpperCase();
      return Tooltip(
        message: 'Sua conta',
        child: GestureDetector(
          onTap: open,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Sx.textPrimary,
              shape: BoxShape.circle,
              border: Border.all(color: Sx.glassBorder),
            ),
            child: Text(
              initial,
              style: Sx.ui(size: 16, weight: FontWeight.w700, color: Sx.canvas),
            ),
          ),
        ),
      );
    },
  );
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: Sx.overlay,
    child: Scaffold(
      body: ListenableBuilder(
        listenable: Account.instance,
        builder: (context, _) {
          final a = Account.instance;
          return SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 30),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GlassIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Voltar',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (!a.available)
                      Text(
                        'O servidor de contas não respondeu. Verifique a internet e abra o app de novo.',
                        style: Sx.prose(color: Sx.textSecondary),
                      )
                    else if (a.signedIn)
                      const _Profile()
                    else
                      const _AuthForm(),
                    const SizedBox(height: 30),
                    const AppVersionFooter(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

enum _Mode { signIn, signUp, reset }

class _AuthForm extends StatefulWidget {
  const _AuthForm();

  @override
  State<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<_AuthForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  _Mode _mode = _Mode.signIn;
  bool _busy = false;
  bool _hide = true;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim(), password = _password.text, name = _name.text.trim();
    String? problem;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) problem = 'Digite um e-mail válido.';
    if (_mode != _Mode.reset && password.length < 6) problem ??= 'A senha precisa ter pelo menos 6 caracteres.';
    if (_mode == _Mode.signUp && name.isEmpty) problem ??= 'Como podemos te chamar?';
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final a = Account.instance;
    try {
      switch (_mode) {
        case _Mode.signIn:
          await a.signIn(email: email, password: password);
        case _Mode.signUp:
          final inNow = await a.signUp(name: name, email: email, password: password);
          if (!inNow && mounted) {
            setState(() {
              _info = 'Pronto! Enviamos um link de confirmação para $email. Abra o e-mail, confirme e entre.';
              _mode = _Mode.signIn;
            });
          }
        case _Mode.reset:
          await a.resetPassword(email);
          if (mounted) {
            setState(() => _info = 'Se houver conta com $email, enviamos um link para criar uma senha nova.');
          }
      }
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Não deu certo. Verifique a internet e tente de novo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _decoration(String label, {Widget? suffix}) => InputDecoration(
    labelText: label,
    labelStyle: Sx.ui(size: 13.5, color: Sx.textSecondary, weight: FontWeight.w400),
    filled: true,
    fillColor: const Color(0x0DFFFFFF),
    suffixIcon: suffix,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Sx.strong),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Sx.strong),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Sx.textPrimary),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = switch (_mode) {
      _Mode.signIn => 'ENTRAR',
      _Mode.signUp => 'CRIAR CONTA',
      _Mode.reset => 'NOVA SENHA',
    };
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: SabuflixMark(size: 44)),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: Sx.title(24)),
          const SizedBox(height: 10),
          Text(
            _mode == _Mode.reset ? 'Mandamos um link para o seu e-mail.' : 'Sua lista, o que você assistiu e suas avaliações ficam salvos em qualquer aparelho — e as recomendações ficam com a sua cara.',
            textAlign: TextAlign.center,
            style: Sx.prose(size: 13.5, color: Sx.textSecondary),
          ),
          const SizedBox(height: 26),
          if (_mode == _Mode.signUp) ...[
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              textInputAction: TextInputAction.next,
              decoration: _decoration('Nome'),
              style: Sx.ui(size: 15),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textInputAction: _mode == _Mode.reset ? TextInputAction.done : TextInputAction.next,
            onSubmitted: _mode == _Mode.reset ? (_) => _submit() : null,
            decoration: _decoration('E-mail'),
            style: Sx.ui(size: 15),
          ),
          if (_mode != _Mode.reset) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: _hide,
              autofillHints: [_mode == _Mode.signUp ? AutofillHints.newPassword : AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: _decoration(
                'Senha',
                suffix: IconButton(
                  tooltip: _hide ? 'Mostrar senha' : 'Esconder senha',
                  onPressed: () => setState(() => _hide = !_hide),
                  icon: Icon(
                    _hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: Sx.textSecondary,
                  ),
                ),
              ),
              style: Sx.ui(size: 15),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: Sx.ui(size: 13, color: const Color(0xFFE5484D), weight: FontWeight.w500),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 14),
            Text(
              _info!,
              textAlign: TextAlign.center,
              style: Sx.prose(size: 13.5, color: Sx.textPrimary),
            ),
          ],
          const SizedBox(height: 20),
          SxButton(
            label: _busy
                ? 'Aguarde…'
                : switch (_mode) {
                    _Mode.signIn => 'Entrar',
                    _Mode.signUp => 'Criar conta',
                    _Mode.reset => 'Enviar link',
                  },
            expand: true,
            onTap: _busy ? null : _submit,
          ),
          const SizedBox(height: 14),
          if (_mode == _Mode.signIn) ...[
            TextButton(
              onPressed: () => setState(() {
                _mode = _Mode.signUp;
                _error = null;
                _info = null;
              }),
              child: Text('Não tem conta? Criar conta', style: Sx.ui(size: 13.5)),
            ),
            TextButton(
              onPressed: () => setState(() {
                _mode = _Mode.reset;
                _error = null;
                _info = null;
              }),
              child: Text('Esqueci minha senha', style: Sx.ui(size: 13, color: Sx.textSecondary)),
            ),
          ] else
            TextButton(
              onPressed: () => setState(() {
                _mode = _Mode.signIn;
                _error = null;
              }),
              child: Text('Já tenho conta. Entrar', style: Sx.ui(size: 13.5)),
            ),
        ],
      ),
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile();

  Future<void> _rename(BuildContext context) async {
    final a = Account.instance;
    final controller = TextEditingController(text: a.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Sx.elevated,
        title: Text('Seu nome', style: Sx.ui(size: 16, weight: FontWeight.w600)),
        content: TextField(controller: controller, autofocus: true, maxLength: 40, style: Sx.ui(size: 15)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Salvar')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      try {
        await a.rename(name);
      } catch (_) {}
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final ok = await _confirm(
      context,
      title: 'Sair da conta?',
      body: 'Sua lista, o que você assistiu e suas avaliações continuam na conta. Este aparelho fica sem eles até você entrar de novo.',
      action: 'Sair',
    );
    if (ok) await Account.instance.signOut();
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await _confirm(
      context,
      title: 'Excluir a conta?',
      body: 'A conta e tudo dela (lista, histórico, avaliações) serão apagados para sempre. Os downloads ficam no aparelho.',
      action: 'Excluir para sempre',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await Account.instance.deleteAccount();
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Conta excluída.')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('Não foi possível excluir agora. Tente de novo.')));
      }
    }
  }

  static Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
    bool danger = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Sx.elevated,
          title: Text(title, style: Sx.ui(size: 16, weight: FontWeight.w600)),
          content: Text(body, style: Sx.prose(size: 14, color: Sx.textSecondary)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action, style: TextStyle(color: danger ? const Color(0xFFE5484D) : Sx.textPrimary)),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final a = Account.instance;
    final initial = a.name.isEmpty ? '?' : a.name.characters.first.toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Sx.textPrimary, shape: BoxShape.circle),
            child: Text(
              initial,
              style: Sx.ui(size: 34, weight: FontWeight.w700, color: Sx.canvas),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(a.name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Sx.title(22)),
            ),
            IconButton(
              tooltip: 'Mudar nome',
              onPressed: () => _rename(context),
              icon: const Icon(Icons.edit_outlined, size: 18, color: Sx.textSecondary),
            ),
          ],
        ),
        Text(
          a.email ?? '',
          textAlign: TextAlign.center,
          style: Sx.ui(size: 13, color: Sx.textSecondary, weight: FontWeight.w400),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_done_outlined, size: 18, color: Sx.textSecondary),
            const SizedBox(width: 8),
            Text(
              'Lista, histórico e avaliações sincronizados',
              style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
            ),
          ],
        ),
        const SizedBox(height: 32),
        SxButton(
          label: 'Sair',
          icon: Icons.logout_rounded,
          kind: SxButtonKind.outline,
          expand: true,
          onTap: () => _signOut(context),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => _delete(context),
          child: Text('Excluir conta', style: Sx.ui(size: 13, color: const Color(0xFFE5484D))),
        ),
      ],
    );
  }
}
