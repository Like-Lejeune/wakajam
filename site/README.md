# Site vitrine WakaJam

Site statique bilingue (français `/`, anglais `/en/`). Aucun serveur d'application, aucune base de données, aucun traceur : de simples fichiers HTML, CSS et JavaScript.

## Contenu du dossier

| Chemin | Rôle |
|---|---|
| `config.json` | Domaine du site, lien Google Play, e-mail et WhatsApp de contact |
| `src/page.html` | Gabarit commun : `<head>`, métadonnées, partage, favicon |
| `src/fr.body.html`, `src/en.body.html` | Contenu des pages française et anglaise |
| `assets/application.mp4`, `assets/application.jpg` | Film de la vraie application, montré dans le téléphone, et son image d'attente. À refaire quand l'interface change ; les boutons sous le téléphone renvoient aux moments du film (`data-t`, en secondes) |
| `assets/` | Styles, script, logos, polices (Sora et Inter, licence OFL), images de partage, QR code |
| `build.py` | Construit le site dans `public/` |
| `public/` | **Le site prêt à mettre en ligne** (généré, mais versionné pour pouvoir le déposer tel quel) |
| `deploy/nginx-wakajam.conf` | Exemple de configuration nginx pour un VPS |

## Modifier puis reconstruire

1. Modifiez `config.json` et/ou les fichiers de `src/` et `assets/`.
2. Lancez, depuis la racine du dépôt :

   ```bash
   pip install segno        # une seule fois, pour régénérer le QR code
   python site/build.py
   ```

3. Vérifiez en local :

   ```bash
   cd site/public && python -m http.server 8080
   ```

   puis ouvrez http://localhost:8080 et http://localhost:8080/en/.

Ne modifiez pas `public/` à la main : il est écrasé à chaque construction.

## Partage sur les réseaux sociaux

- Chaque page a son titre, son texte et son image (`assets/og-fr.png`, `assets/og-en.png`, 1200 × 630, moins de 300 Ko). L'adresse de l'image change toute seule quand l'image change, pour éviter qu'une ancienne reste affichée.
- Après une mise en ligne, pour forcer Facebook à relire la page : https://developers.facebook.com/tools/debug/ puis « Scrape Again ».

## À confirmer avant la mise en ligne

- **`play_url`** : le lien Google Play suppose l'identifiant d'application `cm.wakajam.wakajam`. Mettez le vrai lien dès que la fiche existe, puis relancez `build.py` : les boutons **et le QR code** sont mis à jour.
- **`site_url`** : `https://wakajam.psikalab.space` est une hypothèse. Il sert aux liens canoniques, au plan du site et aux images de partage.
- **Photo de l'équipe** : la carte « Yves Fouda Ondoa » affiche les initiales « YF ». Pour une photo, déposez `assets/equipe/yves.jpg` et, dans `src/fr.body.html` et `src/en.body.html`, remplacez le `<span>YF</span>` de la `div class="wj-photo"` par `<img src="{{ASSETS}}equipe/yves.jpg" alt="Yves Fouda Ondoa" style="width:100%;height:100%;object-fit:cover;border-radius:16px">`.
- **Formulaire « Sur iPhone ? »** : il ouvre WhatsApp avec un message prérempli vers le numéro de `config.json`. Rien n'est enregistré par le site.
- **Mentions légales** : à ajouter avant l'ouverture au public.

## Mise en ligne

**Hébergement mutualisé (Hostinger…)** : déposez le **contenu** de `site/public/` dans `public_html/` du sous-domaine.

**VPS avec nginx** :

```bash
sudo mkdir -p /var/www/wakajam-site
sudo rsync -a --delete site/public/ /var/www/wakajam-site/
sudo cp site/deploy/nginx-wakajam.conf /etc/nginx/sites-available/wakajam-site
sudo ln -s /etc/nginx/sites-available/wakajam-site /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d wakajam.psikalab.space
```

Après la mise en ligne, soumettez `https://<domaine>/sitemap.xml` dans Google Search Console.
