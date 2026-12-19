"""Crée le premier compte administrateur.

Usage : python -m scripts.create_admin <telephone> "<nom>"
Le mot de passe est demandé au clavier (il n'apparaît pas dans l'historique).
"""

import getpass
import sys

from sqlalchemy import select

from app.core.security import hash_password
from app.db.base import SessionLocal
from app.models import User, VoicePreference
from app.models.enums import Role

if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit('Usage : python -m scripts.create_admin <telephone> "<nom>"')
    phone = sys.argv[1]
    name = sys.argv[2] if len(sys.argv) > 2 else None
    password = getpass.getpass("Mot de passe (8 caractères minimum) : ")
    if len(password) < 8:
        sys.exit("Mot de passe trop court.")
    with SessionLocal() as db:
        if db.scalar(select(User).where(User.phone == phone)):
            sys.exit("Ce numéro existe déjà.")
        user = User(phone=phone, full_name=name, role=Role.admin, password_hash=hash_password(password))
        user.voice_preference = VoicePreference(enabled_categories=[])
        db.add(user)
        db.commit()
        print(f"Administrateur créé : {phone}")
