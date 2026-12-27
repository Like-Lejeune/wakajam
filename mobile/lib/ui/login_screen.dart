import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../domain/phone.dart';
import 'terms_sheet.dart';

/// Connexion, inscription (identification minimale) et mot de passe oublié.
///
/// Inscription : nom et prénom, numéro de téléphone prouvé par un code SMS, mot de passe,
/// conditions acceptées. Le même compte sert dans l'espace flotte du site.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.onSignedIn, this.initialMode = AuthMode.connexion});

  final ApiClient api;

  /// Appelé une fois le jeton enregistré.
  final void Function(BuildContext context) onSignedIn;
  final AuthMode initialMode;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum AuthMode { connexion, inscription, oubli }

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();

  late AuthMode _mode = widget.initialMode;
  bool _termsAccepted = false;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  /// Numéro auquel le code a été envoyé ; non nul = étape « saisir le code ».
  String? _codeSentTo;
  String? _debugCode;
  int _resendLeft = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _phone, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setMode(AuthMode mode) {
    _timer?.cancel();
    setState(() {
      _mode = mode;
      _codeSentTo = null;
      _debugCode = null;
      _error = null;
      _code.clear();
      _password.clear();
    });
  }

  /// Lance l'appel ; renvoie vrai s'il a réussi (sinon l'erreur est affichée).
  Future<bool> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      return true;
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = 'Le serveur ne répond pas. Vérifiez votre connexion internet.');
    } catch (e) {
      if (mounted) setState(() => _error = 'Connexion impossible. Vérifiez votre connexion internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  void _startCountdown(Duration d) {
    _timer?.cancel();
    setState(() => _resendLeft = d.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendLeft = _resendLeft > 0 ? _resendLeft - 1 : 0);
      if (_resendLeft == 0) t.cancel();
    });
  }

  Future<bool> _sendCode() => _run(() async {
        final res = await widget.api.requestCode(
          _codeSentTo ?? normalizePhone(_phone.text) ?? _phone.text.trim(),
          purpose: _mode == AuthMode.inscription ? 'inscription' : 'mot_de_passe',
        );
        if (!mounted) return;
        setState(() {
          _codeSentTo = res.phone;
          _debugCode = res.debugCode;
          _code.clear();
        });
        _startCountdown(res.resendIn);
      });

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final bool signedIn;
    switch (_mode) {
      case AuthMode.connexion:
        signedIn = await _run(() => widget.api.login(normalizePhone(_phone.text) ?? _phone.text.trim(), _password.text));
      case AuthMode.inscription:
        if (_codeSentTo == null) {
          if (!_termsAccepted) {
            setState(() => _error = 'Acceptez les conditions d\'utilisation pour continuer.');
            return;
          }
          await _sendCode();
          return;
        }
        signedIn = await _run(() => widget.api.register(
              phone: _codeSentTo!,
              fullName: _name.text.trim(),
              password: _password.text,
              code: _code.text.trim(),
            ));
      case AuthMode.oubli:
        if (_codeSentTo == null) {
          await _sendCode();
          return;
        }
        signedIn = await _run(() => widget.api.resetPassword(
              phone: _codeSentTo!,
              code: _code.text.trim(),
              newPassword: _password.text,
            ));
    }
    if (signedIn && mounted) widget.onSignedIn(context);
  }

  // ---------- Validation ----------

  String? _validatePhone(String? v) => normalizePhone(v ?? '') == null ? phoneHelp : null;

  String? _validateName(String? v) {
    final s = (v ?? '').trim();
    if (s.length < 2) return 'Indiquez votre nom et votre prénom';
    return null;
  }

  String? _validatePassword(String? v) {
    if (_mode == AuthMode.connexion) return (v ?? '').isEmpty ? 'Mot de passe obligatoire' : null;
    return (v ?? '').length < 8 ? '8 caractères au moins' : null;
  }

  String? _validateCode(String? v) =>
      RegExp(r'^\d{6}$').hasMatch((v ?? '').trim()) ? null : 'Le code reçu par SMS a 6 chiffres';

  // ---------- Affichage ----------

  String get _title => switch (_mode) {
        AuthMode.connexion => 'Connexion',
        AuthMode.inscription => _codeSentTo == null ? 'Créer un compte' : 'Vérifier votre numéro',
        AuthMode.oubli => 'Mot de passe oublié',
      };

  String get _action => switch (_mode) {
        AuthMode.connexion => 'Se connecter',
        AuthMode.inscription => _codeSentTo == null ? 'Recevoir le code par SMS' : 'Créer mon compte',
        AuthMode.oubli => _codeSentTo == null ? 'Recevoir le code par SMS' : 'Changer le mot de passe',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final codeStep = _codeSentTo != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Image.asset(
                        theme.brightness == Brightness.dark
                            ? 'assets/brand/wakajam-logo-sombre.png'
                            : 'assets/brand/wakajam-logo.png',
                        height: 48,
                        semanticLabel: 'WakaJam',
                      ),
                      const SizedBox(height: 28),
                      Text(_title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(_subtitle, style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor)),
                      const SizedBox(height: 24),
                      if (!codeStep) ..._identityFields(),
                      if (codeStep) ..._codeFields(theme),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_action),
                      ),
                      const SizedBox(height: 12),
                      ..._links(),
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

  String get _subtitle => switch (_mode) {
        AuthMode.connexion => 'Avec votre numéro de téléphone.',
        AuthMode.inscription when _codeSentTo == null =>
          'Votre numéro sera vérifié par SMS. Le même compte sert pour l\'espace flotte.',
        AuthMode.inscription || AuthMode.oubli when _codeSentTo != null =>
          'Code envoyé par SMS au ${formatPhone(_codeSentTo!)}.',
        _ => 'Recevez un code par SMS pour choisir un nouveau mot de passe.',
      };

  List<Widget> _identityFields() => [
        if (_mode == AuthMode.inscription) ...[
          TextFormField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.next,
            validator: _validateName,
            decoration: const InputDecoration(labelText: 'Nom et prénom', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
        ],
        TextFormField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          textInputAction: TextInputAction.next,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
          validator: _validatePhone,
          decoration: const InputDecoration(
            labelText: 'Numéro de téléphone',
            hintText: '6XX XX XX XX',
            prefixIcon: Icon(Icons.phone_outlined),
            border: OutlineInputBorder(),
          ),
        ),
        if (_mode != AuthMode.oubli) ...[
          const SizedBox(height: 14),
          _passwordField(_mode == AuthMode.connexion ? 'Mot de passe' : 'Choisissez un mot de passe'),
        ],
        if (_mode == AuthMode.inscription) ...[
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _termsAccepted,
            onChanged: (v) => setState(() => _termsAccepted = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('J\'accepte les conditions d\'utilisation'),
            subtitle: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => showTermsSheet(context),
                child: const Text('Lire le résumé'),
              ),
            ),
          ),
        ],
      ];

  Widget _passwordField(String label) => TextFormField(
        controller: _password,
        obscureText: !_showPassword,
        autofillHints: [_mode == AuthMode.connexion ? AutofillHints.password : AutofillHints.newPassword],
        validator: _validatePassword,
        onFieldSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: label,
          helperText: _mode == AuthMode.connexion ? null : '8 caractères au moins',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: _showPassword ? 'Masquer' : 'Afficher',
            icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
      );

  List<Widget> _codeFields(ThemeData theme) => [
        TextFormField(
          controller: _code,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.w700),
          validator: _validateCode,
          onChanged: (v) {
            if (v.length == 6 && _mode == AuthMode.inscription) _submit();
          },
          decoration: const InputDecoration(labelText: 'Code à 6 chiffres', border: OutlineInputBorder()),
        ),
        if (_debugCode != null) ...[
          const SizedBox(height: 6),
          Text('Serveur de démonstration : code $_debugCode',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary)),
        ],
        if (_mode == AuthMode.oubli) ...[
          const SizedBox(height: 14),
          _passwordField('Nouveau mot de passe'),
        ],
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _busy || _resendLeft > 0 ? null : _sendCode,
              child: Text(_resendLeft > 0 ? 'Renvoyer le code (${_resendLeft}s)' : 'Renvoyer le code'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _codeSentTo = null;
                        _error = null;
                        _code.clear();
                      }),
              child: const Text('Changer de numéro'),
            ),
          ],
        ),
      ];

  List<Widget> _links() => switch (_mode) {
        AuthMode.connexion => [
            TextButton(onPressed: () => _setMode(AuthMode.inscription), child: const Text('Pas encore de compte ? Créer un compte')),
            TextButton(onPressed: () => _setMode(AuthMode.oubli), child: const Text('Mot de passe oublié')),
          ],
        _ => [
            TextButton(onPressed: () => _setMode(AuthMode.connexion), child: const Text('J\'ai déjà un compte : me connecter')),
          ],
      };
}
