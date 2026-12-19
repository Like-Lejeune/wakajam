# Charte WakaJam

Logo retenu : **piste C, le « J-chemin »**. Le « J » de Jam est une route avec sa ligne médiane.
« Waka » (pidgin camerounais : marcher, voyager) + « Jam » (fulfulde : la paix) = voyager en paix.

Planche de référence (logos, charte, écran de conduite) : la planche de design « WakaJam — logos et charte graphique ».

## Fichiers

| Fichier | Usage |
| --- | --- |
| `logos/wakajam-logo.svg` / `.png` | Fonds clairs (Brume, blanc) : « Waka » Asphalte, « Jam » Latérite, tirets Balise |
| `logos/wakajam-logo-sombre.svg` / `.png` | Fond Asphalte : « Waka » Brume, « Jam » Balise |
| `logos/wakajam-logo-foret.svg` / `.png` | Fond Forêt : « Waka » Brume, « Jam » Balise |
| `logos/wakajam-icone.svg` + PNG 1024, 512, 192, 180, 32 | Icône principale (Forêt), favicon, réseaux sociaux |
| `logos/wakajam-icone-laterite.svg`, `wakajam-icone-nuit.svg` | Variantes |
| `logos/wakajam-icone-app-source.png`, `wakajam-icone-app-premier-plan.png` | Icône Android (carré plein + premier plan adaptatif) |

Les SVG du logo ont le texte converti en tracés : ils s'affichent partout sans la police.
Pour les régénérer : `python brand/scripts/make_logos.py <sora-800.woff2 ou .ttf> brand/logos`
(dépendances : `fonttools brotli cairosvg`).

## Couleurs

| Nom | Hex | Usage |
| --- | --- | --- |
| Forêt | `#0E5A3A` | Couleur principale : fonds, boutons, icône |
| Latérite | `#C4521C` | Accent : « Jam », excès de vitesse, erreurs |
| Balise | `#F2B705` | Panneaux, alertes, ligne médiane ; jamais en texte sur fond clair |
| Asphalte | `#1D2321` | Texte, mode nuit |
| Brume | `#F6F4EE` | Fonds clairs |
| Gris route | `#5B625F` | Texte secondaire |

Contrastes : blanc sur Forêt 8,3:1 · blanc sur Latérite 6,2:1 · Asphalte sur Balise 8,8:1.

## Typographie

- **Sora** (700, 800) : titres, logo, chiffres de conduite.
- **Inter** (400, 500, 600) : texte et interface.

Les deux sont sous licence SIL Open Font License : usage commercial libre, licence à joindre si on redistribue les fichiers.

## Règles d'usage

- Zone de protection : la hauteur du « W » tout autour.
- Taille minimale : icône 24 px, logo complet 96 px de large.
- Ne pas déformer, incliner ni recolorer ; pas de dégradé ni d'ombre.
- Sur photo : toujours dans un bandeau Forêt ou Asphalte.
