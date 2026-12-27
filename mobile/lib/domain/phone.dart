/// Numéros de téléphone : mêmes règles que le serveur (backend/app/core/phone.py).
/// Cameroun : 9 chiffres (6XXXXXXXX mobile, 2XXXXXXXX fixe), avec ou sans +237.
/// Étranger : +indicatif et numéro.
String? normalizePhone(String raw) {
  var s = raw.replaceAll(RegExp(r'[\s.\-()]'), '');
  if (s.startsWith('00')) s = '+${s.substring(2)}';
  if (s.startsWith('+237')) {
    s = s.substring(4);
  } else if (s.startsWith('237') && s.length == 12) {
    s = s.substring(3);
  }
  if (RegExp(r'^[62]\d{8}$').hasMatch(s)) return s;
  if (RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(s)) return s;
  return null;
}

/// « 677123456 » → « 677 12 34 56 » ; les numéros étrangers restent tels quels.
String formatPhone(String phone) {
  if (RegExp(r'^\d{9}$').hasMatch(phone)) {
    return '${phone.substring(0, 3)} ${phone.substring(3, 5)} ${phone.substring(5, 7)} ${phone.substring(7)}';
  }
  return phone;
}

const phoneHelp = '9 chiffres au Cameroun (6XX XX XX XX), ou +indicatif à l\'étranger';
