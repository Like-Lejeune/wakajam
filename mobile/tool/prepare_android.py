"""Prépare le projet Android après `flutter create` : nom, permissions, intentions, réseau.

Usage, depuis mobile/ :
  flutter create --project-name wakajam --org cm.wakajam --platforms android .
  python3 tool/prepare_android.py [--http]

--http autorise un serveur sans HTTPS (essais sur le réseau local). Jamais pour une version publiée.
Relancer le script ne change rien de plus.
"""

import pathlib
import re
import sys

PERMISSIONS = ["INTERNET", "ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION", "FOREGROUND_SERVICE",
               "FOREGROUND_SERVICE_LOCATION", "POST_NOTIFICATIONS", "WAKE_LOCK"]
QUERIES = """    <queries>
        <intent><action android:name="android.intent.action.TTS_SERVICE" /></intent>
        <intent><action android:name="android.intent.action.DIAL" /><data android:scheme="tel" /></intent>
        <intent><action android:name="android.intent.action.SENDTO" /><data android:scheme="mailto" /></intent>
"""

path = pathlib.Path("android/app/src/main/AndroidManifest.xml")
if not path.exists():
    sys.exit("Lancez d'abord : flutter create --project-name wakajam --org cm.wakajam --platforms android .")
s = path.read_text(encoding="utf-8")

for name in reversed(PERMISSIONS):
    line = f'<uses-permission android:name="android.permission.{name}" />'
    if line not in s:
        s = s.replace("<application", f"{line}\n    <application", 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="WakaJam"', s, count=1)
if "TTS_SERVICE" not in s:
    if "<queries>" in s:
        s = re.sub(r"[ \t]*<queries>\n", lambda _: QUERIES, s, count=1)
    else:
        s = s.replace("</manifest>", QUERIES + "    </queries>\n</manifest>")
s = re.sub(r'\s*android:usesCleartextTraffic="[^"]*"', "", s)
# Aucune sauvegarde automatique : le jeton et les trajets en attente restent sur ce téléphone
extra = ' android:allowBackup="false"' if "android:allowBackup" not in s else ""
if "--http" in sys.argv:
    extra += ' android:usesCleartextTraffic="true"'
s = s.replace("<application", "<application" + extra, 1)
path.write_text(s, encoding="utf-8")

# Test d'exemple de Flutter : il cible une autre application
pathlib.Path("test/widget_test.dart").unlink(missing_ok=True)
print("Projet Android prêt" + (" (HTTP autorisé)" if "--http" in sys.argv else ""))
