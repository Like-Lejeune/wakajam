"""Envoi des SMS (codes de vérification).

« console » écrit le message dans les journaux du serveur : développement et tests seulement.
Pour la production, ajouter un fournisseur ici (agrégateur SMS local, Orange SMS API, MTN…) et le
choisir avec SMS_PROVIDER. L'interface est volontairement minimale.
"""

import logging

from app.core.config import settings

log = logging.getLogger("wakajam.sms")


class SmsNotAvailable(RuntimeError):
    pass


class SmsSender:
    name = "abstract"

    def send(self, phone: str, text: str) -> None:  # pragma: no cover - interface
        raise NotImplementedError


class ConsoleSms(SmsSender):
    name = "console"

    def send(self, phone: str, text: str) -> None:
        log.warning("SMS (console) vers %s : %s", phone, text)


def get_sender() -> SmsSender:
    if settings.sms_provider == "console":
        return ConsoleSms()
    raise SmsNotAvailable(f"Fournisseur SMS inconnu : {settings.sms_provider}")
