#!/usr/bin/env python3
"""Construit le site vitrine WakaJam dans site/public/.

Usage :  python site/build.py
Réglages (domaine, lien Google Play, contacts) : site/config.json.
Le QR code est régénéré si le module « segno » est installé (pip install segno) ;
sinon l'ancien fichier est gardé.
"""
import hashlib
import json
import shutil
import time
from pathlib import Path
from urllib.parse import quote

ICI = Path(__file__).resolve().parent
SRC = ICI / "src"
ASSETS = ICI / "assets"
PUBLIC = ICI / "public"

PAGES = {
    "fr": {
        "dest": "index.html", "path": "/", "root": "", "og_locale": "fr_FR", "og_locale_alt": "en_GB",
        "og_alt": "WakaJam, le guide vocal des grands axes du Cameroun : l'application annonce un virage dangereux",
        "title": "WakaJam — la route te parle avant le danger",
        "description": "WakaJam annonce à voix haute les limitations, les virages dangereux et les nids-de-poule "
                       "des grands axes du Cameroun. Même quand le panneau a disparu. Même sans réseau.",
    },
    "en": {
        "dest": "en/index.html", "path": "/en/", "root": "../", "og_locale": "en_GB", "og_locale_alt": "fr_FR",
        "og_alt": "WakaJam, the voice guide for Cameroon's main highways: the app announces a dangerous bend",
        "title": "WakaJam — the road warns you before the danger",
        "description": "WakaJam reads out speed limits, dangerous bends and potholes on Cameroon's main highways. "
                       "Even when the sign is gone. Even with no signal.",
    },
}


def remplir(texte: str, valeurs: dict) -> str:
    for cle, val in valeurs.items():
        texte = texte.replace("{{" + cle + "}}", val)
    if "{{" in texte:
        reste = texte[texte.index("{{"):texte.index("{{") + 40]
        raise SystemExit(f"Variable non remplie : {reste!r}")
    return texte


def qr_code(url: str) -> None:
    try:
        import segno
    except ImportError:
        print("segno absent : QR code non régénéré (pip install segno)")
        return
    segno.make(url, error="m").save(str(ASSETS / "qr-google-play.svg"), scale=1, border=2, dark="#1D2321", light="#F6F4EE")


def main() -> None:
    cfg = json.loads((ICI / "config.json").read_text(encoding="utf-8"))
    site_url = cfg["site_url"].rstrip("/")
    version = time.strftime("%Y%m%d%H%M")
    qr_code(cfg["play_url"])

    if PUBLIC.exists():
        shutil.rmtree(PUBLIC)
    shutil.copytree(ASSETS, PUBLIC / "assets")

    gabarit = (SRC / "page.html").read_text(encoding="utf-8")
    for lang, p in PAGES.items():
        commun = {
            "ROOT": p["root"], "ASSETS": p["root"] + "assets/",
            "PLAY_URL": cfg["play_url"], "EMAIL": cfg["email"],
            "WHATSAPP": cfg["whatsapp"], "WHATSAPP_LABEL": cfg["whatsapp_label"],
            "PAGE_URL": site_url + p["path"], "PAGE_URL_ENC": quote(site_url + p["path"], safe=""),
        }
        corps = remplir((SRC / f"{lang}.body.html").read_text(encoding="utf-8"), commun)
        page = remplir(gabarit, {
            **commun, "BODY": corps, "LANG": lang, "TITLE": p["title"], "DESCRIPTION": p["description"],
            "SITE_URL": site_url, "PATH": p["path"], "OG_LOCALE": p["og_locale"],
            "OG_LOCALE_ALT": p["og_locale_alt"], "OG_ALT": p["og_alt"],
            # L'adresse change avec l'image : WhatsApp et Facebook gardent sinon l'ancienne en mémoire
            "OG_IMAGE": f"{site_url}/assets/og-{lang}.png?v="
                        + hashlib.sha256((ASSETS / f"og-{lang}.png").read_bytes()).hexdigest()[:8], "VERSION": version,
        })
        dest = PUBLIC / p["dest"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(page, encoding="utf-8")

    (PUBLIC / "robots.txt").write_text(f"User-agent: *\nAllow: /\n\nSitemap: {site_url}/sitemap.xml\n", encoding="utf-8")
    (PUBLIC / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n'
        + "".join(
            f'  <url><loc>{site_url}{p["path"]}</loc>'
            f'<xhtml:link rel="alternate" hreflang="fr" href="{site_url}/"/>'
            f'<xhtml:link rel="alternate" hreflang="en" href="{site_url}/en/"/></url>\n'
            for p in PAGES.values())
        + "</urlset>\n", encoding="utf-8")
    (PUBLIC / "site.webmanifest").write_text(json.dumps({
        "name": "WakaJam", "short_name": "WakaJam", "start_url": "/", "display": "standalone",
        "background_color": "#1D2321", "theme_color": "#1D2321",
        "icons": [{"src": "/assets/icone-192.png", "sizes": "192x192", "type": "image/png"},
                  {"src": "/assets/icone-512.png", "sizes": "512x512", "type": "image/png"}],
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Site construit dans {PUBLIC} ({site_url})")


if __name__ == "__main__":
    main()
