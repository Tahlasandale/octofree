# Document de Conception — OctoFree (Client OctoPrint Flutter)

> **Statut** : Conception initiale (v0.1)  
> **Cible principale** : Android (Flutter 3.47.7 / Dart 3.13.5)  
> **Licence** : GPL-3.0 (100 % libre, gratuit, sans télémétrie ni paywall)

---

## 1. Vision & Positionnement

### Constat
Sur Android, il n'existe pas de client OctoPrint open source moderne activement maintenu :
- Les applications populaires (*OctoApp*, *Printoid*, *OctoRemote*) sont **closed-source** avec fonctionnalités payantes.
- Les anciens projets open source Android (*bq/OctoPrint-AndroidApp*, *nairbspace/octoandroid*, *kenthinson/OpenOcto*) sont abandonnés depuis 2017–2020.
- *Mobileraker* est une excellente vitrine d'architecture Flutter moderne, mais cible **Klipper/Moonraker** et utilise désormais une licence propriétaire non-commerciale (*Mobileraker License v2*).
- *OctoPod* (`gdombiak/OctoPod`, Apache-2.0) est la référence open source la plus complète pour l'API OctoPrint et ses plugins, mais reste exclusivement iOS/Apple.

### Objectif d'OctoFree
Combiner le meilleur de ces trois mondes dans une application **Flutter 100 % libre** :
1. **Ergonomie OctoApp** : 3 workspaces clairs (*Connect* → *Prepare* → *Print*) qui s'adaptent automatiquement à l'état de l'imprimante.
2. **Robustesse protocole OctoPod** : implémentation complète et résiliente de l'API REST OctoPrint, du flux temps réel `/sockjs/websocket`, de l'appairage `appkeys` et des plugins communautaires.
3. **Qualité d'ingénierie moderne** : architecture modulaire Riverpod + Freezed + Dio, TDD strict, persistance zéro-perte, et releases APK automatisées par GitHub Actions.

---

## 2. Architecture Logicielle

### 2.1 Découpage en couches (`lib/`)

```text
lib/
├── main.dart
├── app.dart
├── core/
│   ├── api/                  # Client REST (Dio), WebSocket (/sockjs/websocket), AppKeys
│   │   ├── octoprint_rest_client.dart
│   │   ├── octoprint_socket_client.dart
│   │   ├── appkeys_service.dart
│   │   └── mdns_discovery_service.dart
│   ├── models/               # Modèles immuables Freezed + json_serializable
│   │   ├── printer_profile.dart
│   │   ├── printer_state.dart
│   │   ├── job_state.dart
│   │   ├── temperature_point.dart
│   │   ├── octo_file.dart
│   │   └── terminal_line.dart
│   ├── storage/              # Persistance atomique JSON + FlutterSecureStorage
│   │   ├── profile_storage.dart
│   │   └── settings_storage.dart
│   └── logging/              # Talker (logs réseau, socket, erreurs)
├── providers/                # State Management (Riverpod)
│   ├── profiles_provider.dart
│   ├── connection_provider.dart
│   ├── printer_state_provider.dart
│   ├── job_provider.dart
│   ├── files_provider.dart
│   ├── terminal_provider.dart
│   └── settings_provider.dart
├── theme/                    # Thème Catppuccin Mocha + composants design system
│   ├── app_theme.dart
│   └── app_colors.dart
├── widgets/                  # Composants réutilisables (jauges, cartes temp, jog pad, webcam)
└── screens/                  # Écrans principaux par workspace
    ├── connect/
    ├── prepare/
    ├── print/
    ├── files/
    ├── terminal/
    └── settings/
```

### 2.2 Stack Technique (100 % dépendances libres)

| Domaine | Package | Licence | Justification |
| :--- | :--- | :--- | :--- |
| State Management | `hooks_riverpod` + `riverpod_annotation` | MIT | Réactif, testable sans contexte Flutter, idéal pour les flux temps réel |
| Modèles & JSON | `freezed_annotation` + `json_serializable` | MIT / BSD | Immuabilité, `copyWith`, parsing défensif des payloads OctoPrint |
| Navigation | `go_router` | BSD-3 | Routage déclaratif, redirection automatique selon l'état de connexion |
| HTTP / REST | `dio` | MIT | Intercepteurs (`X-Api-Key`, Basic Auth, custom headers), gestion SSL/VPN, upload multipart |
| WebSocket | `web_socket_channel` | BSD-3 | Connexion directe sur `ws(s)://<host>/sockjs/websocket` |
| Découverte LAN | `bonsoir` | MIT | Découverte mDNS `_octoprint._tcp` sur Android |
| Webcam | `flutter_mjpeg` (ou lecteur multipart Dio) | MIT | Streaming MJPEG avec pause automatique hors écran et support headers |
| Graphiques | `fl_chart` | MIT | Courbes de température fluides sans restriction de licence commerciale |
| Stockage sécurisé | `flutter_secure_storage` | BSD-3 | Stockage chiffré (Android Keystore) des clés API et mots de passe Basic Auth |
| Diagnostics | `talker_flutter` + `talker_dio_logger` | MIT | Inspection in-app des requêtes REST et événements WebSocket |
| Notifications | `flutter_local_notifications` | BSD-3 | Alertes locales sans dépendance obligatoire à Firebase |

---

## 3. Spécification du Protocole OctoPrint

### 3.1 Connexion & Authentification
1. **Flux `Application Keys` (recommandé)** :
   - `GET /plugin/appkeys/probe` → vérifie `204 No Content`.
   - `POST /plugin/appkeys/request` avec `{"app": "OctoFree"}` → reçoit `201 Created` + header `Location`.
   - Polling toutes les 1 s sur `Location` : `202 Accepted` (en attente), `200 OK` avec `{"api_key": "..."}` (validé), `404` (refusé/expiré).
2. **Saisie manuelle / QR code** :
   - URL (`http://` ou `https://`, compatible IP Tailscale `100.x.y.z`), clé API (`X-Api-Key`), Basic Auth optionnel, headers HTTP personnalisés (reverse proxy) et option certificat auto-signé (avec avertissement explicite).
3. **Handshake WebSocket (`/sockjs/websocket`)** :
   - Récupération d'une session via `POST /api/login` (`{"passive": true}`) avec `X-Api-Key` pour obtenir `name` + `session`.
   - Ouverture de `ws(s)://<host>/sockjs/websocket`.
   - Envoi immédiat de `{"auth": "<name>:<session>"}` pour activer les messages temps réel (`current`, `history`, `event`, `plugin`).
   - Reconnexion exponentielle bornée (1s → 2s → 4s → 8s → 15s max) + génération de connexion (`connectGeneration`) pour éviter toute course entre reconnexions (pattern éprouvé d'OctoPod).

### 3.2 Endpoints REST MVP
- **Serveur & Connexion** : `GET /api/version`, `GET /api/settings`, `GET /api/connection`, `POST /api/connection`
- **Imprimante** : `GET /api/printer`, `POST /api/printer/printhead` (`jog`, `home`, `feedrate`), `POST /api/printer/tool` (`target`, `extrude`, `flowrate`), `POST /api/printer/bed` (`target`), `POST /api/printer/command` (G-code brut / macros)
- **Jobs** : `GET /api/job`, `POST /api/job` (`start`, `pause`, `resume`, `cancel`)
- **Fichiers** : `GET /api/files?recursive=true`, `POST /api/files/local` (upload), `POST /api/files/{location}/{path}` (`select` + `print`), `DELETE /api/files/{location}/{path}`
- **Système & Timelapses** : `GET /api/system/commands`, `POST /api/system/commands/{source}/{action}`, `GET /api/timelapse`

---

## 4. Design System & UX

### 4.1 Direction Visuelle
- **Palette** : **Catppuccin Mocha** sombre (`#11111B` Crust, `#181825` Mantle, `#1E1E2E` Base, `#313244` Surface0, `#CDD6F4` Text, `#89B4FA` Blue, `#A6E3A1` Green, `#F9E2AF` Yellow, `#FAB387` Peach, `#F38BA8` Red) — lisible dans un atelier sombre ou de nuit sans éblouir.
- **Typographie** : police lisible avec chiffres tabulaires (`fontFeatures: [FontFeature.tabularFigures()]`) pour les températures, pourcentages et chronomètres afin d'éviter tout tremblement visuel lors des mises à jour temps réel.
- **Navigation** : `BottomNavigationBar` avec `type: BottomNavigationBarType.fixed` (4 onglets : *Imprimante*, *Fichiers*, *Terminal*, *Paramètres*) + sélecteur d'imprimante rapide dans l'AppBar.

### 4.2 Garde-fous Sécurité Impression 3D
- **Confirmation explicite** (dialogue ou glisser-pour-confirmer) obligatoire pour :
  - Annuler une impression (`Cancel`)
  - Arrêt d'urgence (`M112`)
  - Redémarrage / Extinction du serveur hôte (`/api/system/commands`)
  - Suppression de fichier G-code
- **Indicateur d'état persistant** : bannière/pastille claire indiquant `Connecté`, `Reconnexion…` ou `Hors ligne` (jamais de valeurs périmées présentées comme temps réel).
- **Économie batterie & bande passante** : mise en pause automatique du flux MJPEG et gestion propre du WebSocket sur `AppLifecycleState.paused`.

---

## 5. Persistance & Stratégie Zéro-Perte

Conformément aux standards d'ingénierie du projet (`agent.md`) :
- **Séparation secrets / données** :
  - Clés API et mots de passe Basic Auth stockés exclusivement dans `FlutterSecureStorage` (clé indexée par `profileId`).
  - Profils d'imprimantes (nom, URL, presets de température, macros G-code, préférences UI) stockés dans des fichiers JSON atomiques (`profiles.json`, `app_settings.json`).
- **Écritures atomiques** : toute écriture passe par `<file>.tmp` (`flush: true`) puis `rename()`, avec conservation d'un miroir `.prev.json`.
- **Schéma strictement additif** : `schemaVersion` dans chaque JSON, lecture tolérante aux champs manquants (`fromJson` avec valeurs par défaut sûres).
- **Anti-Wipe Shield** : une liste vide en mémoire ne doit jamais écraser un `profiles.json` non vide sur disque sauf suppression explicite du dernier profil par l'utilisateur.
- **Mises à jour APK sans désinstallation** : `applicationId` fixe (`com.tahlasandale.octofree`) et signature release constante.

---

## 6. Feuille de Route

### Phase 0 — Fondation (Actuelle)
- [x] Création du dépôt local & distant (`Tahlasandale/octofree`)
- [x] Documentation initiale (`README.md`, `docs/DESIGN.md`, `agent.md`, `LICENSE`)
- [ ] Initialisation du squelette Flutter + CI GitHub Actions (`.github/workflows/release.yml`)

### Phase 1 — MVP Connecté (`v0.1.0`)
- [ ] Couche `core/api` (REST Dio + WebSocket `/sockjs/websocket` + `appkeys`) testée en TDD
- [ ] Stockage sécurisé & profils multi-imprimantes (`Connect` workspace)
- [ ] Tableau de bord temps réel : état, températures live + graphique `fl_chart`, progression job, Pause/Resume/Cancel sécurisé
- [ ] Flux webcam MJPEG

### Phase 2 — Pilotage Complet (`v0.5.0`)
- [ ] Workspace `Prepare` : Jog X/Y/Z, Home, extrusion/rétraction, presets de chauffe
- [ ] Gestionnaire de fichiers (local + SD, upload, lancement, suppression)
- [ ] Terminal G-code temps réel + macros personnalisées
- [ ] Ajustements live (Feedrate, Flowrate, Fan, Babystep Z)
- [ ] Découverte mDNS locale (`_octoprint._tcp`)

### Phase 3 — Parité OctoApp & Écosystème (`v1.0.0`)
- [ ] Support plugins OctoPrint (*DisplayLayerProgress*, *Cancel Object*, *PSU Control*, *PrintTimeGenius*, *Spoolman*)
- [ ] Miniatures slicer + Visualiseur G-code intégré
- [ ] Timelapses + Notifications locales
- [ ] Tests Golden UI + Publication APK signée sur GitHub Releases
