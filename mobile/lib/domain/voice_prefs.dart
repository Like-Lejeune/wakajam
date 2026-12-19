enum DetailLevel { minimal, standard, complet }

const Map<String, String> categoryLabels = {
  'limitation_vitesse': 'Limitations de vitesse',
  'virage': 'Virages',
  'pont': 'Ponts',
  'village': 'Villages et zones habitées',
  'ecole': 'Écoles',
  'marche': 'Marchés',
  'nid_de_poule': 'Nids-de-poule',
  'chaussee_degradee': 'Chaussée dégradée',
  'danger': 'Dangers signalés',
  'station_service': 'Stations-service',
  'aire_repos': 'Aires de repos',
  'hopital': 'Hôpitaux',
  'gendarmerie': 'Postes de gendarmerie',
  'autre': 'Autres points',
};

/// Ce que le guide vocal lit. Les dangers et les excès de vitesse sont
/// toujours lus, quelles que soient les préférences.
class VoicePrefs {
  const VoicePrefs({
    this.profile = 'voyageur',
    this.detailLevel = DetailLevel.standard,
    this.enabledCategories = const {},
  });

  final String profile;
  final DetailLevel detailLevel;

  /// Vide = sélection par défaut du niveau choisi.
  final Set<String> enabledCategories;

  static const Set<String> safetyCategories = {'danger'};

  static const Set<String> defaultStandard = {
    'limitation_vitesse',
    'virage',
    'pont',
    'village',
    'ecole',
    'marche',
    'nid_de_poule',
    'chaussee_degradee',
    'danger',
  };

  bool isSafety(String category) => safetyCategories.contains(category);

  bool shouldRead(String category) {
    if (isSafety(category)) return true;
    return switch (detailLevel) {
      DetailLevel.minimal => false,
      DetailLevel.standard =>
        (enabledCategories.isEmpty ? defaultStandard : enabledCategories).contains(category),
      DetailLevel.complet => enabledCategories.isEmpty || enabledCategories.contains(category),
    };
  }

  VoicePrefs copyWith({String? profile, DetailLevel? detailLevel, Set<String>? enabledCategories}) =>
      VoicePrefs(
        profile: profile ?? this.profile,
        detailLevel: detailLevel ?? this.detailLevel,
        enabledCategories: enabledCategories ?? this.enabledCategories,
      );

  factory VoicePrefs.fromJson(Map<String, dynamic> j) => VoicePrefs(
        profile: (j['profile'] as String?) ?? 'voyageur',
        detailLevel: DetailLevel.values.firstWhere(
          (d) => d.name == j['detail_level'],
          orElse: () => DetailLevel.standard,
        ),
        enabledCategories: ((j['enabled_categories'] as List?) ?? const [])
            .map((e) => e as String)
            .toSet(),
      );

  Map<String, dynamic> toJson() => {
        'profile': profile,
        'detail_level': detailLevel.name,
        'enabled_categories': enabledCategories.toList(),
      };
}
