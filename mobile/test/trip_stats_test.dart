import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/axis_ends.dart';
import 'package:wakajam/domain/trip_stats.dart';
import 'package:wakajam/ui/common.dart';
import 'package:wakajam/ui/summary_screen.dart';

void main() {
  final t0 = DateTime(2027, 1, 5, 8);

  /// Roule [seconds] secondes à [kmh], un point par seconde, à partir du point kilométrique [pk].
  double drive(TripStats s, int from, int seconds, double pk, double kmh, {int? limit}) {
    for (var i = 0; i < seconds; i++) {
      s.addPoint(time: t0.add(Duration(seconds: from + i)), pk: pk, speedKmh: kmh, limit: limit);
      pk += kmh / 3.6;
    }
    return pk;
  }

  test('distance, durée et moyenne', () {
    final s = TripStats();
    drive(s, 0, 101, 0, 72); // 100 intervalles à 20 m/s
    expect(s.distanceM, closeTo(2000, 1));
    expect(s.drivingS, 100);
    expect(s.averageSpeedKmh, closeTo(72, 0.1));
    expect(s.isMeaningful, isTrue);
  });

  test('en sens retour, la distance reste positive', () {
    final s = TripStats();
    for (var i = 0; i <= 50; i++) {
      s.addPoint(time: t0.add(Duration(seconds: i)), pk: 5000 - 20.0 * i, speedKmh: 72);
    }
    expect(s.distanceM, closeTo(1000, 1));
  });

  test('un excès compte une fois, et seulement après 5 secondes', () {
    final s = TripStats();
    var pk = drive(s, 0, 10, 0, 80, limit: 80);
    pk = drive(s, 10, 3, pk, 100, limit: 80); // trop bref
    pk = drive(s, 13, 10, pk, 80, limit: 80);
    pk = drive(s, 23, 30, pk, 100, limit: 80); // un excès
    pk = drive(s, 53, 10, pk, 87, limit: 80); // dans la tolérance de 10 %
    drive(s, 63, 10, pk, 100, limit: 80); // un deuxième
    expect(s.speedingEpisodes, 2);
    expect(s.overLimitS, 43);
    expect(s.maxSpeedKmh, 100);
  });

  test('limite inconnue : aucun excès', () {
    final s = TripStats();
    drive(s, 0, 60, 0, 130);
    expect(s.speedingEpisodes, 0);
  });

  test('coupure GPS et saut impossible ne sont pas comptés', () {
    final s = TripStats();
    s.addPoint(time: t0, pk: 0, speedKmh: 80);
    s.addPoint(time: t0.add(const Duration(minutes: 5)), pk: 6000, speedKmh: 80); // coupure
    s.addPoint(time: t0.add(const Duration(minutes: 5, seconds: 1)), pk: 9000, speedKmh: 80); // saut
    expect(s.distanceM, 0);
    s.breakContinuity();
    s.addPoint(time: t0.add(const Duration(minutes: 5, seconds: 2)), pk: 9020, speedKmh: 80);
    expect(s.distanceM, 0);
  });

  test('extrémités d\'un axe', () {
    expect(axisEnds('Yaoundé – Douala (N3)'), (from: 'Yaoundé', to: 'Douala'));
    expect(axisEnds('Yaoundé - Bafoussam'), (from: 'Yaoundé', to: 'Bafoussam'));
    expect(axisEnds('Mbalmayo'), isNull);
    expect(axisEnds('Nanga-Eboko'), isNull); // trait d'union dans un nom
  });

  test('montants et durées lisibles', () {
    expect(xaf(200), '200\u00A0FCFA');
    expect(xaf(37800), '37\u00A0800\u00A0FCFA');
    expect(SummaryScreen.duration(40), '40 s');
    expect(SummaryScreen.duration(3 * 3600 + 5 * 60), '3 h 05');
  });
}
