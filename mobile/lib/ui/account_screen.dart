import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_services.dart';
import '../data/api_client.dart';
import '../domain/phone.dart';
import 'common.dart';
import 'delete_account_screen.dart';
import 'home_screen.dart';
import 'offers_screen.dart';
import 'onboarding_screen.dart';
import 'preferences_screen.dart';
import 'terms_sheet.dart';
import 'verify_phone_screen.dart';

/// Mon compte : identité, flotte, accords de partage, réglages, déconnexion et suppression.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Account? _account;
  List<FleetMembership> _fleets = const [];
  List<ActivePlan> _plans = const [];
  bool _trips = false;
  bool _score = false;
  bool _loading = true;
  String? _error;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final localConsent = await s.store.loadTelemetryConsent();
    try {
      final account = await s.api.me();
      final consents = await s.api.consents();
      final fleets = await s.api.myFleets();
      final plans = await s.api.activePlans();
      if (!mounted) return;
      setState(() {
        _account = account;
        _trips = localConsent ?? consents.telemetry;
        _score = consents.scoreSharing;
        _fleets = fleets;
        _plans = plans;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _trips = localConsent ?? false;
          _error = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  /// Le score se calcule à partir des trajets : l'un ne va pas sans l'autre.
  Future<void> _setConsents({required bool trips, required bool score}) async {
    final tripsBefore = _trips;
    final scoreBefore = _score;
    setState(() {
      _trips = trips;
      _score = score;
    });
    try {
      await s.api.putConsents(telemetry: trips, scoreSharing: score);
      await s.store.saveTelemetryConsent(trips);
      s.recorder.enabled = trips;
    } catch (e) {
      if (!mounted) return;
      if (!trips) {
        // Refus de partager : respecté tout de suite sur ce téléphone, le compte suivra au retour du réseau
        await s.store.saveTelemetryConsent(false);
        s.recorder.enabled = false;
        _toast('Plus rien ne sera enregistré. Le compte sera mis à jour au retour du réseau.');
        return;
      }
      setState(() {
        _trips = tripsBefore;
        _score = scoreBefore;
      });
      _toast(errorText(e));
    }
  }

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: _account?.fullName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nom et prénom'),
        content: TextField(controller: ctrl, autofocus: true, textCapitalization: TextCapitalization.words),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.of(context).pop(ctrl.text.trim()), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (name == null || name.length < 2) return;
    try {
      final a = await s.api.updateName(name);
      if (mounted) setState(() => _account = a);
    } catch (e) {
      if (mounted) _toast(errorText(e));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _leave(FleetMembership f) async {
    final ok = await _confirm(
        'Quitter ${f.name} ?', 'Vous perdez le Premium offert par la flotte. Seul un gestionnaire pourra vous rajouter.', 'Quitter');
    if (!ok) return;
    try {
      await s.api.leaveFleet(f.id, _account!.id);
      await _load();
    } catch (e) {
      if (mounted) _toast(errorText(e));
    }
  }

  Future<void> _logout() async {
    await s.recorder.flush();
    final waiting = await s.store.pendingPointCount() > 0 || (await s.store.pendingReports()).isNotEmpty;
    if (!mounted) return;
    final ok = await _confirm(
      'Se déconnecter ?',
      waiting
          ? 'Des trajets ou signalements n\'ont pas encore été envoyés : ils seront effacés. '
              'Reconnectez-vous à internet avant, si vous voulez les garder.'
          : 'Les axes téléchargés restent sur le téléphone.',
      'Se déconnecter',
    );
    if (!ok) return;
    await s.signOut(sendPending: false);
    if (mounted) openLogin(context, s);
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = _account;
    return Scaffold(
      appBar: AppBar(title: const Text('Mon compte')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (_loading && a == null) const LinearProgressIndicator(),
          if (_error != null)
            WakaCard(
              padding: EdgeInsets.zero,
              child: CheckRow(state: CheckState.problem, title: _error!, action: 'Réessayer', onAction: _load),
            ),
          if (a != null)
            WakaCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  ListTile(
                    title: Text(a.fullName ?? 'Sans nom',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    subtitle: Text(formatPhone(a.phone)),
                    trailing: IconButton(tooltip: 'Modifier le nom', icon: const Icon(Icons.edit_outlined), onPressed: _editName),
                  ),
                  if (a.phoneVerified)
                    const CheckRow(state: CheckState.ok, title: 'Numéro vérifié')
                  else
                    CheckRow(
                      state: CheckState.info,
                      title: 'Numéro non vérifié',
                      subtitle: 'Nécessaire pour rejoindre une flotte. Un bip gratuit suffit.',
                      action: 'Vérifier',
                      onAction: () => _push(VerifyPhoneScreen(api: s.api)),
                    ),
                ],
              ),
            ),
          if (_fleets.isNotEmpty) ...[
            const SectionTitle('Ma flotte'),
            WakaCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final f in _fleets)
                    ListTile(
                      leading: const Icon(Icons.directions_bus_outlined),
                      title: Text(f.name),
                      subtitle: Text(f.roleLabel),
                      trailing: f.isOwner ? null : TextButton(onPressed: () => _leave(f), child: const Text('Quitter')),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('Confidentialité'),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Partager mes trajets'),
                  subtitle: const Text('Seulement sur les axes de voyage, pour garder la carte à jour.'),
                  value: _trips,
                  onChanged: _loading ? null : (v) => _setConsents(trips: v, score: v && _score),
                ),
                SwitchListTile(
                  title: const Text('Partager mon score avec ma flotte'),
                  subtitle: Text(_trips
                      ? 'Votre employeur voit vos excès, vos freinages et votre score du mois.'
                      : 'Demande aussi le partage des trajets.'),
                  value: _score,
                  onChanged: _loading || a == null ? null : (v) => _setConsents(trips: v || _trips, score: v),
                ),
              ],
            ),
          ),
          const SectionTitle('Mon offre'),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: const Icon(Icons.workspace_premium_outlined),
              title: Text(_plans.isEmpty ? 'WakaJam gratuit' : _plans.first.name),
              subtitle: Text(_plans.isEmpty
                  ? 'Guidage et alertes de sécurité inclus.'
                  : _plans.first.fleetName != null
                      ? 'Offert par ${_plans.first.fleetName}'
                      : 'Jusqu\'au ${dateFr(_plans.first.endsAt)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(OffersScreen(services: s)),
            ),
          ),
          const SectionTitle('Réglages'),
          WakaCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _link(Icons.record_voice_over_outlined, 'Guide vocal', () => _push(PreferencesScreen(services: s))),
                _link(
                  Icons.phonelink_setup_outlined,
                  'Préparer ce téléphone',
                  () => _push(OnboardingScreen(
                    services: s,
                    initialPage: 1,
                    onDone: (c) => Navigator.of(c).pop(),
                  )),
                ),
                _link(Icons.description_outlined, 'Conditions d\'utilisation', () => showTermsSheet(context)),
                _link(Icons.mail_outline, 'Nous écrire', () async {
                  var ok = false;
                  try {
                    ok = await launchUrl(Uri(scheme: 'mailto', path: contactEmail));
                  } catch (_) {}
                  if (!ok && mounted) _toast('Écrivez-nous à $contactEmail');
                }),
              ],
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            label: const Text('Se déconnecter'),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error, minimumSize: const Size.fromHeight(48)),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => DeleteAccountScreen(services: s, ownsFleet: _fleets.any((f) => f.isOwner))),
            ),
            child: const Text('Supprimer mon compte'),
          ),
        ],
      ),
    );
  }

  Widget _link(IconData icon, String title, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}
