# OctoFree 🐙 — Client OctoPrint Android Open Source

<p align="center">
  <strong>Client mobile Flutter 100 % libre, gratuit et sans publicité pour piloter et surveiller vos imprimantes 3D sous OctoPrint — inspiré par l'ergonomie d'OctoApp et la robustesse d'OctoPod.</strong>
</p>

<p align="center">
  <a href="https://github.com/Tahlasandale/octofree/releases/latest/download/OctoFree.apk">
    <img src="https://img.shields.io/github/v/release/Tahlasandale/octofree?label=Download%20APK%20Android&style=for-the-badge&logo=android&logoColor=11111B&color=89B4FA" alt="Download APK" />
  </a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47.7-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-3.13.5-0175C2?logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Platform-Android-00C4B4" alt="Platform Android" />
  <img src="https://img.shields.io/badge/API-OctoPrint%20REST%20%2B%20SockJS-13C100" alt="OctoPrint API" />
  <img src="https://img.shields.io/badge/Theme-Catppuccin%20Mocha-1E1E2E?logoColor=CDD6F4" alt="Catppuccin Mocha" />
  <img src="https://img.shields.io/badge/License-GPL--3.0-fab387" alt="License GPL-3.0" />
</p>

---

## 🎯 Pourquoi OctoFree ?

Sur Android, les clients OctoPrint modernes populaires (*OctoApp*, *Printoid*, *OctoRemote*) sont tous propriétaires (closed-source) avec des fonctionnalités verrouillées derrière des paywalls. **OctoFree** a pour objectif d'offrir une alternative moderne, fluide, open source et respectueuse de la vie privée, parfaitement utilisable en réseau local ou derrière un VPN (Tailscale, WireGuard, reverse proxy HTTPS / Basic Auth).

---

## ✨ Fonctionnalités Cibles (3 Workspaces)

### 1. 🔌 Workspace *Connect*
- **Appairage fluide (`Application Keys`)** : demande d'autorisation en un clic directement validée dans l'interface web d'OctoPrint (zéro copier-coller de clé API, avec fallback manuel disponible).
- **Découverte locale mDNS** (`_octoprint._tcp`) et support complet des accès distants (Tailscale, WireGuard, HTTPS, Basic Auth, headers custom).
- **Multi-imprimantes** : gestion et bascule instantanée entre plusieurs instances OctoPrint.

### 2. 🛠️ Workspace *Prepare* (Imprimante prête)
- **Contrôle manuel** : déplacements X / Y / Z, Home individuel ou global, désactivation des moteurs, extrusion / rétraction.
- **Préchauffage & Presets** : températures buse, plateau et chambre avec presets personnalisables (PLA, PETG, ABS, TPU...).
- **Gestionnaire de fichiers** : navigation locale et carte SD, tri/recherche, upload G-code, lancement d'impression, suppression et affichage des miniatures slicer.
- **Terminal G-code** : flux temps réel filtrable et envoi de commandes manuelles + macros rapides.

### 3. 🖨️ Workspace *Print* (Impression en cours)
- **Monitoring temps réel** : progression précise, temps écoulé / restant (ETA), couche courante, état imprimante via WebSocket (`/sockjs/websocket`).
- **Webcam Live** : flux MJPEG (avec support Basic Auth / multi-caméras / rotation / plein écran).
- **Graphiques de température** : courbes temps réel buse / plateau / chambre (`fl_chart`).
- **Ajustements à la volée** : Feedrate, Flowrate, vitesse ventilateur, Babystepping Z.
- **Sécurité** : Pause, Reprise, Annulation et Arrêt d'urgence (`M112`) protégés contre les appuis accidentels.

### 4. 🧩 Écosystème & Plugins (Feuille de route V2)
- Intégration progressive des plugins communautaires OctoPrint : *DisplayLayerProgress*, *Cancel Object*, *PSU Control*, *PrintTimeGenius*, *SpoolManager / Spoolman*.
- Visualiseur G-code intégré et lecture des timelapses.
- Notifications locales de suivi et alertes de fin d'impression / erreur thermique.

---

## 🏛️ Architecture Technique

```mermaid
flowchart TD
    subgraph OctoPrint["Serveur OctoPrint (LAN / Tailscale / HTTPS)"]
        REST["REST API (/api/*)"]
        WS["SockJS WebSocket (/sockjs/websocket)"]
        AppKeys["Application Keys (/plugin/appkeys/*)"]
        Cam["Webcam MJPEG / Snapshot"]
    end

    subgraph Core["Couche Domaine & Réseau (Dart pur)"]
        ApiClient["OctoPrintRestClient (Dio)"]
        WsClient["OctoPrintSocketClient (web_socket_channel)"]
        Models["Modèles Immuables (Freezed / JSON)"]
        Storage["StorageService (JSON atomique + SecureStorage)"]
    end

    subgraph State["State Management (Riverpod)"]
        PrinterProv["PrinterConnectionProvider"]
        StatusProv["PrinterStateProvider (Temps réel)"]
        FilesProv["Files & Jobs Provider"]
        SettingsProv["Settings & Profiles Provider"]
    end

    subgraph UI["Interface Flutter (Catppuccin Mocha)"]
        Connect["Connect Workspace"]
        Prepare["Prepare Workspace"]
        Print["Print Workspace"]
        Terminal["Terminal & Fichiers"]
        Settings["Paramètres & Diagnostics"]
    end

    REST <--> ApiClient
    AppKeys <--> ApiClient
    WS <--> WsClient
    ApiClient --> Models
    WsClient --> Models
    Models --> PrinterProv & StatusProv & FilesProv
    Storage <--> SettingsProv & PrinterProv
    Cam --> Print
    PrinterProv & StatusProv & FilesProv & SettingsProv --> Connect & Prepare & Print & Terminal & Settings
```

---

## 📚 Documentation du Projet

- **[Document de Conception (`docs/DESIGN.md`)](docs/DESIGN.md)** : architecture détaillée, protocole OctoPrint, choix techniques, stratégie zéro-perte et feuille de route.
- **[Guide d'Ingénierie (`agent.md`)](agent.md)** : règles strictes de développement TDD, migrations zéro-perte, conventions UI/Git et publication CI autonome.

---

## 🚀 Développement & Commandes

```bash
# Cloner le dépôt
git clone https://github.com/Tahlasandale/octofree.git
cd octofree

# Installer les dépendances (une fois le squelette Flutter initialisé)
flutter pub get

# Analyse statique (doit retourner 0 erreur, 0 warning)
flutter analyze --no-pub

# Suite de tests
flutter test --no-pub

# Compilation APK Release
flutter build apk --release
```

---

## 📄 Licence

Ce projet est distribué sous licence **GNU General Public License v3.0 (GPL-3.0)** — voir le fichier [LICENSE](LICENSE).
