import 'package:flutter/material.dart';

import '../app_services.dart';
import 'common.dart';
import 'home_screen.dart';

/// Suppression définitive du compte, confirmée par le mot de passe.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key, required this.services, this.ownsFleet = false});

  final AppServices services;
  final bool ownsFleet;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.services.api.deleteAccount(_password.text);
      await widget.services.signOut(sendPending: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Votre compte est supprimé.')));
      openLogin(context, widget.services);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Supprimer mon compte')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Cette action est définitive.', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          const Text('Effacés : votre nom, votre numéro, vos trajets, vos réglages et votre abonnement en cours, sans remboursement.'),
          const SizedBox(height: 12),
          const Text('Gardés sans votre nom : les dangers que vous avez signalés, et les paiements, pour notre comptabilité.'),
          if (widget.ownsFleet) ...[
            const SizedBox(height: 12),
            Text(
              'Vous êtes propriétaire d\'une flotte. Elle passera à un gestionnaire s\'il y en a un ; sinon elle sera fermée '
              'et vos chauffeurs perdront leur Premium.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          TextField(
            controller: _password,
            obscureText: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Votre mot de passe',
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: _busy || _password.text.isEmpty ? null : _delete,
            child: Text(_busy ? 'Suppression…' : 'Supprimer définitivement'),
          ),
        ],
      ),
    );
  }
}
