# Drittkomponenten

Beim Bauen (`Scripts/bundle-runtime.sh`) werden diese Komponenten in die `.app` gebündelt.
Sie liegen nicht in diesem Repository.

| Komponente | Lizenz | Quelle |
|---|---|---|
| **onvif-server** (Commit `7aa2c54`) – virtuelle ONVIF-Geräte aus RTSP-Streams | MIT, © 2024 Daniela Hasenbring | https://github.com/daniela-hase/onvif-server |
| **Node.js** (v26.15.1) | MIT und Drittlizenzen, siehe `Runtime/node/LICENSE` | https://nodejs.org |
| **Keystone** (Commit `069b8d4`) – virtueller UniFi AI Key/AI Port | Apache-2.0 (Lizenz und NOTICE liegen in `Runtime/keystone/`) | https://github.com/seeARMS/keystone |
| **CPython** 3.13 (python-build-standalone) | PSF-Lizenz | https://github.com/astral-sh/python-build-standalone |
| Python-Abhängigkeiten von Keystone (`aiohttp`, `cryptography`, `numpy`, `onnxruntime`, `pillow`, `pyyaml`, `tokenizers`, …) | jeweils eigene Lizenz, siehe `Runtime/keystone/*.dist-info` | PyPI |
| **ffmpeg** (statischer Build, Quelle über `Scripts/fetch-ffmpeg.sh` frei zu wählen) | bisher verwendet: Build 9.1 von ffmpeg.martin-riedl.de (SHA-256 `1f66e9a6…ba61ae1`), GPL v3 – wird nur als eigener Prozess gestartet, nicht gelinkt und nicht im Repository abgelegt | https://ffmpeg.org |
| npm-Abhängigkeiten von onvif-server (`soap`, `xml2js`, `node-tcp-proxy`, `node-uuid`, `argparse`, `yaml`, `simple-node-logger-se`) | jeweils eigene Lizenz, siehe `Runtime/onvif-server/node_modules/*/LICENSE` | npm |

Die Lizenztexte von onvif-server und Node.js werden mit in die `.app` kopiert.

## Änderung an onvif-server

`Scripts/bundle-runtime.sh` ersetzt beim Bündeln in `src/onvif-server.js` das feste Modell `'Cardinal'` durch den Kameranamen aus der Konfiguration (`Model: this.config.name`). Protect leitet daraus den Standardnamen ab; vorher hießen alle Kameras „Onvif Cardinal“. Sonst bleibt der Quelltext unverändert.
