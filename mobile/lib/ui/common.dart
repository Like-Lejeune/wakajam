import 'package:flutter/material.dart';

import '../data/api_client.dart';

const contactEmail = 'contact@psikalab.space';

/// « 3000 » → « 3 000 FCFA ».
String xaf(int amount) {
  final s = amount.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('\u00A0');
    b.write(s[i]);
  }
  return '$b\u00A0FCFA';
}

String dateFr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}'
    ' à ${d.hour.toString().padLeft(2, '0')}h${d.minute.toString().padLeft(2, '0')}';

/// Message lisible pour une erreur d'appel : celui du serveur, sinon un problème de connexion.
String errorText(Object e) =>
    e is ApiException ? e.message : 'Connexion impossible. Vérifiez votre connexion internet.';

/// Carte blanche à bord fin, commune aux écrans hors conduite.
class WakaCard extends StatelessWidget {
  const WakaCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color});

  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Material(
      color: color ?? (dark ? const Color(0xFF262D2A) : Colors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      );
}

enum CheckState { ok, waiting, problem, info }

/// Ligne de contrôle : une icône d'état, ce qui est vérifié, et l'action pour corriger.
class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.state, required this.title, this.subtitle, this.action, this.onAction});

  final CheckState state;
  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: switch (state) {
        CheckState.ok => Icon(Icons.check_circle, color: scheme.primary),
        CheckState.waiting =>
          const SizedBox(width: 24, height: 24, child: Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2))),
        CheckState.problem => Icon(Icons.error, color: scheme.error),
        CheckState.info => Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
      },
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: action == null ? null : TextButton(onPressed: onAction, child: Text(action!)),
    );
  }
}
