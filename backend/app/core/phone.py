"""Numéros de téléphone : une seule écriture par numéro, pour qu'un compte ne soit pas créé deux fois.

Cameroun : 9 chiffres nationaux (6XXXXXXXX mobile, 2XXXXXXXX fixe), avec ou sans +237 / 00237 / 237.
Autres pays (voyageurs) : +indicatif et numéro, 8 à 15 chiffres.
"""

import re

_SEP = re.compile(r"[\s.\-()]")


class InvalidPhone(ValueError):
    pass


def normalize_phone(raw: str) -> str:
    s = _SEP.sub("", raw or "")
    if s.startswith("00"):
        s = "+" + s[2:]
    if s.startswith("+237"):
        s = s[4:]
    elif s.startswith("237") and len(s) == 12:
        s = s[3:]
    if re.fullmatch(r"[62]\d{8}", s):
        return s
    if re.fullmatch(r"\+[1-9]\d{7,14}", s):
        return s
    raise InvalidPhone("Numéro invalide : 9 chiffres au Cameroun (6XX XX XX XX), ou +indicatif pour l'étranger")


def phone_variants(raw: str) -> list[str]:
    """Écritures à essayer pour retrouver un compte créé avant la normalisation."""
    out = []
    try:
        out.append(normalize_phone(raw))
    except InvalidPhone:
        pass
    stripped = (raw or "").replace(" ", "")
    if stripped and stripped not in out:
        out.append(stripped)
    return out
