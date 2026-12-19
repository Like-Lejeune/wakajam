import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/voice_prefs.dart';

/// Choix de ce que le guide vocal lit. Enregistré sur le téléphone et sur le compte.
class PreferencesScreen extends StatefulWidget {
  const PreferencesScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends State<PreferencesScreen> {
  VoicePrefs? _prefs;
  bool _shareTrips = false;
  bool _saving = false;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var prefs = await s.store.loadPrefs();
    try {
      prefs = await s.api.getPreferences();
      await s.store.savePrefs(prefs);
    } catch (_) {
      // Hors connexion : on garde la copie locale.
    }
    final consent = await s.store.loadTelemetryConsent();
    if (mounted) {
      setState(() {
        _prefs = prefs;
        _shareTrips = consent ?? false;
      });
    }
  }

  Future<void> _setShareTrips(bool value) async {
    setState(() => _shareTrips = value);
    await s.store.saveTelemetryConsent(value);
    s.recorder.enabled = value;
    try {
      await s.api.putConsents(telemetry: value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Choix enregistré sur le téléphone ; il sera envoyé au retour du réseau.'),
        ));
      }
    }
  }

  /// Catégories effectivement lues, pour l'affichage des interrupteurs.
  Set<String> _effective(VoicePrefs p) {
    if (p.enabledCategories.isNotEmpty) return p.enabledCategories;
    return p.detailLevel == DetailLevel.complet
        ? categoryLabels.keys.toSet()
        : VoicePrefs.defaultStandard;
  }

  void _toggle(String category, bool on) {
    final p = _prefs!;
    final set = {..._effective(p)};
    on ? set.add(category) : set.remove(category);
    setState(() => _prefs = p.copyWith(enabledCategories: set));
  }

  Future<void> _save() async {
    final p = _prefs;
    if (p == null) return;
    setState(() => _saving = true);
    await s.store.savePrefs(p);
    var synced = true;
    try {
      await s.api.putPreferences(p);
    } catch (_) {
      synced = false;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(synced
          ? 'Préférences enregistrées'
          : 'Enregistrées sur le téléphone, synchronisation au retour du réseau'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = _prefs;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guide vocal'),
        actions: [
          TextButton(onPressed: p == null || _saving ? null : _save, child: const Text('Enregistrer')),
        ],
      ),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                SwitchListTile(
                  title: const Text('Partager mes trajets pour améliorer la carte'),
                  subtitle: const Text('Uniquement sur les axes de voyage, regroupés et anonymes.'),
                  value: _shareTrips,
                  onChanged: _setShareTrips,
                ),
                const Divider(),
                const ListTile(title: Text('Niveau de détail')),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<DetailLevel>(
                    segments: const [
                      ButtonSegment(value: DetailLevel.minimal, label: Text('Minimal')),
                      ButtonSegment(value: DetailLevel.standard, label: Text('Standard')),
                      ButtonSegment(value: DetailLevel.complet, label: Text('Complet')),
                    ],
                    selected: {p.detailLevel},
                    onSelectionChanged: (sel) =>
                        setState(() => _prefs = p.copyWith(detailLevel: sel.first)),
                  ),
                ),
                const ListTile(
                  dense: true,
                  leading: Icon(Icons.shield_outlined),
                  title: Text('Les dangers et les excès de vitesse sont toujours annoncés.'),
                ),
                if (p.detailLevel != DetailLevel.minimal) ...[
                  const Divider(),
                  const ListTile(title: Text('Ce que le guide lit')),
                  for (final entry in categoryLabels.entries)
                    if (!VoicePrefs.safetyCategories.contains(entry.key))
                      SwitchListTile(
                        title: Text(entry.value),
                        value: _effective(p).contains(entry.key),
                        onChanged: (on) => _toggle(entry.key, on),
                      ),
                ],
              ],
            ),
    );
  }
}
