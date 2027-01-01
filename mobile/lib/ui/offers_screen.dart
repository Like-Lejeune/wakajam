import 'dart:async';

import 'package:flutter/material.dart';

import '../app_services.dart';
import '../data/api_client.dart';
import '../domain/phone.dart';
import 'common.dart';

/// Mon offre : ce qui est actif, et l'achat du Premium par mobile money.
///
/// L'achat n'apparaît que si cette version l'autorise (voir `paymentsInApp`) ET si le serveur a au moins
/// un moyen de paiement ouvert. Sinon l'écran montre seulement l'offre en cours, sans prix ni lien.
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, required this.services, this.pollEvery = const Duration(seconds: 3)});

  final AppServices services;
  final Duration pollEvery;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  static const _providerNames = {
    'mtn_momo': 'MTN MoMo',
    'orange_money': 'Orange Money',
    'simulation': 'Simulation (essai, sans argent)',
  };

  /// Au-delà, on arrête d'interroger le serveur : le paiement peut encore aboutir plus tard.
  static const _giveUpAfter = Duration(minutes: 3);

  List<ActivePlan> _active = const [];
  List<DriverPlan> _plans = const [];
  List<String> _providers = const [];
  final _phone = TextEditingController();
  String? _plan;
  String? _provider;
  PaymentInfo? _payment;
  bool _slow = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Timer? _timer;
  DateTime? _startedAt;

  AppServices get s => widget.services;
  bool get _canBuy => s.paymentsOpen && _providers.isNotEmpty && _plans.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final active = await s.api.activePlans();
      var providers = const <String>[];
      var plans = const <DriverPlan>[];
      if (s.paymentsOpen) {
        providers = await s.api.paymentProviders();
        plans = await s.api.driverPlans();
        if (_phone.text.isEmpty) _phone.text = formatPhone((await s.api.me()).phone);
      }
      if (!mounted) return;
      setState(() {
        _active = active;
        _providers = providers;
        _plans = plans;
        _plan ??= plans.isEmpty ? null : plans.last.code;
        _provider ??= providers.isEmpty ? null : providers.first;
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pay() async {
    final phone = normalizePhone(_phone.text);
    if (phone == null) {
      setState(() => _error = 'Numéro qui paie : $phoneHelp');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _payment = null;
      _slow = false;
    });
    try {
      final p = await s.api.checkout(planCode: _plan!, provider: _provider!, phone: phone);
      if (!mounted) return;
      _startedAt = DateTime.now();
      setState(() => _payment = p);
      if (p.pending) _timer = Timer.periodic(widget.pollEvery, (_) => _poll());
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _poll() async {
    final current = _payment;
    if (current == null) return;
    try {
      final p = await s.api.payment(current.id);
      if (!mounted) return;
      if (!p.pending) {
        _timer?.cancel();
        setState(() => _payment = p);
        if (p.succeeded) await _load();
        return;
      }
    } catch (_) {
      // Réseau coupé : on réessaie au prochain tour
    }
    if (mounted && DateTime.now().difference(_startedAt!) > _giveUpAfter) {
      _timer?.cancel();
      setState(() => _slow = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Tant qu'un paiement n'est pas tranché, on ne peut pas en lancer un second
    final waiting = _payment?.pending ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon offre')),
      body: _loading && _active.isEmpty && _plans.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              children: [
                if (_active.isEmpty)
                  const WakaCard(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: CheckRow(
                      state: CheckState.ok,
                      title: 'WakaJam gratuit',
                      subtitle: 'Guidage vocal, alertes de sécurité et signalements, sans limite de temps.',
                    ),
                  ),
                for (final p in _active) ...[
                  WakaCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: CheckRow(
                      state: CheckState.ok,
                      title: p.name,
                      subtitle: p.fleetName != null ? 'Offert par ${p.fleetName}' : 'Actif jusqu\'au ${dateFr(p.endsAt)}',
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_canBuy) ..._buy(theme, waiting),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  if (!_canBuy) TextButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ],
            ),
    );
  }

  List<Widget> _buy(ThemeData theme, bool waiting) {
    final selected = _plans.firstWhere((p) => p.code == _plan, orElse: () => _plans.last);
    return [
      const SectionTitle('Passer au Premium'),
      const Text('Gardez tous les axes sur le téléphone, prêts sans internet. La version gratuite en garde un à la fois.'),
      const SizedBox(height: 12),
      for (final p in _plans) ...[
        WakaCard(
          padding: EdgeInsets.zero,
          color: p.code == _plan ? theme.colorScheme.primaryContainer : null,
          child: ListTile(
            leading: Icon(p.code == _plan ? Icons.radio_button_checked : Icons.radio_button_off),
            title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: Text(xaf(p.priceXaf), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            onTap: waiting ? null : () => setState(() => _plan = p.code),
          ),
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 8),
      if (_providers.length > 1) ...[
        Wrap(
          spacing: 8,
          children: [
            for (final p in _providers)
              ChoiceChip(
                label: Text(_providerNames[p] ?? p),
                selected: p == _provider,
                onSelected: waiting ? null : (_) => setState(() => _provider = p),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ] else ...[
        Text('Paiement par ${_providerNames[_provider] ?? _provider}'),
        const SizedBox(height: 12),
      ],
      TextField(
        controller: _phone,
        enabled: !waiting,
        keyboardType: TextInputType.phone,
        decoration: const InputDecoration(labelText: 'Numéro qui paie', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      Text('Sans renouvellement automatique : vous repayez quand vous voulez.', style: theme.textTheme.bodySmall),
      const SizedBox(height: 16),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _busy || waiting ? null : _pay,
        child: Text(waiting ? 'En attente de votre validation…' : 'Payer ${xaf(selected.priceXaf)}'),
      ),
      if (_payment case final p?) ...[
        const SizedBox(height: 12),
        WakaCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: p.succeeded
              ? CheckRow(
                  state: CheckState.ok,
                  title: 'Paiement reçu, merci',
                  subtitle: p.endsAt == null ? null : 'Premium actif jusqu\'au ${dateFr(p.endsAt!)}',
                )
              : p.pending
                  ? CheckRow(
                      state: _slow ? CheckState.info : CheckState.waiting,
                      title: _slow ? 'Toujours pas de confirmation' : 'Validez sur votre téléphone',
                      subtitle: _slow
                          ? 'Ne payez pas une seconde fois : vérifiez de nouveau dans un moment.'
                          : p.instructions ?? 'Entrez votre code secret mobile money.',
                      action: _slow ? 'Vérifier' : null,
                      onAction: _poll,
                    )
                  : CheckRow(
                      state: CheckState.problem,
                      title: 'Paiement non abouti',
                      subtitle: p.failureReason ?? 'Le paiement a été refusé.',
                    ),
        ),
      ],
    ];
  }
}
