# Document de Conception — OctoFree (Client OctoPrint Android en Flutter)

> **Statut** : Conception verrouillée — prêt pour implémentation TDD One-Shot (v1.0.0)  
> **Cible** : Android (Flutter 3.47.7 / Dart 3.13.5)  
> **Langue** : Français uniquement  
> **Design System** : Google Material 3 + Material You (`dynamic_color`, style Google Pixel)  
> **Licence** : GPL-3.0 (100 % libre, gratuit, sans publicité ni télémétrie)

---

## 1. Vision & Objectifs Produit

**OctoFree** est un client mobile Android 100 % open source pour **OctoPrint**, conçu pour fonctionner **sans aucun plugin requis côté serveur** (OctoPrint nu / stock), aussi bien sur le réseau local que derrière un VPN (**Tailscale**, WireGuard) ou un reverse proxy HTTPS / Basic Auth.

### Piliers produit non négociables
1. **Design Google Pixel (Material 3 + Material You)** : sobre, natif, épuré, utilisant `dynamic_color` (couleurs extraites du fond d'écran sur Android 12+), choix de thème (**Système / Clair / Sombre**) et couleur d'accent de secours **paramétrable**.
2. **Modularité inspirée d'OctoPrint** : un maximum d'éléments configurables, en particulier les **widgets du Tableau de bord** (afficher/masquer, réordonner par glisser-déposer, mode compact/étendu, profils distincts en mode *Préparation* et *Impression*).
3. **Deux priorités fonctionnelles cœur** :
   - **Aperçu G-code couche par couche en direct** (Canvas 2D Flutter pur, zéro plugin requis) montrant la progression réelle de la buse et de la couche en cours.
   - **Caméra live** (MJPEG fluide, rotation, miroir, plein écran, zoom, multi-caméras, fallback snapshot).
4. **Notifications Android riches style OctoApp (sans serveur tiers)** : barre de progression persistante en cours d'impression + alertes par jalons (**fin de 1re couche**, **fin de 3e couche**, **fin d'impression**, pause/erreur), détectées nativement grâce à l'index G-code + `progress.filepos`.
5. **Qualité & Fiabilité** : développement en **TDD strict** (tests locaux exhaustifs), persistance zéro-perte, mises à jour APK sans désinstallation (keystore release fixe) et CI/CD GitHub Actions rapide (build APK + Release + screenshots auto).

---

## 2. Expérience Utilisateur & Navigation

### 2.1 Navigation par Swipe (`PageView`) + `NavigationBar` Material 3
* **4 onglets principaux** sans redondance, accessibles à la fois par la `NavigationBar` Material 3 en bas **et par swipe horizontal fluide** de gauche à droite :
  1. **Tableau de bord** *(basculement automatique intelligent entre la disposition **Préparation** quand l'imprimante est idle et la disposition **Impression** quand un print est actif — avec bouton de bascule manuelle si besoin)*
  2. **Contrôle** *(Jog X/Y/Z, Home, moteurs, préchauffage + presets Marlin, extrusion/rétraction, réglages live Feedrate/Flowrate/Fan/Babystep, macros G-code)*
  3. **Fichiers** *(arborescence locale + SD, tri/recherche, upload, lancement, suppression, aperçu G-code avant impression)*
  4. **Terminal** *(console G-code temps réel, filtres température/bruit, saisie rapide, historique de commandes, commandes système)*
* **Paramètres** : accessibles directement depuis l'icône d'engrenage dans l'AppBar (et depuis l'écran de connexion), pour garder la navigation par swipe dédiée au pilotage.
* **Sélecteur d'imprimante** : pilule Material 3 dans l'AppBar affichant le nom de l'imprimante active + pastille d'état (`Connectée`, `Impression`, `Reconnexion…`, `Hors ligne`) permettant de basculer entre plusieurs instances OctoPrint en un tap.

### 2.2 Widgets Configurables du Tableau de bord (Style OctoPrint)
Chaque widget est une carte Material 3 indépendante (`Card.filled` / `surfaceContainerLow`) que l'utilisateur peut **activer, masquer, réordonner (drag & drop) et configurer (compact / étendu)** indépendamment pour le mode **Préparation** et le mode **Impression** :

| Widget | Description | Défaut *Préparation* | Défaut *Impression* |
| :--- | :--- | :---: | :---: |
| **Caméra Live** | Flux MJPEG, rotation 0/90/180/270°, flip H/V, plein écran, pinch-to-zoom, snapshot | Visible | Visible (en haut) |
| **Aperçu G-code (Couches)** | Rendu 2D temps réel de la couche courante (imprimé vs restant) + sélecteur de couche | Masqué | Visible |
| **Statut & Progression Job** | Nom du fichier, barre linéaire/circulaire, %, couche `X/Y`, temps écoulé, ETA, Pause/Resume/Cancel | Compact | Visible |
| **Températures & Graphique** | Buse, plateau (et chambre si présent), consignes éditables en 1 tap + courbe live `fl_chart` | Visible | Visible |
| **Réglages Live** | Curseurs/paliers Feedrate (%), Flowrate (%), Ventilateur (%), Babystep Z (`M290`) | Masqué | Visible |
| **Contrôles Rapides / Jog** | Pad X/Y/Z compact, Home, désactivation moteurs (`M84`), presets chauffe (PLA/PETG/ABS/TPU) | Visible | Masqué |
| **Macros G-code** | Boutons personnalisables (ex. Charger/Décharger filament, Nivellement, Nettoyer buse) | Visible | Masqué |
| **Connexion Imprimante** | Port série, baudrate, profil, boutons Connecter / Déconnecter (comme panneau OctoPrint) | Visible si déconnecté | Masqué |

### 2.3 Design System Material 3 / Google Pixel
* **Dynamic Color** : utilise `dynamic_color` (`ColorScheme.fromDynamicColor`) pour adopter nativement la palette Monet du téléphone (Pixel / Android 12+).
* **Fallback & Personnalisation** : sélecteur dans les Paramètres :
  - Mode d'affichage : **Système**, **Clair**, **Sombre** (AMOLED optionnel).
  - Couleurs dynamiques du fond d'écran : **Activé / Désactivé**.
  - Couleur d'accent de secours (si Dynamic Color désactivé ou Android < 12) : **Vert OctoPrint (`#13C100`)**, Bleu Pixel (`#1A73E8`), Indigo, Ambre, Corail, Sarcelle.
* **Typographie** : Roboto / Google Sans style Material 3 avec **chiffres tabulaires (`tabularFigures`)** sur toutes les températures, pourcentages, coordonnées et chronos pour zéro saut visuel.
* **Sécurité matérielle** : confirmation explicite obligatoire pour **Annuler l'impression**, **Arrêt d'urgence (`M112`)**, **Redémarrage/Extinction hôte** et **Suppression de fichier**.

---

## 3. Architecture Logicielle & Stack Technique

### 3.1 Arborescence `lib/`
```text
lib/
├── main.dart
├── app.dart
├── core/
│   ├── api/
│   │   ├── octoprint_rest_client.dart      # Client Dio (REST /api/*)
│   │   ├── octoprint_socket_client.dart    # Client WebSocket (/sockjs/websocket)
│   │   ├── appkeys_service.dart            # Flux /plugin/appkeys/*
│   │   └── mdns_discovery_service.dart     # Découverte LAN _octoprint._tcp
│   ├── gcode/
│   │   ├── gcode_parser.dart               # Parseur G-code pur Dart (exécuté en Isolate)
│   │   ├── gcode_layer_index.dart          # Index couche -> [startByte, endByte, Z, segments]
│   │   └── gcode_layer_painter.dart        # CustomPainter 2D ultra-rapide
│   ├── models/                             # Modèles immuables (JSON strictement additif)
│   │   ├── printer_profile.dart
│   │   ├── printer_state.dart
│   │   ├── job_state.dart
│   │   ├── temperature_sample.dart
│   │   ├── octo_file.dart
│   │   ├── dashboard_layout.dart
│   │   ├── gcode_macro.dart
│   │   └── app_settings.dart
│   ├── storage/
│   │   ├── atomic_json_store.dart          # Écritures .tmp + rename() + .prev.json + Anti-Wipe
│   │   └── secret_store.dart               # Wrapper FlutterSecureStorage (clés API / Basic Auth)
│   └── notifications/
│       ├── print_monitor_service.dart      # Suivi progression + détection jalons couches
│       └── notification_service.dart       # Notifications Android persistantes + alertes
├── providers/                              # State Management (Riverpod)
├── theme/                                  # ThemeData Material 3 + Dynamic Color
├── widgets/
│   ├── dashboard/                          # Les 8 widgets modulaires configurables
│   ├── webcam/                             # Lecteur MJPEG + Snapshot + Plein écran
│   └── common/                             # Dialogues de confirmation, badges état, etc.
└── screens/
    ├── home_shell.dart                     # NavigationBar M3 + PageView swipeable
    ├── connect/                            # Onboarding, mDNS, AppKeys, profils
    ├── dashboard/                          # Dashboard adaptatif + éditeur de layout
    ├── control/                            # Contrôle complet Marlin
    ├── files/                              # Explorateur local/SD + upload + aperçu G-code
    ├── terminal/                           # Console G-code live + commandes système
    └── settings/                           # Thème Pixel, notifications, presets, diagnostics
```

### 3.2 Dépendances 100 % libres (MIT / BSD / Apache-2.0)

| Domaine | Package | Usage |
| :--- | :--- | :--- |
| State Management | `flutter_riverpod` | État réactif testable sans contexte Flutter |
| Réseau REST | `dio` | Intercepteurs (`X-Api-Key`, Basic Auth, custom headers), timeouts Tailscale, upload multipart, tolérance SSL auto-signé configurable |
| Temps réel | `web_socket_channel` | Flux `/sockjs/websocket` + reconnexion exponentielle bornée |
| Découverte LAN | `bonsoir` | Scan mDNS `_octoprint._tcp` |
| Design Material You | `dynamic_color` | Palette dynamique Google Pixel Android 12+ |
| Graphiques | `fl_chart` (MIT) | Courbes de température buse / plateau / chambre |
| Stockage sécurisé | `flutter_secure_storage` | Clés API et identifiants Basic Auth dans Android Keystore |
| Stockage local | `path_provider` | Fichiers JSON atomiques (`profiles.json`, `settings.json`, cache G-code) |
| Fichiers & QR | `file_picker`, `mobile_scanner` | Upload `.gcode` depuis Android + scan QR code de clé API |
| Notifications | `flutter_local_notifications` + `flutter_foreground_task` | Barre de progression persistante + alertes jalons en arrière-plan |

*(Aucune dépendance propriétaire ni Firebase : 100 % autonome et compilable librement.)*

---

## 4. Spécifications Techniques Critiques

### 4.1 Protocole OctoPrint (Zéro Plugin Requis)
1. **Appairage `Application Keys`** :
   - `GET /plugin/appkeys/probe` (`204`) → `POST /plugin/appkeys/request` (`{"app": "OctoFree"}`) → polling 1 s sur `Location` (`202` en attente → `200` avec `api_key`, ou `404` refusé).
   - Fallback manuel + scan QR code + Basic Auth + headers HTTP custom + option certificat HTTPS auto-signé.
2. **Temps réel `/sockjs/websocket`** :
   - Récupération de session passive via `POST /api/login` (`{"passive": true}` + `X-Api-Key`) → `{name, session}`.
   - Ouverture de `ws(s)://<host>/sockjs/websocket` puis envoi immédiat de `{"auth": "<name>:<session>"}`.
   - Consommation des messages `current`, `history`, `event`, `slicingProgress`.
   - Reconnexion exponentielle (1 s → 2 s → 4 s → 8 s → 15 s max) avec compteur `connectGeneration` (pattern OctoPod anti-socket orphelin).
3. **Commandes Firmware Marlin (toutes éditables dans Paramètres)** :
   - Températures : REST `/api/printer/tool`, `/api/printer/bed`, `/api/printer/chamber`
   - Mouvements : REST `/api/printer/printhead` (`jog`, `home`, `feedrate`)
   - Extrusion / Flow : REST `/api/printer/tool` (`extrude`, `flowrate`)
   - Ventilateur : `M106 S<0-255>` / `M107` via `/api/printer/command`
   - Babystepping Z : `M290 Z<offset>` (paliers ±0.01 / ±0.02 / ±0.05 / ±0.10 mm)
   - Moteurs off : `M84` (ou `M18`)
   - Arrêt d'urgence : `M112` (toujours avec confirmation explicite)
   - Presets par défaut : **PLA** (200°C / 60°C), **PETG** (235°C / 75°C), **ABS** (245°C / 100°C), **TPU** (220°C / 50°C), **Refroidir** (0°C / 0°C).

### 4.2 Aperçu G-code Couche par Couche (Sans Plugin)
Comment afficher la couche exacte et la progression visuelle sur un **OctoPrint nu** :
1. Lorsqu'un job est actif (ou qu'un fichier est ouvert dans *Fichiers*), OctoFree télécharge le `.gcode` en streaming via `GET /downloads/files/{origin}/{path}` (mis en cache local avec vérification de taille/date pour ne jamais le retélécharger inutilement).
2. Un parseur Dart pur exécuté dans un **`Isolate`** (zéro freeze UI) parcourt le fichier ligne par ligne en suivant l'offset octet exact (`byteOffset`) :
   - Détecte les changements de couche via `G0`/`G1` avec nouvelle hauteur `Z` + extrusion (`E` positif), ainsi que les commentaires slicer (`;LAYER:`, `;LAYER_CHANGE`, `;Z:`) quand présents.
   - Enregistre pour chaque couche : `layerIndex`, `zHeight`, `startByte`, `endByte`, et la liste compacte des segments d'extrusion `(x1, y1, x2, y2, byteOffset)` + déplacements (optionnels).
3. En cours d'impression, à chaque tick WebSocket (`progress.filepos`) :
   - Recherche binaire `O(log N)` de la couche courante à partir de `filepos` → on connaît immédiatement **`currentLayer / totalLayers`** sans aucun plugin !
   - Le `GcodeLayerPainter` (Canvas 2D) dessine :
     - la couche précédente en filigrane léger,
     - les segments de la couche courante **déjà imprimés** (`segment.byteOffset <= filepos`) dans la couleur primaire Material You,
     - les segments **restants** de la couche en gris atténué,
     - la position actuelle de la buse (point lumineux).
   - L'utilisateur peut aussi faire glisser un slider pour inspecter n'importe quelle couche (avec bouton « Retour au direct »).

### 4.3 Caméra Live (MJPEG + Snapshot)
* Récupération automatique de l'URL webcam depuis `GET /api/settings` (`webcam.streamUrl` / `webcam.snapshotUrl`, avec résolution des URLs relatives par rapport à l'hôte OctoPrint — indispensable avec Tailscale).
* **Lecteur MJPEG natif** via stream HTTP multipart (`Dio` `ResponseType.stream`) avec support complet **Basic Auth**, **headers custom** et **certificat auto-signé**.
* **Transformations configurables** : rotation (0°, 90°, 180°, 270°), miroir horizontal/vertical, ratio d'aspect, mode plein écran immersif avec pinch-to-zoom (`InteractiveViewer`).
* **Fallback Snapshot** automatique ou manuel (économie de data mobile) et **pause immédiate du flux** dès que l'appli passe en arrière-plan ou que le widget n'est plus visible.

### 4.4 Notifications Android Style OctoApp (Sans Serveur Tiers)
* **Service de suivi Android (`Foreground Service`)** : démarre automatiquement (si activé dans les paramètres) dès qu'une impression est en cours, et s'arrête automatiquement dès la fin ou l'annulation du print.
* **Notification persistante de progression** :
  - Utilise la barre de progression native Android (`showProgress: true`, `maxProgress: 100`, `progress`, `ongoing: true`, `onlyAlertOnce: true`, compatible avec les notifications améliorées Pixel / Android).
  - Affiche : nom du fichier, pourcentage, **couche `X / Y`**, **temps restant (ETA)**, et **températures Buse / Plateau**.
* **Alertes jalons configurables** (canal haute priorité avec son/vibration, anti-doublon par `jobId`) :
  - **Fin de la 1re couche** (`currentLayer >= 2` alors que la couche 1 était en cours) — activée par défaut.
  - **Fin de la 3e couche** (`currentLayer >= 4` alors que la couche 3 était en cours) — activée par défaut.
  - **Fin d'impression** (transition `Printing → Operational` avec progression ≥ 99 % ou événement `PrintDone`) — avec capture snapshot caméra si disponible.
  - **Pause / Erreur / Échec** (`PrintFailed`, `Error`, `Paused`).
  - L'utilisateur peut ajouter/modifier ses propres jalons (ex. couche N ou pourcentage %).

---

## 5. Persistance Zéro-Perte & Mises à Jour APK

* **Secrets** : clés API et mots de passe Basic Auth chiffrés dans `FlutterSecureStorage` (Android Keystore). Jamais dans les fichiers JSON ni dans les logs.
* **Données structurées** : `profiles.json`, `app_settings.json`, `dashboard_layouts.json`, `macros.json` écrits de façon **atomique** (`.tmp` + `flush` + `rename()`), avec backup `.prev.json`, `schemaVersion` additif et **Anti-Wipe Shield** (une liste vide ne peut jamais écraser un fichier non vide sans action explicite).
* **Mises à jour APK sans désinstallation** : `applicationId` figé (`com.tahlasandale.octofree`) + **keystore release dédié** stocké en secrets GitHub Actions + incrément strict de `+build` à chaque release.

---

## 6. Stratégie TDD & Pipeline CI/CD

### 6.1 TDD Strict en Local (Porte de Validation Obligatoire)
Tous les tests tournent en local **avant chaque push** :
1. **Tests unitaires purs (`test/core/`)** :
   - Protocole REST (`Dio` mocké), flux `appkeys` complet, handshake & reconnexion WebSocket `/sockjs/websocket`.
   - Parseur G-code (`gcode_parser_test.dart`) : détection couches Z/extrusion, commentaires slicer, mapping `filepos → currentLayer`, gros fichiers et cas limites.
   - Moteur de jalons de notifications (`print_monitor_service_test.dart`) : déclenchement exact fin couche 1, fin couche 3, fin d'impression, zéro doublon, reprise après reconnexion.
   - Stockage atomique (`atomic_json_store_test.dart`) : écritures concurrentes, récupération `.prev.json`, rétrocompatibilité schéma, Anti-Wipe Shield (via `Directory.systemTemp.createTempSync()`).
2. **Tests Widgets (`test/ui/`)** :
   - Respect strict de la règle `FakeAsync` (zéro `dart:io` ni réseau réel dans `testWidgets`).
   - Swipe `PageView`, basculement auto *Préparation ↔ Impression*, personnalisation des widgets du Dashboard, confirmations obligatoires (`Cancel`, `M112`), rendu `GcodeLayerPainter`.
3. **Tests Golden Screenshots (`test/screenshots/generate_screenshots_test.dart`)** :
   - Génère automatiquement les captures propres (données de démo réalistes) dans `docs/screenshots/` pour le `README.md`.

### 6.2 CI/CD GitHub Actions (Rapide, Calquée sur `flashcards`)
Les tests étant validés en local avant push, la CI reste rapide et dédiée à la compilation, la release et les captures :
1. **`.github/workflows/release.yml`** (déclenché sur push `main` / tag `v*` / `workflow_dispatch`) :
   - Setup Java 17 + Flutter 3.47.7 (avec cache) → `flutter pub get`.
   - Décodage du keystore release depuis les GitHub Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`).
   - `flutter build apk --release` (Android uniquement, pas de build Web).
   - Packaging `OctoFree.apk`, `OctoFree-<tag>.apk`, et checksums `.sha256`.
   - Publication automatique sur **GitHub Releases** (`softprops/action-gh-release@v2`).
2. **`.github/workflows/screenshots.yml`** (déclenché sur push `main` modifiant `lib/**`, `test/screenshots/**`, `pubspec.yaml`) :
   - `flutter test --update-goldens test/screenshots/generate_screenshots_test.dart`.
   - Commit & push automatique dans `docs/screenshots/` avec `[skip ci]` si une capture a changé.
