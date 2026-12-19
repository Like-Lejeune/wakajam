"""Génère les fichiers du logo WakaJam (piste C) : SVG vectorisés (texte en tracés) et PNG.

Le mot-symbole reprend la mise en page validée sur la planche :
Sora ExtraBold, interlettrage -0,025 em, le « J » remplacé par une route.
"""

import sys
from pathlib import Path

import cairosvg
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

FONT = sys.argv[1]
OUT = Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)

C = {
    "foret": "#0E5A3A",
    "laterite": "#C4521C",
    "balise": "#F2B705",
    "asphalte": "#1D2321",
    "brume": "#F6F4EE",
}

font = TTFont(FONT)
upm = font["head"].unitsPerEm
cmap = font.getBestCmap()
glyphs = font.getGlyphSet()
hmtx = font["hmtx"]

SIZE = 80.0  # px, comme sur la planche
SCALE = SIZE / upm
TRACK = -2.0  # letter-spacing en px
CAP = font["OS/2"].sCapHeight * SCALE if hasattr(font["OS/2"], "sCapHeight") else 0.7 * SIZE


def text_paths(text: str, x0: float, baseline: float) -> tuple[str, float]:
    """Tracés SVG d'un texte ; renvoie (d, x après le texte)."""
    x = x0
    parts = []
    for ch in text:
        gname = cmap[ord(ch)]
        pen = SVGPathPen(glyphs)
        # unités de fonte (y vers le haut) → px SVG (y vers le bas)
        tpen = TransformPen(pen, (SCALE, 0, 0, -SCALE, x, baseline))
        glyphs[gname].draw(tpen)
        parts.append(pen.getCommands())
        x += hmtx[gname][0] * SCALE + TRACK
    return " ".join(parts), x


def wordmark(waka: str, jam: str, dash: str, pad: float = 8) -> tuple[str, float, float]:
    """SVG du mot-symbole. Couleurs : « Waka », « Jam » (J et am), tirets de la ligne médiane."""
    baseline = 64.0
    d_waka, x = text_paths("Waka", pad, baseline)
    # Le J-route : boîte 40×74 dont le haut est à 57 px au-dessus de la ligne de base
    jx, jy = x, baseline - 57
    j = (
        f'<g transform="translate({jx:.2f} {jy:.2f})">'
        f'<path d="M27 0 L27 48 Q27 68 3 66" fill="none" stroke="{jam}" stroke-width="15"/>'
        f'<path d="M27 2 L27 48 Q27 68 9 66" fill="none" stroke="{dash}" stroke-width="2.4" stroke-dasharray="6 6"/>'
        f"</g>"
    )
    d_am, x_end = text_paths("am", x + 40 + 1, baseline)
    width = x_end - TRACK + pad
    height = jy + 74 + pad  # bas du J
    svg = (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width:.1f} {height:.1f}" '
        f'width="{width:.0f}" height="{height:.0f}" role="img" aria-label="WakaJam">'
        f'<path d="{d_waka}" fill="{waka}"/>{j}<path d="{d_am}" fill="{jam}"/></svg>'
    )
    return svg, width, height


def icon(bg: str, road: str, dash: str) -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="1024" height="1024" '
        'role="img" aria-label="WakaJam">'
        f'<rect width="120" height="120" rx="30" fill="{bg}"/>'
        f'<path d="M72 22 L72 70 Q72 98 46 98 Q34 98 30 88" fill="none" stroke="{road}" '
        'stroke-width="20" stroke-linecap="round"/>'
        f'<path d="M72 24 L72 70 Q72 98 46 98" fill="none" stroke="{dash}" stroke-width="3" '
        'stroke-dasharray="8 8"/></svg>'
    )


def icon_full_bleed(bg: str, road: str, dash: str) -> str:
    """Carré plein, sans coins arrondis : Android et iOS appliquent leur propre masque."""
    return icon(bg, road, dash).replace('rx="30"', 'rx="0"')


def save(name: str, svg: str, pngs: list[tuple[str, int]]) -> None:
    (OUT / f"{name}.svg").write_text(svg, encoding="utf-8")
    for suffix, w in pngs:
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OUT / f"{name}{suffix}.png"), output_width=w)


variants = {
    "wakajam-logo": (C["asphalte"], C["laterite"], C["balise"]),  # fonds clairs
    "wakajam-logo-sombre": (C["brume"], C["balise"], C["asphalte"]),  # fond Asphalte
    "wakajam-logo-foret": (C["brume"], C["balise"], C["foret"]),  # fond Forêt
}
for name, (w, j, dsh) in variants.items():
    svg, width, height = wordmark(w, j, dsh)
    save(name, svg, [("", 1200)])
    print(f"{name}: {width:.0f}×{height:.0f}")

save("wakajam-icone", icon(C["foret"], C["brume"], C["balise"]),
     [("-1024", 1024), ("-512", 512), ("-192", 192), ("-180", 180), ("-32", 32)])
save("wakajam-icone-laterite", icon(C["laterite"], C["brume"], C["asphalte"]), [("-512", 512)])
save("wakajam-icone-nuit", icon(C["asphalte"], C["balise"], C["asphalte"]), [("-512", 512)])
# Source de l'icône d'application (flutter_launcher_icons), sans coins arrondis
save("wakajam-icone-app-source", icon_full_bleed(C["foret"], C["brume"], C["balise"]), [("", 1024)])
print("ok")


def icon_foreground(road: str, dash: str) -> str:
    """Premier plan de l'icône adaptative Android : le J seul, dans la zone sûre (66 %)."""
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" width="1024" height="1024">'
        '<g transform="translate(60 60) scale(0.6) translate(-51 -60)">'
        f'<path d="M72 22 L72 70 Q72 98 46 98 Q34 98 30 88" fill="none" stroke="{road}" '
        'stroke-width="20" stroke-linecap="round"/>'
        f'<path d="M72 24 L72 70 Q72 98 46 98" fill="none" stroke="{dash}" stroke-width="3" '
        'stroke-dasharray="8 8"/></g></svg>'
    )


save("wakajam-icone-app-premier-plan", icon_foreground(C["brume"], C["balise"]), [("", 1024)])
print("premier plan ok")
