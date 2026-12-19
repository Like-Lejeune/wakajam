/**
 * Extrait le tracé d'un axe d'un fichier GeoJSON (export overpass turbo, QGIS, geojson.io…).
 * Accepte un LineString, un MultiLineString ou une FeatureCollection de lignes.
 * Plusieurs morceaux sont raccordés bout à bout, dans l'ordre le plus proche.
 */
type Coord = [number, number];

function linesOf(geom: unknown): Coord[][] {
  if (!geom || typeof geom !== "object") return [];
  const g = geom as { type?: string; coordinates?: unknown; geometry?: unknown; features?: unknown[] };
  switch (g.type) {
    case "LineString":
      return [(g.coordinates as number[][]).map((c) => [c[0], c[1]] as Coord)];
    case "MultiLineString":
      return (g.coordinates as number[][][]).map((l) => l.map((c) => [c[0], c[1]] as Coord));
    case "Feature":
      return linesOf(g.geometry);
    case "FeatureCollection":
      return (g.features ?? []).flatMap((f) => linesOf(f));
    default:
      return [];
  }
}

function dist2(a: Coord, b: Coord): number {
  const dx = a[0] - b[0];
  const dy = a[1] - b[1];
  return dx * dx + dy * dy;
}

export function extractAxisLine(geojson: unknown): Coord[] {
  const parts = linesOf(geojson).filter((l) => l.length >= 2);
  if (parts.length === 0) throw new Error("Aucune ligne trouvée dans le fichier.");

  // Raccorde les morceaux : à chaque étape, prend le plus proche de l'extrémité courante.
  const remaining = parts.slice(1);
  let line = [...parts[0]];
  while (remaining.length) {
    const end = line[line.length - 1];
    const start = line[0];
    let best = 0;
    let bestD = Infinity;
    let mode: "append" | "appendRev" | "prepend" | "prependRev" = "append";
    remaining.forEach((p, i) => {
      const cands: [number, typeof mode][] = [
        [dist2(end, p[0]), "append"],
        [dist2(end, p[p.length - 1]), "appendRev"],
        [dist2(start, p[p.length - 1]), "prepend"],
        [dist2(start, p[0]), "prependRev"],
      ];
      for (const [d, m] of cands)
        if (d < bestD) {
          bestD = d;
          best = i;
          mode = m;
        }
    });
    const p = remaining.splice(best, 1)[0];
    if (mode === "append") line = [...line, ...p.slice(1)];
    else if (mode === "appendRev") line = [...line, ...[...p].reverse().slice(1)];
    else if (mode === "prepend") line = [...p.slice(0, -1), ...line];
    else line = [...[...p].reverse().slice(0, -1), ...line];
  }
  return line;
}
