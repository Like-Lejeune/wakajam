import 'package:flutter_test/flutter_test.dart';
import 'package:wakajam/domain/phone.dart';

void main() {
  test('normalise les écritures camerounaises', () {
    for (final raw in ['677 12 34 56', '+237 677-12-34-56', '00237677123456', '237677123456']) {
      expect(normalizePhone(raw), '677123456', reason: raw);
    }
    expect(normalizePhone('222 23 45 67'), '222234567');
  });

  test('garde les numéros étrangers', () {
    expect(normalizePhone('+1 514 555 0199'), '+15145550199');
  });

  test('refuse les numéros invalides', () {
    for (final raw in ['12345', '77712345', '+237 77 12 34', 'abc', '']) {
      expect(normalizePhone(raw), isNull, reason: raw);
    }
  });

  test('affiche un numéro lisible', () {
    expect(formatPhone('677123456'), '677 12 34 56');
    expect(formatPhone('+15145550199'), '+15145550199');
  });
}
