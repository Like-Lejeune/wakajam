import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/alert_engine.dart';
import 'package:wakajam/domain/models.dart';
import 'package:wakajam/domain/voice_prefs.dart';

AxisPackage emptyPkg() => const AxisPackage(
      format: 1,
      version: 1,
      axisId: 1,
      axisCode: 'T',
      axisName: 'Test',
      lengthM: 10000,
      vertices: [Vertex(0, 0, 0), Vertex(0.09, 0, 10000)],
      segments: [],
      annotations: [],
    );

void main() {
  final report = RoadAnnotation.fromReport({
    'id': 'abc',
    'category': 'danger',
    'label': 'camion en panne',
    'pk_m': 2000,
    'lon': 0.018,
    'lat': 0.0,
    'status': 'confirme',
  })!;

  test('un signalement devient une annotation lue à voix haute', () {
    expect(report.id, 'r:abc');
    expect(report.isReport, isTrue);
    expect(report.reportId, 'abc');
    final e = AlertEngine(emptyPkg(), const VoicePrefs())..live = [report];
    final a = e.update(pk: 1500, speedKmh: 80, direction: TravelDirection.forward);
    expect(a.single.text, 'Attention, camion en panne dans 500 mètres. Signalé par plusieurs conducteurs.');
    expect(a.single.priority, AlertPriority.safety);
  });

  test('demande de confirmation une seule fois, après le passage', () {
    final e = AlertEngine(emptyPkg(), const VoicePrefs())..live = [report];
    expect(e.reportToConfirm(1990, TravelDirection.forward), isNull); // pas encore passé
    expect(e.reportToConfirm(2010, TravelDirection.forward), isNull); // à peine passé
    expect(e.reportToConfirm(2100, TravelDirection.forward)?.id, 'r:abc');
    expect(e.reportToConfirm(2150, TravelDirection.forward), isNull); // déjà demandé
  });

  test('signalement sans PK ignoré', () {
    expect(RoadAnnotation.fromReport({'id': 'x', 'category': 'danger', 'pk_m': null, 'lon': 0, 'lat': 0}), isNull);
  });
}
