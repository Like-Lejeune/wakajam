/// Extrémités d'un axe, lues dans son nom : « Yaoundé – Douala (N3) » → Yaoundé, Douala.
/// Null si le nom n'a pas cette forme : on affiche alors « Sens aller » et « Sens retour ».
({String from, String to})? axisEnds(String name) {
  final clean = name.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
  final parts = clean.split(RegExp(r'\s*[–—→]\s*|\s+-\s+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (parts.length < 2) return null;
  return (from: parts.first, to: parts.last);
}
