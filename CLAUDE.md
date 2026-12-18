# CLAUDE.md – Hinweise für Claude Code

## Projekt
Native macOS-Menüleisten-App (Swift/SwiftUI), die den gebündelten onvif-server (Node) betreibt:
virtuelle ONVIF-Kameras vor RTSP-Kameras, damit UniFi Protect sie aufnehmen kann. **Ohne Homebrew**,
Laufzeit (Node + onvif-server) wird in die `.app` gebündelt. Muster wie `home-assistant`/`ntp-server`.

## Architektur
- `CameraBridgeApp.swift` – `MenuBarExtra`, `AppEnvironment` (Manager), Menüleisten-Symbol je Zustand.
- `Models.swift` – `Camera`/`StreamProfile`, `DefaultCameras` (eine Beispielkamera), `CameraStore` (JSON in
  `~/Library/CameraBridge/cameras.json`).
- `ConfigWriter.swift` – erzeugt die onvif-server-YAML; `validate` prüft doppelte IP/Port/MAC/UUID.
- `BridgeController.swift` – Node-Kindprozess: Start/Stopp/Neustart, Backoff-Neustart, Log-Erfassung.
  Startet nur, wenn alle Bridge-IPs auf dem Mac vorhanden sind.
- `NetworkHelper.swift` – Alias-IPs: Boot-LaunchDaemon `app.camerabridge.aliases` (Skript
  `/usr/local/libexec/camerabridge-aliases.sh`) per einmaligem Admin-Prompt (`osascript`, wie ntp-server).
- `HealthMonitor.swift` – TCP-Probe je Kamera (virtuelle Adresse + echte Kamera) alle 10 s.
- `Paths.swift`, `LogStore.swift`, `AppSettings.swift`, `LoginItemManager.swift`, `Views/*`.
- `Scripts/bundle-runtime.sh` (Node von nodejs.org, SHA-256-geprüft; onvif-server auf festem Commit),
  `Scripts/make-app.sh` (bauen, bündeln, von innen nach außen signieren).

## Build & Test
```bash
./Scripts/bundle-runtime.sh && ./Scripts/make-app.sh
open dist/CameraBridge.app
# Laufzeit isoliert prüfen (Testkonfig auf freien Ports):
cd dist/CameraBridge.app/Contents/Resources/Runtime/onvif-server && ../node/bin/node main.js /pfad/test.yaml
```
Build nie, solange die App aus diesem `dist/` läuft (make-app.sh bricht dann ab).

## Fallen (alle am echten Aufbau belegt)
- **Protect unterscheidet virtuelle Kameras nach der IP**, nicht nach MAC/UUID/Port. Jede Kamera braucht eine eigene IP.
- **Advanced Adoption in Protect nur mit `IP:Port`.** Ohne Port: „Invalid credentials“, keine Verbindung.
- **Node unter macOS liefert für Interfaces die MAC `02:00:00:00:00:00`** → onvif-server findet die IP nicht per MAC;
  daher in der Config immer `hostname` setzen.
- **Ports < 1024 auf eine konkrete IP binden → EACCES** (ohne root). ONVIF-Ports > 1024 wählen.
- **Hintergrundjobs aus der Bash-Sitzung werden beendet** – Prozesse über die App oder einen Terminal-Tab starten.
- **Alle virtuellen Kameras hießen in Protect gleich** („Onvif Cardinal“): onvif-server meldet fest das Modell
  `Cardinal`. `bundle-runtime.sh` patcht es per `sed` auf den Kameranamen (bricht ab, wenn der Patch nicht greift).
  Schon aufgenommene Kameras behalten ihren Namen; dort in Protect einmal umbenennen.
- **Der Mac erreicht seine eigenen Alias-IPs nicht** (Route REJECT, "Host is down"): lokale Clients wie Keystone/ffmpeg
  scheitern an der Bridge. Der Alias-Dienst setzt deshalb je Alias eine Host-Route über `127.0.0.1` (lo0).
- **ProxyManager leitet Port 80/443 jeder Zieladresse auf Caddy um** (pf-Anchor `com.proxymanager`) → TLS-Alert
  "internal error" auf anderen 443-Diensten (Keystone-AI-Port). Ausnahme: `/etc/pf.anchors/com.proxymanager.exclude`.
- **Python/ffmpeg nie neu signieren.** Die macOS-Freigabe „Lokales Netzwerk“ hängt an der Signatur-Kennung
  (`python3.13`, ad hoc). Neu signiert (Kennung `python3`, Hardened Runtime) → Keystone-Daemon bekommt
  `No route to host` zur UniFi-Konsole; im Log `nehelper: allowed by preference … but received prompt`.
- Aqara-RTSP: Port 8554, Pfade `/ch1` (Haupt) / `/ch2` (Sub), SDP ohne SPS/PPS (stört Protect nicht).

## Stil & Konventionen
- Deutsch in UI und Kommentaren, knapp, keine unnötigen Abhängigkeiten.
- Neutrale Bezeichner, keine Personennamen: Bundle-ID `app.camerabridge`, Daemon `app.camerabridge.aliases`.
- Offen: Keystone (virtueller AI Port) als zweite gebündelte Komponente, Kamera-Editor in den Einstellungen,
  Mail bei Störungen (wie bei den anderen Apps).
