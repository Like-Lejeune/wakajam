import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/axis_locator.dart';
import 'package:wakajam/domain/models.dart';

void main() {
  // Axe rectiligne vers l'est le long de l'équateur : 0,01° ≈ 1 113 m.
  const vertices = [Vertex(10.00, 0.0, 0), Vertex(10.01, 0.0, 1113), Vertex(10.02, 0.0, 2226)];
  final locator = AxisLocator(vertices);

  test('point sur l\'axe : PK interpolé', () {
    final p = locator.locate(10.005, 0.0);
    expect(p.onAxis, isTrue);
    expect(p.pk, closeTo(556.5, 2));
    expect(p.distanceM, lessThan(1));
    expect(p.roadBearingDeg, closeTo(90, 0.5));
  });

  test('point à 40 m : sur l\'axe ; à 200 m : hors axe', () {
    expect(locator.locate(10.015, 0.00036).onAxis, isTrue); // ≈ 40 m
    expect(locator.locate(10.015, 0.0018).onAxis, isFalse); // ≈ 200 m
  });

  test('sens par le cap GPS', () {
    final t = DirectionTracker();
    final p = locator.locate(10.005, 0.0);
    expect(t.update(p, headingDeg: 85, speedMs: 20), TravelDirection.forward);
    expect(t.update(p, headingDeg: 268, speedMs: 20), TravelDirection.backward);
  });

  test('sens par l\'évolution du PK à basse vitesse', () {
    final t = DirectionTracker();
    t.update(locator.locate(10.005, 0.0));
    expect(t.update(locator.locate(10.0051, 0.0)).name, 'unknown'); // ≈ 11 m : pas assez
    expect(t.update(locator.locate(10.0053, 0.0)), TravelDirection.forward);
  });
}
