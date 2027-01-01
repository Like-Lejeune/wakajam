import 'package:flutter/material.dart';

import '../data/api_client.dart';
import 'bip_panel.dart';

/// « Vérifier mon numéro » : nécessaire pour rejoindre la flotte de son employeur.
/// Gratuit : un bip vers le numéro WakaJam. Un paiement mobile money depuis son numéro le vérifie aussi.
class VerifyPhoneScreen extends StatefulWidget {
  const VerifyPhoneScreen({super.key, required this.api, this.dialer = openDialer});

  final ApiClient api;
  final Dialer dialer;

  @override
  State<VerifyPhoneScreen> createState() => _VerifyPhoneScreenState();
}

class _VerifyPhoneScreenState extends State<VerifyPhoneScreen> {
  BipCheck? _check;
  bool _done = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _check = null;
    });
    try {
      final check = await widget.api.startPhoneVerification();
      if (mounted) setState(() => _check = check);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 409) {
        setState(() => _done = true); // déjà vérifié
      } else {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Connexion impossible. Vérifiez votre connexion internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Vérifier mon numéro')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (_done) ...[
              Icon(Icons.verified, size: 56, color: theme.colorScheme.primary),
              const SizedBox(height: 12),
              Text('Votre numéro est vérifié.', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'Votre employeur peut maintenant vous ajouter à sa flotte avec ce numéro.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Terminé')),
            ] else ...[
              const Text(
                'Pour rejoindre la flotte de votre employeur, prouvez que ce numéro est bien le vôtre. '
                'Un simple bip suffit, sans frais.',
              ),
              const SizedBox(height: 20),
              if (_busy) const Center(child: CircularProgressIndicator()),
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _start, child: const Text('Réessayer')),
              ],
              if (_check != null)
                BipPanel(
                  key: ValueKey(_check!.checkId),
                  api: widget.api,
                  check: _check!,
                  dialer: widget.dialer,
                  onConfirmed: () => setState(() => _done = true),
                  onRestart: _start,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
