# OctoFree 🐙 — Client OctoPrint Android Open Source

<p align="center">
  <img src="docs/logo.png" width="180" alt="OctoFree Logo" />
</p>

<p align="center">
  <strong>Client mobile Flutter 100 % libre, gratuit et en français pour piloter et surveiller vos imprimantes 3D sous OctoPrint — design Google Pixel (Material 3 / Material You), widgets configurables, aperçu G-code couche par couche et caméra live, sans aucun plugin requis sur OctoPrint.</strong>
</p>

<p align="center">
  <a href="https://tahlasandale.github.io/octofree/">
    <img src="https://img.shields.io/badge/Site%20Officiel-GitHub%20Pages-1A6B32?style=for-the-badge&logo=githubpages&logoColor=white" alt="Site Officiel" />
  </a>
  <a href="https://github.com/Tahlasandale/octofree/releases/latest/download/OctoFree.apk">
    <img src="https://img.shields.io/github/v/release/Tahlasandale/octofree?label=Download%20APK%20Android&style=for-the-badge&logo=android&logoColor=11111B&color=13C100" alt="Download APK" />
  </a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47.7-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.13.5-0175C2?logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Platform-Android-00C4B4" alt="Platform Android" />
  <img src="https://img.shields.io/badge/Design-Material%203%20%2F%20Pixel-1A73E8" alt="Material 3" />
  <img src="https://img.shields.io/badge/OctoPrint-Z%C3%A9ro%20Plugin%20Requis-13C100" alt="Zero Plugin Required" />
  <img src="https://img.shields.io/badge/License-GPL--3.0-fab387" alt="License GPL-3.0" />
</p>

---

## 📱 Aperçu de l'Application

<table align="center">
  <tr>
    <td align="center"><strong>Tableau de bord (Impression & G-code)</strong></td>
    <td align="center"><strong>Contrôle Marlin & Jog XYZ</strong></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/dashboard_print.png" width="300" alt="Dashboard Impression" /></td>
    <td><img src="docs/screenshots/control.png" width="300" alt="Contrôle Marlin" /></td>
  </tr>
  <tr>
    <td align="center"><strong>Fichiers & Aperçu Couches</strong></td>
    <td align="center"><strong>Paramètres (Material 3 & Notifs)</strong></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/files.png" width="300" alt="Fichiers G-code" /></td>
    <td><img src="docs/screenshots/settings.png" width="300" alt="Paramètres" /></td>
  </tr>
</table>

---

## 🎯 Pourquoi OctoFree ?

Sur Android, les clients OctoPrint modernes populaires (*OctoApp*, *Printoid*, *OctoRemote*) sont propriétaires avec des paywalls. **OctoFree** propose une alternative **100 % libre, gratuite et sans publicité**, pensée pour fonctionner directement sur un **OctoPrint nu (sans plugin)** en réseau local comme via **Tailscale / WireGuard / HTTPS**.

---

## ✨ Fonctionnalités Principales

* **🎨 Design Google Pixel (Material 3 + Material You)** : couleurs dynamiques du fond d'écran (`dynamic_color`), choix Système / Clair / Sombre et couleur d'accent de secours paramétrable.
* **👆 Navigation fluide par swipe** : 4 onglets non redondants (**Tableau de bord**, **Contrôle**, **Fichiers**, **Terminal**) + Paramètres dans l'AppBar.
* **🧩 Tableau de bord 100 % modulaire & adaptatif** : basculement automatique entre disposition **Préparation** et **Impression**, avec widgets activables, masquables et réordonnables (façon OctoPrint).
* **📐 Aperçu G-code couche par couche en direct** : rendu 2D rapide en Canvas Flutter pur montrant la couche courante (déjà imprimé vs restant) et le numéro de couche `X / Y` sans aucun plugin OctoPrint.
* **📹 Caméra Live** : flux MJPEG natif (rotation 0/90/180/270°, miroir H/V, plein écran, pinch-to-zoom, multi-caméras, fallback snapshot).
* **🔔 Notifications Android riches (style OctoApp)** : barre de progression persistante en cours d'impression (couche, ETA, températures) + alertes configurables **fin de 1re couche**, **fin de 3e couche**, **fin d'impression** et pause/erreur — sans Firebase ni serveur tiers.
* **🔌 Connexion sans friction** : appairage `Application Keys`, saisie manuelle / QR, découverte mDNS locale (`_octoprint._tcp`), multi-imprimantes, Basic Auth, headers custom et tolérance certificat auto-signé.
* **🛠️ Pilotage complet Marlin** : Jog X/Y/Z, Home, moteurs, préchauffage/presets, extrusion, réglages live (Feedrate, Flowrate, Fan, Babystep `M290`), macros G-code, explorateur fichiers (local + SD + upload) et terminal temps réel.

---

## 🏛️ Architecture Technique

```mermaid
flowchart TD
    subgraph OctoPrint["Serveur OctoPrint (Zéro plugin requis)"]
        REST["REST API (/api/*)"]
        WS["SockJS WebSocket (/sockjs/websocket)"]
        AppKeys["Application Keys (/plugin/appkeys/*)"]
        Cam["Webcam MJPEG / Snapshot"]
        GcodeFile["Téléchargement .gcode"]
    end

    subgraph Core["Cœur Domaine & Réseau (Dart pur)"]
        ApiClient["OctoPrintRestClient (Dio)"]
        WsClient["OctoPrintSocketClient"]
        GcodeEngine["GcodeParser (Isolate) & LayerIndex"]
        NotifEngine["PrintMonitorService & Notifications Android"]
        Storage["AtomicJsonStore + SecureStorage"]
    end

    subgraph UI["Interface Flutter (Material 3 / Pixel)"]
        Shell["NavigationBar M3 + PageView Swipeable"]
        Dash["Tableau de bord adaptatif & Widgets configurables"]
        Control["Contrôle Marlin & Macros"]
        Files["Fichiers & Aperçu G-code"]
        Terminal["Terminal & Système"]
        Settings["Paramètres & Thème Pixel"]
    end

    REST <--> ApiClient
    AppKeys <--> ApiClient
    WS <--> WsClient
    GcodeFile --> GcodeEngine
    WsClient --> NotifEngine & GcodeEngine
    ApiClient & WsClient & GcodeEngine & Storage --> Shell
    Cam --> Dash
    Shell --> Dash & Control & Files & Terminal & Settings
```

---

## 📚 Documentation du Projet

- **[Document de Conception (`docs/DESIGN.md`)](docs/DESIGN.md)** : spécifications complètes, architecture, protocole OctoPrint, parseur G-code, notifications Android et pipeline CI/CD.
- **[Guide d'Ingénierie (`agent.md`)](agent.md)** : règles strictes de TDD local, persistance zéro-perte, sécurité imprimante 3D et publication CI autonome.

---

## 🚀 Développement & Commandes

```bash
# Cloner le dépôt
git clone https://github.com/Tahlasandale/octofree.git
cd octofree

# Installer les dépendances
flutter pub get

# Porte de validation locale (obligatoire avant chaque push)
flutter analyze --no-pub
flutter test --no-pub

# Compilation APK Release Android
flutter build apk --release
```

---

## 📄 Licence

Ce projet est distribué sous licence **GNU General Public License v3.0 (GPL-3.0)** — voir le fichier [LICENSE](LICENSE).
