"""Découpe un axe en tronçons (200 m par défaut) depuis la ligne de commande.

Usage : python -m scripts.segment_axis YDE-DLA
Équivaut à POST /axes/{id}/segment dans l'API.
"""

import sys

from sqlalchemy import select

from app.core.config import settings
from app.db.base import SessionLocal
from app.models import Axis
from app.services.segmentation import segment_axis

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage : python -m scripts.segment_axis <CODE_AXE>")
    code = sys.argv[1]
    with SessionLocal() as db:
        axis = db.scalar(select(Axis).where(Axis.code == code))
        if axis is None:
            sys.exit(f"Axe introuvable : {code}")
        count = segment_axis(db, axis.id)
        db.commit()
        print(f"{code} : {count} tronçons de {settings.segment_length_m} m créés.")
