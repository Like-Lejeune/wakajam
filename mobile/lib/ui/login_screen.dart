import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/api_client.dart';
import '../domain/phone.dart';
import 'bip_panel.dart';
import 'terms_sheet.dart';

/// Connexion, inscription et mot de passe oublié.
///
/// Inscription libre : nom et prénom, numéro, mot de passe, conditions acceptées. Le numéro est vérifié
/// plus tard, quand c'est utile (rejoindre une flotte), par un bip gratuit ; un paiement mobile money
/// depuis ce numéro le vérifie aussi. Mot de passe oublié : bip depuis le numéro du compte.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.api,
    required this.onSignedIn,
    this.initialMode = AuthMode.connexion,
    this.dialer = openDialer,
  });

  final ApiClient api;

  /// Appelé une fois le jeton enregistré.
  final void Function(BuildContext context) onSignedIn;
  final AuthMode initialMode;
  final Dialer dialer;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

enum AuthMode { connexion, inscription, oubli }

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();

  late AuthMode _mode = widget.initialMode;
  bool _termsAccepted = false;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  /// Mot de passe oublié : vérification par bip en cours, puis confirmée.
  BipCheck? _bip;
  bool _bipConfirmed = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _setMode(AuthMode mode) => setState(() {
        _mode = mode;
        _bip = null;
        _bipConfirmed = false;
        _error = null;
        _password.clear();
      });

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

  String get _phoneValue => normalizePhone(_phone.text) ?? _phone.text.trim();

  Future<void> _startBip() async {
    await _run(() async {
      final check = await widget.api.startPasswordBip(_phoneValue);
      if (mounted) setState(() => _bip = check);
    });
  }

  Future<void> _submit() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final bool signedIn;
    switch (_mode) {
      case AuthMode.connexion:
        signedIn = await _run(() => widget.api.login(_phoneValue, _password.text));
      case AuthMode.inscription:
        if (!_termsAccepted) {
          setState(() => _error = 'Acceptez les conditions d\'utilisation pour continuer.');
          return;
        }
        signedIn = await _run(() => widget.api.register(
              phone: _phoneValue,
              fullName: _name.text.trim(),
              password: _password.text,
            ));
      case AuthMode.oubli:
        if (_bip == null) {
          await _startBip();
          return;
        }
        if (!_bipConfirmed) return;
        signedIn = await _run(() => widget.api.resetPassword(check: _bip!, newPassword: _password.text));
    }
    if (signedIn && mounted) widget.onSignedIn(context);
  }

  // ---------- Validation ----------

  String? _validatePhone(String? v) => normalizePhone(v ?? '') == null ? phoneHelp : null;

  String? _validateName(String? v) => (v ?? '').trim().length < 2 ? 'Indiquez votre nom et votre prénom' : null;

  String? _validatePassword(String? v) {
    if (_mode == AuthMode.connexion) return (v ?? '').isEmpty ? 'Mot de passe obligatoire' : null;
    return (v ?? '').length < 8 ? '8 caractères au moins' : null;
  }

  // ---------- Affichage ----------

  String get _title => switch (_mode) {
        AuthMode.connexion => 'Connexion',
        AuthMode.inscription => 'Créer un compte',
        AuthMode.oubli => 'Mot de passe oublié',
      };

  String get _subtitle => switch (_mode) {
        AuthMode.connexion => 'Avec votre numéro de téléphone.',
        AuthMode.inscription => 'Gratuit. Le même compte sert pour l\'espace flotte de votre employeur.',
        AuthMode.oubli when _bip == null => 'Prouvez que ce numéro est le vôtre avec un bip gratuit.',
        AuthMode.oubli when !_bipConfirmed => 'Il reste une étape : le bip.',
        AuthMode.oubli => 'Bip reçu. Choisissez votre nouveau mot de passe.',
      };

  String? get _action => switch (_mode) {
        AuthMode.connexion => 'Se connecter',
        AuthMode.inscription => 'Créer mon compte',
        AuthMode.oubli when _bip == null => 'Continuer',
        AuthMode.oubli when _bipConfirmed => 'Changer le mot de passe',
        AuthMode.oubli => null, // pendant le bip, le panneau a son propre bouton
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final action = _action;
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
                      ..._fields(),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                      ],
                      if (action != null) ...[
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                          child: _busy
                              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : Text(action),
                        ),
                      ],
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

  List<Widget> _fields() {
    if (_mode == AuthMode.oubli && _bip != null) {
      if (!_bipConfirmed) {
        return [
          BipPanel(
            key: ValueKey(_bip!.checkId),
            api: widget.api,
            check: _bip!,
            dialer: widget.dialer,
            onConfirmed: () => setState(() => _bipConfirmed = true),
            onRestart: () => setState(() => _bip = null),
          ),
        ];
      }
      return [_passwordField('Nouveau mot de passe')];
    }
    return [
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
  }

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

  List<Widget> _links() => switch (_mode) {
        AuthMode.connexion => [
            TextButton(
                onPressed: () => _setMode(AuthMode.inscription),
                child: const Text('Pas encore de compte ? Créer un compte')),
            TextButton(onPressed: () => _setMode(AuthMode.oubli), child: const Text('Mot de passe oublié')),
          ],
        _ => [
            TextButton(
                onPressed: () => _setMode(AuthMode.connexion), child: const Text('J\'ai déjà un compte : me connecter')),
          ],
      };
}
