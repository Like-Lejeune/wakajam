import maplibregl, { type GeoJSONSource, type Map as MlMap } from "maplibre-gl";
import { useEffect, useRef } from "react";
import type { Annotation, FeatureCollection, LineFeature } from "../api/types";
import { CATEGORY_LABELS, STATUS_COLORS } from "../categories";

export interface Draft {
  lon: number;
  lat: number;
  endLon?: number | null;
  endLat?: number | null;
}

interface Props {
  axis: LineFeature | null;
  segments: FeatureCollection | null;
  annotations: Annotation[];
  selectedId: string | null;
  draft: Draft | null;
  onMapClick: (lon: number, lat: number) => void;
  onSelect: (id: string) => void;
  focus?: { lon: number; lat: number } | null;
  /** Trace GPS d'une vidéo de relevé, et position courante de la lecture. */
  track?: [number, number][] | null;
  cursor?: { lon: number; lat: number } | null;
}

// Fond de carte OpenStreetMap (usage modéré ; prévoir son propre serveur de tuiles en production).
const STYLE: maplibregl.StyleSpecification = {
  version: 8,
  sources: {
    osm: {
      type: "raster",
      tiles: ["https://tile.openstreetmap.org/{z}/{x}/{y}.png"],
      tileSize: 256,
      maxzoom: 19,
      attribution: "© contributeurs OpenStreetMap",
    },
  },
  layers: [{ id: "osm", type: "raster", source: "osm" }],
};

const EMPTY = { type: "FeatureCollection", features: [] } as GeoJSON.FeatureCollection;

function annotationsFc(list: Annotation[], selectedId: string | null): GeoJSON.FeatureCollection {
  return {
    type: "FeatureCollection",
    features: list.map((a) => ({
      type: "Feature",
      geometry: { type: "Point", coordinates: [a.lon, a.lat] },
      properties: {
        id: a.id,
        color: STATUS_COLORS[a.status],
        label: CATEGORY_LABELS[a.category],
        selected: a.id === selectedId,
      },
    })),
  };
}

function draftFc(d: Draft | null): GeoJSON.FeatureCollection {
  if (!d) return EMPTY;
  const features: GeoJSON.Feature[] = [
    { type: "Feature", geometry: { type: "Point", coordinates: [d.lon, d.lat] }, properties: { kind: "start" } },
  ];
  if (d.endLon != null && d.endLat != null)
    features.push({
      type: "Feature",
      geometry: { type: "Point", coordinates: [d.endLon, d.endLat] },
      properties: { kind: "end" },
    });
  return { type: "FeatureCollection", features };
}

export default function AxisMap(props: Props) {
  const container = useRef<HTMLDivElement>(null);
  const map = useRef<MlMap | null>(null);
  const ready = useRef(false);
  const handlers = useRef(props);
  handlers.current = props;
  const fitted = useRef<number | null>(null);

  // Création de la carte (une fois)
  useEffect(() => {
    if (!container.current) return;
    const m = new maplibregl.Map({ container: container.current, style: STYLE, center: [11.5, 3.87], zoom: 10 });
    m.addControl(new maplibregl.NavigationControl(), "top-right");
    m.addControl(new maplibregl.ScaleControl({ unit: "metric" }), "bottom-left");
    map.current = m;

    m.on("load", () => {
      m.addSource("axis", { type: "geojson", data: EMPTY });
      m.addSource("segments", { type: "geojson", data: EMPTY });
      m.addSource("annotations", { type: "geojson", data: EMPTY });
      m.addSource("draft", { type: "geojson", data: EMPTY });
      m.addSource("track", { type: "geojson", data: EMPTY });
      m.addSource("cursor", { type: "geojson", data: EMPTY });

      m.addLayer({ id: "axis-line", type: "line", source: "axis", paint: { "line-color": "#1f5fbf", "line-width": 6, "line-opacity": 0.55 } });
      m.addLayer({
        id: "track-line",
        type: "line",
        source: "track",
        paint: { "line-color": "#e07b00", "line-width": 2.5, "line-dasharray": [2, 1.5] },
      });
      m.addLayer({
        id: "segment-ticks",
        type: "circle",
        source: "segments",
        minzoom: 15,
        paint: { "circle-radius": 2, "circle-color": "#1f5fbf" },
      });
      m.addLayer({
        id: "annotation-points",
        type: "circle",
        source: "annotations",
        paint: {
          "circle-radius": ["case", ["get", "selected"], 10, 7],
          "circle-color": ["get", "color"],
          "circle-stroke-color": "#ffffff",
          "circle-stroke-width": ["case", ["get", "selected"], 3, 1.5],
        },
      });
      m.addLayer({
        id: "draft-points",
        type: "circle",
        source: "draft",
        paint: {
          "circle-radius": 8,
          "circle-color": ["case", ["==", ["get", "kind"], "end"], "#ffffff", "#111111"],
          "circle-stroke-color": "#111111",
          "circle-stroke-width": 3,
        },
      });

      m.addLayer({
        id: "cursor-point",
        type: "circle",
        source: "cursor",
        paint: {
          "circle-radius": 9,
          "circle-color": "#e07b00",
          "circle-stroke-color": "#ffffff",
          "circle-stroke-width": 3,
        },
      });

      m.on("click", (e) => {
        const hits = m.queryRenderedFeatures(e.point, { layers: ["annotation-points"] });
        const id = hits[0]?.properties?.id as string | undefined;
        if (id) handlers.current.onSelect(id);
        else handlers.current.onMapClick(e.lngLat.lng, e.lngLat.lat);
      });
      m.on("mouseenter", "annotation-points", () => (m.getCanvas().style.cursor = "pointer"));
      m.on("mouseleave", "annotation-points", () => (m.getCanvas().style.cursor = "crosshair"));
      m.getCanvas().style.cursor = "crosshair";

      const popup = new maplibregl.Popup({ closeButton: false, closeOnClick: false });
      m.on("mousemove", "annotation-points", (e) => {
        const f = e.features?.[0];
        if (f) popup.setLngLat(e.lngLat).setText(String(f.properties?.label ?? "")).addTo(m);
      });
      m.on("mouseleave", "annotation-points", () => popup.remove());

      ready.current = true;
      sync();
    });

    return () => {
      ready.current = false;
      m.remove();
      map.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  function sync() {
    const m = map.current;
    if (!m || !ready.current) return;
    const p = handlers.current;
    (m.getSource("axis") as GeoJSONSource).setData((p.axis ?? EMPTY) as GeoJSON.GeoJSON);
    // Un point par début de tronçon, pour voir le découpage en zoomant
    const ticks: GeoJSON.FeatureCollection = {
      type: "FeatureCollection",
      features: (p.segments?.features ?? []).map((f) => ({
        type: "Feature",
        geometry: { type: "Point", coordinates: f.geometry.coordinates[0] },
        properties: {},
      })),
    };
    (m.getSource("segments") as GeoJSONSource).setData(ticks);
    (m.getSource("annotations") as GeoJSONSource).setData(annotationsFc(p.annotations, p.selectedId));
    (m.getSource("draft") as GeoJSONSource).setData(draftFc(p.draft));
    (m.getSource("track") as GeoJSONSource).setData(
      p.track && p.track.length >= 2
        ? { type: "Feature", geometry: { type: "LineString", coordinates: p.track }, properties: {} }
        : EMPTY,
    );
    (m.getSource("cursor") as GeoJSONSource).setData(
      p.cursor
        ? { type: "Feature", geometry: { type: "Point", coordinates: [p.cursor.lon, p.cursor.lat] }, properties: {} }
        : EMPTY,
    );

    const axisId = p.axis?.properties?.id as number | undefined;
    if (p.axis && axisId !== undefined && fitted.current !== axisId) {
      const b = new maplibregl.LngLatBounds();
      p.axis.geometry.coordinates.forEach((c) => b.extend(c));
      m.fitBounds(b, { padding: 40, duration: 0 });
      fitted.current = axisId;
    }
  }

  useEffect(sync, [props.axis, props.segments, props.annotations, props.selectedId, props.draft, props.track, props.cursor]);

  useEffect(() => {
    const f = props.focus;
    if (f && map.current) map.current.easeTo({ center: [f.lon, f.lat], zoom: Math.max(map.current.getZoom(), 16), duration: 400 });
  }, [props.focus]);

  return <div ref={container} className="map" />;
}
