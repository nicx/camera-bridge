# Camera Bridge (macOS Menüleisten-App)

Macht Kameras, die kein ONVIF sprechen (z. B. Aqara G100/G410/G5 Pro mit RTSP), für **UniFi Protect**
verfügbar – ohne die Kameras aus Apple Home / HomeKit Secure Video zu nehmen. Die App betreibt eine
Reihe **virtueller ONVIF-Kameras**, die den RTSP-Stream der echten Kamera durchreichen.
Protect nimmt sie wie normale ONVIF-Kameras auf (Daueraufnahme, Timeline).

Stack: Swift · SwiftUI `MenuBarExtra` · gebündelte **Node.js**-Laufzeit · [onvif-server](https://github.com/daniela-hase/onvif-server) (MIT).
**Ohne Homebrew, ohne Docker** – wie die anderen nicx-Menüleisten-Apps bringt die `.app` alles selbst mit.

## Wie es funktioniert

```
Kamera ──RTSP──► Camera Bridge (Mac) ──ONVIF + RTSP──► UniFi Protect
   └──HomeKit──► Apple Home (HKSV, unabhängig davon)
```

- **Jede Kamera bekommt eine eigene IP-Adresse auf dem Mac.** Protect hält zwei virtuelle Kameras mit
  derselben IP für dasselbe Gerät (getestet: die zweite ersetzt die erste, auch bei verschiedener MAC und UUID).
  Die Adressen sind Alias-IPs auf einem VLAN-Interface (z. B. 192.168.10.10–.15 in einem Kamera-VLAN). Das Setzen von
  Aliasen braucht root: die App installiert dafür einen kleinen Boot-LaunchDaemon per einmaligem
  Admin-Prompt (wie `ntp-server`).
- **Aufnahme in Protect nur über „Advanced Adoption“ mit `IP:Port`.** Ohne Port verbindet sich Protect nicht
  (Fehlermeldung „Invalid credentials“). Die automatische Erkennung findet die virtuellen Kameras nicht.
- Benutzer/Passwort in Protect = die RTSP-Zugangsdaten der **echten** Kamera.
- Node liefert unter macOS für Netzwerkschnittstellen nur eine Platzhalter-MAC; deshalb setzt die App
  `hostname` und eine virtuelle MAC je Kamera selbst.

## Menü

- Status (`Bridge läuft · 6/6 Kameras ok`), Start / Stopp / Neustart (Auto-Neustart mit Backoff bei Absturz)
- Kameraliste mit Status (● ok, ◐ Kamera nicht erreichbar, ✕ virtuelle Adresse antwortet nicht);
  Klick kopiert die Adresse für Protect
- „Netzwerk-Adressen einrichten…“ (Alias-IPs + Boot-Dienst), Protokollfenster, „Beim Anmelden starten“

## Konfiguration

`~/Library/CameraBridge/cameras.json` (beim ersten Start mit einer Beispielkamera angelegt).
Pro Kamera: Name (ohne Leerzeichen), Zieladresse der echten Kamera, `bridgeIP`, `onvifPort`, `rtspPort`
(lokaler Durchleitungsport, pro Kamera eindeutig), virtuelle MAC, UUID sowie Haupt-/Substream
(`/ch1`, `/ch2`, Auflösung, Bitrate). Nach Änderungen: Einstellungen → „Neu laden“.
Die erzeugte onvif-server-Konfiguration liegt daneben (`onvif-server.yaml`).

Das VLAN-Interface legst du in den Systemeinstellungen → Netzwerk an (oder per `networksetup -createVLAN`);
der Mac braucht darin eine eigene Adresse.

## Keystone (KI-Erkennung)

Optional: Einstellungen → „Keystone verwenden“. Die App richtet dann einen virtuellen **UniFi AI Port** ein
([Keystone](https://github.com/seeARMS/keystone), Apache-2.0, nur AI-Port-Modus ohne Datenbank). In Protect den
AI Port aufnehmen und den Kameras zuordnen; Person, Fahrzeug, Tier und Paket werden dann lokal erkannt.
Protect nimmt den AI Port nur über TCP 443 an – das öffnet unter macOS nur launchd, deshalb läuft Keystone als
LaunchDaemon (Prozess als angemeldeter Nutzer) und braucht einmalig den Admin-Prompt. Die AI-Port-Adresse ist eine
weitere Alias-IP (Platzhalter 192.168.1.250, in den Einstellungen anzupassen). Läuft ein Reverse-Proxy mit pf-Umleitung von 443 (ProxyManager), wird das
Netz des AI Ports von der Umleitung ausgenommen.

## Bauen

Voraussetzungen: macOS 14+, Apple Silicon, Xcode Command Line Tools. Beim Bauen wird Netzwerk gebraucht
(Node von nodejs.org, SHA-256 geprüft; onvif-server von GitHub; npm-Pakete).

```bash
./Scripts/bundle-runtime.sh   # Node, onvif-server, Python 3.13, Keystone nach ./Runtime
FFMPEG_URL=… FFMPEG_SHA256=… ./Scripts/fetch-ffmpeg.sh   # nur für Keystone
./Scripts/make-app.sh         # App bauen, bündeln, signieren (Standard: "nicx Selfsign", sonst ad-hoc)
open dist/CameraBridge.app
```

## Bekannte Grenzen

- Die virtuellen Kameras melden keine ONVIF-Ereignisse (Bewegung); Protect erkennt Bewegung selbst aus dem Bild.
- Snapshots sind nicht eingerichtet; an manchen Stellen in Protect erscheint nur das ONVIF-Logo.
- Die G410 liefert auf `/ch1` laufend H.264-Decoderfehler (fehlende PPS) und läuft deshalb auf `/ch2`.
- Keystone braucht ein statisches ffmpeg (`Scripts/fetch-ffmpeg.sh`, Quelle und SHA-256 per Umgebungsvariable).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Gebündelte Drittkomponenten: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
