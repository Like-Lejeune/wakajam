import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../domain/models.dart';
import '../domain/road_scene.dart';
import 'theme.dart';

/// Vue route : la chaussée vue de dessus, de nuit, qui défile sous la voiture du conducteur.
///
/// Le GPS donne une position par seconde ; entre deux positions, le dessin avance à la
/// vitesse mesurée pour que le défilement reste fluide. Les éléments (dangers, panneaux,
/// lieux) sont placés selon leur distance devant le conducteur, le long du tracé.
class RoadView extends StatefulWidget {
  const RoadView({
    super.key,
    required this.active,
    required this.pk,
    required this.pkAt,
    required this.speedKmh,
    required this.direction,
    required this.items,
    required this.bendDeg,
  });

  /// Guidage en cours et conducteur sur l'axe.
  final bool active;
  final double? pk;
  final DateTime? pkAt;
  final double speedKmh;
  final TravelDirection direction;
  final List<SceneItem> items;
  final double bendDeg;

  @override
  State<RoadView> createState() => _RoadViewState();
}

class _RoadViewState extends State<RoadView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() {}));
  double _bend = 0;

  /// Au-delà, on n'extrapole plus : mieux vaut un dessin figé qu'une position inventée.
  static const Duration maxExtrapolation = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _bend = widget.bendDeg;
    _syncTicker();
  }

  @override
  void didUpdateWidget(RoadView old) {
    super.didUpdateWidget(old);
    _syncTicker();
  }

  void _syncTicker() {
    final reduced = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    final shouldRun = widget.active && !reduced;
    if (shouldRun && !_ticker.isActive) _ticker.start();
    if (!shouldRun && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// Mètres parcourus depuis le dernier point GPS (estimés à la vitesse mesurée).
  double _travelled() {
    final at = widget.pkAt;
    if (!widget.active || at == null || !_ticker.isActive) return 0;
    var dt = DateTime.now().difference(at);
    if (dt > maxExtrapolation) dt = maxExtrapolation;
    if (dt.isNegative) return 0;
    return widget.speedKmh / 3.6 * dt.inMilliseconds / 1000;
  }

  @override
  Widget build(BuildContext context) {
    final moved = _travelled();
    // Le virage dessiné rejoint doucement le virage calculé, pour éviter les à-coups.
    _bend += (widget.bendDeg - _bend) * 0.06;
    final sign = widget.direction == TravelDirection.backward ? -1.0 : 1.0;
    final odometer = (widget.pk ?? 0) * sign + moved;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _RoadPainter(
          odometerM: odometer,
          pk: widget.pk == null ? null : widget.pk! + sign * moved,
          movedM: moved,
          items: widget.items,
          bendDeg: _bend,
          dimmed: !widget.active,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _RoadPainter extends CustomPainter {
  _RoadPainter({
    required this.odometerM,
    required this.pk,
    required this.movedM,
    required this.items,
    required this.bendDeg,
    required this.dimmed,
  });

  /// Distance qui fait défiler les marquages (croît quand on avance, dans les deux sens).
  final double odometerM;
  final double? pk;
  final double movedM;
  final List<SceneItem> items;
  final double bendDeg;
  final bool dimmed;

  static const double viewAheadM = 320;

  late Size _size;
  late double _carY;
  late double _pxPerM;
  late double _roadW;

  /// Abscisse du milieu de la chaussée, [m] mètres devant la voiture.
  double _cx(double m) {
    final base = _size.width / 2;
    if (m <= 0) return base;
    final t = (m / viewAheadM).clamp(0.0, 1.4);
    return base + (bendDeg / 45) * _size.width * 0.42 * t * t;
  }

  double _y(double m) => _carY - m * _pxPerM;

  /// Distance (en mètres devant la voiture) correspondant à une ordonnée à l'écran.
  double _m(double y) => (_carY - y) / _pxPerM;

  @override
  void paint(Canvas canvas, Size size) {
    _size = size;
    _carY = size.height * 0.64;
    _pxPerM = (_carY - 24) / viewAheadM;
    _roadW = math.min(size.width * 0.62, 260);

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0B0F0E));
    _glows(canvas);
    _road(canvas);
    _zones(canvas);
    _markings(canvas);
    _posts(canvas);
    for (final it in items.reversed) {
      _item(canvas, it);
    }
    _car(canvas);
    if (dimmed) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x990B0F0E));
    }
  }

  // ---------- décor ----------

  void _glows(Canvas canvas) {
    // Végétation des bas-côtés : taches vertes qui défilent avec la route.
    const spacing = 140.0;
    final first = ((odometerM - 200) / spacing).floor();
    for (var k = first; k < first + 8; k++) {
      final m = k * spacing - odometerM;
      final y = _y(m);
      if (y < -200 || y > _size.height + 200) continue;
      final left = (k * 7919) % 2 == 0;
      final x = left ? _cx(m) - _roadW / 2 - 70 : _cx(m) + _roadW / 2 + 70;
      final r = 90.0 + (k * 31) % 50;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset(x, y), r, [const Color(0x880E5A3A), const Color(0x000E5A3A)]),
      );
    }
  }

  Path _centerPath(double fromM, double toM) {
    final p = Path();
    const step = 6.0;
    var first = true;
    for (var m = fromM; m <= toM; m += step) {
      final o = Offset(_cx(m), _y(m));
      if (first) {
        p.moveTo(o.dx, o.dy);
        first = false;
      } else {
        p.lineTo(o.dx, o.dy);
      }
    }
    return p;
  }

  void _road(Canvas canvas) {
    final behind = _m(_size.height + 20);
    final ahead = _m(-20);
    final center = _centerPath(behind, ahead);
    canvas.drawPath(
      center,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _roadW + 20
        ..color = const Color(0xFF161B19),
    );
    canvas.drawPath(
      center,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _roadW
        ..color = WakaColors.asphalte,
    );
    // Lignes de rive continues.
    for (final side in [-1.0, 1.0]) {
      final p = Path();
      var first = true;
      for (var m = behind; m <= ahead; m += 6) {
        final o = Offset(_cx(m) + side * (_roadW / 2 - 12), _y(m));
        if (first) {
          p.moveTo(o.dx, o.dy);
          first = false;
        } else {
          p.lineTo(o.dx, o.dy);
        }
      }
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = const Color(0xFFE8E6DF),
      );
    }
  }

  void _markings(Canvas canvas) {
    // Ligne médiane discontinue : 15 m de trait, 12 m d'espace, calée sur la distance parcourue.
    const dash = 15.0, gap = 12.0, period = dash + gap;
    final behind = _m(_size.height + 20);
    final ahead = _m(-20);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.butt
      ..color = WakaColors.brume;
    final start = ((odometerM + behind) / period).floor() * period - odometerM;
    for (var m = start; m < ahead; m += period) {
      final a = math.max(m, behind), b = math.min(m + dash, ahead);
      if (b <= a) continue;
      canvas.drawLine(Offset(_cx(a), _y(a)), Offset(_cx(b), _y(b)), paint);
    }
  }

  void _posts(Canvas canvas) {
    // Bornes hectométriques sur le bas-côté droit ; le PK est écrit sur chaque borne kilométrique.
    final p = pk;
    if (p == null) return;
    const every = 100.0;
    final behind = _m(_size.height + 20);
    final ahead = _m(-20);
    final first = ((odometerM + behind) / every).ceil();
    for (var k = first; k * every - odometerM < ahead; k++) {
      final m = k * every - odometerM;
      final x = _cx(m) + _roadW / 2 + 16;
      final y = _y(m);
      final isKm = k % 10 == 0;
      final r = RRect.fromRectAndCorners(
        Rect.fromCenter(center: Offset(x, y), width: isKm ? 11 : 7, height: isKm ? 22 : 15),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
        bottomLeft: const Radius.circular(1),
        bottomRight: const Radius.circular(1),
      );
      canvas.drawRRect(r, Paint()..color = WakaColors.brume);
      canvas.save();
      canvas.clipRRect(r);
      canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width, r.height * 0.35), Paint()..color = WakaColors.laterite);
      canvas.restore();
      if (isKm) {
        // PK réel de la borne, dans le sens de circulation (odometer = PK × sens).
        final km = ((k * every) * (odometerM >= 0 ? 1 : -1)).abs() / 1000;
        _text(canvas, 'PK ${km.round()}', Offset(x + 10, y - 7), 11, const Color(0xFFAEB4AF), FontWeight.w600);
      }
    }
  }

  // ---------- éléments de la route ----------

  void _zones(Canvas canvas) {
    // Zones (limitation, village…) : bande teintée sur la chaussée, du début à la fin.
    for (final it in items) {
      final end = it.endDistanceM;
      if (end == null) continue;
      final a = math.max(it.distanceM - movedM, _m(_size.height + 20));
      final b = math.min(end - movedM, _m(-20));
      if (b <= a) continue;
      canvas.drawPath(
        _centerPath(a, b),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _roadW - 28
          ..color = (it.kind == SceneKind.limitSign ? WakaColors.balise : WakaColors.laterite).withValues(alpha: 0.10),
      );
    }
  }

  void _item(Canvas canvas, SceneItem it) {
    final m = it.distanceM - movedM;
    final y = _y(m);
    if (y < -60 || y > _size.height + 60) return;
    final c = _cx(m);
    final laneRight = c + _roadW / 4;
    // Bas-côtés : dans un virage serré, on garde le panneau à l'écran.
    final shoulder = math.min(c + _roadW / 2 + 34, _size.width - 28);
    final leftShoulder = math.max(c - _roadW / 2 - 34, 28.0);

    switch (it.kind) {
      case SceneKind.onRoad:
        if (it.category == 'nid_de_poule') {
          _pothole(canvas, Offset(laneRight, y));
        } else if (it.category == 'chaussee_degradee') {
          _rough(canvas, Offset(c, y));
        } else {
          _triangle(canvas, Offset(laneRight, y), 30);
        }
        if (it.isReport) _badge(canvas, Offset(laneRight + 26, y - 18), 'signalé');
      case SceneKind.limitSign:
        _limitSign(canvas, Offset(shoulder, y), it.limitKmh);
      case SceneKind.warningSign:
        final x = it.side == 'gauche' ? leftShoulder : shoulder;
        if (it.category == 'virage') {
          _triangle(canvas, Offset(x, y), 32, bend: it.side == 'gauche' ? -1 : 1);
        } else {
          _plate(canvas, Offset(x, y), it.label);
        }
      case SceneKind.bridge:
        for (final s in [-1.0, 1.0]) {
          final x = c + s * (_roadW / 2 + 4);
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: 7, height: 54), const Radius.circular(3)),
            Paint()..color = const Color(0xFFB9C0BC),
          );
        }
      case SceneKind.place:
        _place(canvas, Offset(shoulder, y), it.category);
    }
  }

  void _pothole(Canvas canvas, Offset o) {
    final r = Rect.fromCenter(center: o, width: 46, height: 26);
    canvas.drawOval(r.inflate(8), Paint()..color = WakaColors.laterite.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawOval(r, Paint()..shader = ui.Gradient.radial(o, 23, [const Color(0xFF050706), const Color(0xFF2A312F)]));
    canvas.drawOval(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = WakaColors.laterite);
  }

  void _rough(Canvas canvas, Offset o) {
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: _roadW - 50, height: 34), const Radius.circular(8));
    canvas.drawRRect(r, Paint()..color = const Color(0xFF2A312F));
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = WakaColors.laterite.withValues(alpha: 0.8));
    final crack = Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFF0B0F0E);
    final p = Path()
      ..moveTo(o.dx - 50, o.dy - 6)
      ..lineTo(o.dx - 20, o.dy + 4)
      ..lineTo(o.dx + 6, o.dy - 5)
      ..lineTo(o.dx + 40, o.dy + 7);
    canvas.drawPath(p, crack);
  }

  void _triangle(Canvas canvas, Offset o, double s, {int bend = 0}) {
    final p = Path()
      ..moveTo(o.dx, o.dy - s / 2)
      ..lineTo(o.dx + s / 2, o.dy + s / 2.6)
      ..lineTo(o.dx - s / 2, o.dy + s / 2.6)
      ..close();
    canvas.drawPath(p, Paint()..color = WakaColors.balise.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    canvas.drawPath(p, Paint()..color = Colors.white);
    canvas.drawPath(p, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round..color = WakaColors.laterite);
    final ink = Paint()..style = PaintingStyle.stroke..strokeWidth = 2.4..strokeCap = StrokeCap.round..color = WakaColors.asphalte;
    if (bend != 0) {
      final q = Path()
        ..moveTo(o.dx - 3 * bend, o.dy + s / 4)
        ..quadraticBezierTo(o.dx - 3 * bend, o.dy - 2, o.dx + 5 * bend, o.dy - s / 6);
      canvas.drawPath(q, ink);
    } else {
      canvas.drawLine(Offset(o.dx, o.dy - s / 6), Offset(o.dx, o.dy + s / 10), ink);
      canvas.drawCircle(Offset(o.dx, o.dy + s / 4.2), 1.6, Paint()..color = WakaColors.asphalte);
    }
  }

  void _limitSign(Canvas canvas, Offset o, int? limit) {
    canvas.drawCircle(o, 27, Paint()..color = WakaColors.balise.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawCircle(o, 22, Paint()..color = Colors.white);
    canvas.drawCircle(o, 19, Paint()..style = PaintingStyle.stroke..strokeWidth = 6..color = WakaColors.laterite);
    _text(canvas, limit?.toString() ?? '?', o, 15, WakaColors.asphalte, FontWeight.w800, center: true, sora: true);
  }

  void _plate(Canvas canvas, Offset o, String label) {
    final tp = _layout(label, 11, WakaColors.asphalte, FontWeight.w700);
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: o, width: tp.width + 14, height: tp.height + 10),
      const Radius.circular(5),
    );
    canvas.drawRRect(r, Paint()..color = Colors.white);
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = WakaColors.laterite);
    tp.paint(canvas, Offset(o.dx - tp.width / 2, o.dy - tp.height / 2));
  }

  void _place(Canvas canvas, Offset o, String category) {
    final letter = switch (category) {
      'station_service' => 'S',
      'aire_repos' => 'P',
      'hopital' => 'H',
      'gendarmerie' => 'G',
      _ => '•',
    };
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: 30, height: 30), const Radius.circular(8));
    canvas.drawRRect(r, Paint()..color = WakaColors.foret);
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = WakaColors.brume);
    _text(canvas, letter, o, 15, WakaColors.brume, FontWeight.w800, center: true, sora: true);
  }

  void _badge(Canvas canvas, Offset o, String label) {
    final tp = _layout(label, 10, WakaColors.asphalte, FontWeight.w700);
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(o.dx, o.dy, tp.width + 10, tp.height + 4), const Radius.circular(8));
    canvas.drawRRect(r, Paint()..color = WakaColors.balise);
    tp.paint(canvas, Offset(o.dx + 5, o.dy + 2));
  }

  // ---------- voiture ----------

  void _car(Canvas canvas) {
    final x = _cx(0) + _roadW / 4;
    final y = _carY;
    const w = 40.0, h = 74.0;
    // Phares.
    final beam = Path()
      ..moveTo(x - w * 0.22, y - h / 2)
      ..lineTo(x + w * 0.22, y - h / 2)
      ..lineTo(x + w * 0.75 + _cx(120) - _cx(0), y - h / 2 - 140)
      ..lineTo(x - w * 0.75 + _cx(120) - _cx(0), y - h / 2 - 140)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x, y - h / 2),
          Offset(x, y - h / 2 - 140),
          [const Color(0x66FFFAD7), const Color(0x00FFFAD7)],
        ),
    );
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: w, height: h), const Radius.circular(12));
    canvas.drawRRect(body.shift(const Offset(0, 5)), Paint()..color = Colors.black54..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawRRect(body, Paint()..color = WakaColors.balise);
    final glass = Paint()..color = const Color(0xFF0B0F0E);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - w / 2 + 6, y - h / 2 + 14, w - 12, 14), const Radius.circular(4)), glass);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - w / 2 + 6, y + h / 2 - 25, w - 12, 11), const Radius.circular(4)), glass);
    final lamp = Paint()..color = const Color(0xFFFFF6C8);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - w / 2 + 5, y - h / 2 + 2, 9, 3.5), const Radius.circular(2)), lamp);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + w / 2 - 14, y - h / 2 + 2, 9, 3.5), const Radius.circular(2)), lamp);
    final rear = Paint()..color = WakaColors.laterite;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - w / 2 + 5, y + h / 2 - 4, 9, 3), const Radius.circular(2)), rear);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + w / 2 - 14, y + h / 2 - 4, 9, 3), const Radius.circular(2)), rear);
  }

  // ---------- texte ----------

  TextPainter _layout(String s, double size, Color color, FontWeight weight, {bool sora = false}) {
    return TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontFamily: sora ? 'Sora' : 'Inter', fontSize: size, color: color, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  void _text(Canvas canvas, String s, Offset o, double size, Color color, FontWeight weight,
      {bool center = false, bool sora = false}) {
    final tp = _layout(s, size, color, weight, sora: sora);
    tp.paint(canvas, center ? Offset(o.dx - tp.width / 2, o.dy - tp.height / 2) : o);
  }

  @override
  bool shouldRepaint(_RoadPainter old) => true;
}
