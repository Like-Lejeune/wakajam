import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api_client.dart';
import '../domain/phone.dart';

/// Ouvre le composeur avec le numéro à biper. Remplaçable dans les tests.
typedef Dialer = Future<bool> Function(String number);

Future<bool> openDialer(String number) => launchUrl(Uri(scheme: 'tel', path: number));

/// Demande de bip : « appelez ce numéro depuis votre puce, l'appel est coupé, c'est gratuit ».
/// Interroge le serveur toutes les quelques secondes et appelle [onConfirmed] dès réception.
class BipPanel extends StatefulWidget {
  const BipPanel({
    super.key,
    required this.api,
    required this.check,
    required this.onConfirmed,
    required this.onRestart,
    this.dialer = openDialer,
    this.pollEvery = const Duration(seconds: 3),
  });

  final ApiClient api;
  final BipCheck check;
  final VoidCallback onConfirmed;

  /// La vérification a expiré : en demander une nouvelle.
  final VoidCallback onRestart;
  final Dialer dialer;
  final Duration pollEvery;

  @override
  State<BipPanel> createState() => _BipPanelState();
}

class _BipPanelState extends State<BipPanel> {
  Timer? _timer;
  String _state = 'en_attente';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.pollEvery, (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_checking || !mounted) return;
    _checking = true;
    try {
      _update(await widget.api.bipState(widget.check));
    } catch (_) {
      // Réseau coupé : on réessaie au prochain tour
    } finally {
      _checking = false;
    }
  }

  void _update(String state) {
    if (!mounted) return;
    setState(() => _state = state);
    if (state == 'confirmee' || state == 'utilisee') {
      _timer?.cancel();
      widget.onConfirmed();
    } else if (state == 'expiree') {
      _timer?.cancel();
    }
  }

  Future<void> _call() async {
    final ok = await widget.dialer(widget.check.bipNumber);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Composez le ${formatPhone(widget.check.bipNumber)} depuis votre téléphone.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = formatPhone(widget.check.bipNumber);
    if (_state == 'expiree') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Le délai est dépassé, aucun bip n\'a été reçu.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: widget.onRestart, child: const Text('Recommencer')),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Depuis le ${formatPhone(widget.check.phone)}, bipez le :', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              SelectableText(number,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
              const SizedBox(height: 6),
              Text('L\'appel est coupé tout de suite : c\'est gratuit.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _call,
          icon: const Icon(Icons.call),
          label: const Text('Biper maintenant'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.check.bipNumber));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Numéro copié')));
            }
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copier le numéro'),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 10),
            Flexible(child: Text('En attente de votre bip…', style: theme.textTheme.bodySmall)),
          ],
        ),
        if (widget.check.simulation) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: () async {
              try {
                _update(await widget.api.simulateBip(widget.check));
              } catch (_) {}
            },
            child: const Text('Serveur de démonstration : simuler le bip'),
          ),
        ],
      ],
    );
  }
}
