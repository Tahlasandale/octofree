# `agent.md` — Guide d'Ingénierie, TDD, Sécurité, Migrations & Release Autonome (OctoFree)

Ce document définit les règles strictes de conception, de développement, de test, de versioning et de publication continue du projet **OctoFree** (`octofree`). Tout agent intervenant sur ce dépôt doit s'y conformer sans exception.

---

## 1. Priorité Absolue : Zéro-Perte de Données & Sécurité Impression 3D

### 1.1 Persistance, Rétrocompatibilité & Mises à jour APK
1. **Aucun profil d'imprimante, disposition de widgets, preset, macro ou réglage ne doit être perdu lors d'une mise à jour APK** :
   - Les données structurées (`profiles.json`, `app_settings.json`, `dashboard_layouts.json`, `macros.json`) sont persistées en **JSON versionné** (`schemaVersion`) et **strictement additif** : toute nouvelle clé ajoutée à un modèle doit être optionnelle à la lecture (`fromJson`) avec une valeur par défaut sûre, sans jamais écraser ni ignorer les clés existantes.
   - Les secrets (clés API OctoPrint, identifiants Basic Auth, headers sensibles) sont stockés **exclusivement** dans `FlutterSecureStorage` et ne doivent **jamais** être écrits en clair dans les logs, exports ou fichiers JSON non chiffrés.
2. **Installation / Mise à jour Android (APK) sans désinstallation** :
   - **Ne jamais modifier** `applicationId` (`com.tahlasandale.octofree`) ni la signature release dans `android/app/build.gradle.kts`, afin que l'installation d'une nouvelle APK s'effectue toujours en mise à jour par-dessus l'ancienne sans désinstallation.
   - Toujours incrémenter strictement `+build` (`versionCode`) dans `pubspec.yaml` à chaque release.
3. **Écritures atomiques & Bouclier Anti-Écrasement (*Anti-Wipe Shield*)** :
   - Toute écriture JSON sur disque doit passer par un fichier temporaire (`.tmp` + `flush: true`) suivi d'un `rename()` atomique, en conservant la version précédente valide dans `.prev.json`.
   - Les écritures concurrentes doivent passer par une file sérialisée afin d'éliminer toute race condition.
   - Une liste vide (`0` profil) ne doit **jamais** écraser un `profiles.json` existant non vide, sauf suppression explicite du dernier profil par l'utilisateur (`allowEmptyOverwrite: true`).

### 1.2 Invariants de Sécurité Matérielle & Zéro Plugin Requis
1. **Fonctionnement garanti sur OctoPrint nu (sans plugin)** :
   - Aucune fonctionnalité cœur (monitoring, aperçu G-code couche par couche, caméra MJPEG, notifications de progression et jalons couche 1 / couche 3 / fin d'impression, contrôles Marlin) ne doit dépendre d'un plugin OctoPrint externe.
2. **Actions destructives / critiques toujours confirmées** :
   - `Annuler l'impression`, `Arrêt d'urgence (M112)`, `Redémarrer / Éteindre le serveur` et `Supprimer un fichier` doivent obligatoirement passer par une confirmation explicite dans l'UI.
3. **Vérité de l'état de connexion** :
   - Ne jamais afficher des températures ou une progression périmées comme si elles étaient temps réel. Toute coupure WebSocket doit basculer immédiatement l'état visuel en `Reconnexion…` ou `Hors ligne`.
4. **Cycle de vie réseau & batterie** :
   - Toute reconnexion WebSocket doit utiliser un backoff exponentiel borné et un compteur de génération (`connectGeneration`) pour éviter les sockets orphelins.
   - Sur `AppLifecycleState.paused` / `detached`, couper proprement les flux MJPEG actifs et flusher les écritures locales en attente (le Foreground Service de notification reste actif uniquement si un print est suivi).

---

## 2. Méthodologie de Planification & Cadrage

Avant d'écrire du code pour toute nouvelle fonctionnalité :
1. **Prise de connaissance globale** : explorer parallèlement le cœur métier (`core/api`, `core/gcode`, `core/models`, `core/storage`, `core/notifications`, `providers`), la couche UI (`theme`, `widgets`, `screens`) et la configuration/tests (`pubspec.yaml`, `.github/workflows`, `test/`).
2. **Levée complète des ambiguïtés** : valider toute zone d'ombre métier, protocole OctoPrint, UX ou edge case avant implémentation.
3. **Plan d'implémentation ordonné** : découper par dépendances (Modèles → API/G-code/Stockage/Notifs → Providers → Widgets → Écrans → Goldens/CI) avec critères de vérification explicites.

---

## 3. Développement en TDD Strict (Red → Green → Refactor)

1. **Tests d'abord** : pour chaque pilier fonctionnel ou correctif, écrire les tests ciblés en premier, puis implémenter jusqu'au vert.
2. **Couverture obligatoire des invariants** :
   - **Protocole OctoPrint** : parsing des payloads `current`/`history`/`event` SockJS, handshake `auth`, flux `appkeys` (probe → request → polling `202` → `200`/`404`), gestion des erreurs HTTP (`401`, `403`, `409`, timeouts Tailscale/VPN), reconnexion WebSocket sans fuite.
   - **Parseur G-code & Couches** : indexation `filepos → currentLayer / totalLayers`, détection couches sur G-code avec et sans commentaires slicer, extraction segments d'extrusion, performances sur gros fichiers.
   - **Notifications & Jalons** : détection exacte fin 1re couche, fin 3e couche, fin d'impression, pause/erreur, anti-doublon par job, arrêt automatique du suivi en fin de print.
   - **Persistance** : rétrocompatibilité JSON entre versions de schéma, round-trip complet (profils + layouts widgets + macros + réglages), Anti-Wipe Shield, écritures concurrentes (≥ 20 mutations parallèles), récupération sur `.prev.json`.
   - **UI & Sécurité** : tests widgets vérifiant le swipe `PageView`, le basculement auto *Préparation ↔ Impression*, la réorganisation/visibilité des widgets, les confirmations sur actions critiques (`Cancel`, `M112`) et l'affichage hors ligne.
3. **Règle `FakeAsync` dans `testWidgets`** :
   - Ne **jamais** exécuter de vraies écritures `dart:io` asynchrones, de vrais appels réseau ni appeler `getApplicationDocumentsDirectory()` dans `testWidgets` (risque de blocage sous `FakeAsync`).
   - Utiliser des doubles/mocks en mémoire pour `OctoPrintRestClient`, `OctoPrintSocketClient`, `AtomicJsonStore` et `SecretStore` dans `testWidgets`, et tester toute la persistance disque dans des `test()` purs avec `Directory.systemTemp.createTempSync()`.
4. **Porte de validation locale obligatoire avant commit/push** *(d'autant plus critique que la CI ne ré-exécute pas la suite complète pour rester rapide)* :
   - `/home/bison/dev/flutter/bin/flutter analyze --no-pub` → **0 erreur, 0 warning**.
   - `/home/bison/dev/flutter/bin/flutter test --no-pub` → **100 % des tests au vert**.
   - `/home/bison/dev/flutter/bin/flutter test --update-goldens test/screenshots/generate_screenshots_test.dart` si l'UI a évolué (supprimer tout dossier `test/screenshots/failures/` résiduel).

---

## 4. Conventions Techniques & UI du Projet

- **Langue** : 100 % **Français** naturel dans toute l'interface utilisateur.
- **Design System** : **Google Material 3 + Material You (`dynamic_color`)** façon Google Pixel, avec choix Système / Clair / Sombre et couleur d'accent de secours paramétrable dans les Paramètres. Chiffres tabulaires (`tabularFigures`) obligatoires pour les télémétries live (températures, ETA, pourcentages, couche).
- **Navigation** : `NavigationBar` Material 3 couplée à un `PageView` permettant le **swipe horizontal fluide** entre les 4 onglets (*Tableau de bord*, *Contrôle*, *Fichiers*, *Terminal*) ; *Paramètres* dans l'AppBar.
- **Contrôleurs & Cycle de vie** :
  - Tout `TextEditingController`, `PageController`, `AnimationController`, `StreamSubscription`, `Timer` ou `WebSocketChannel` doit être libéré (`dispose()` / `cancel()` / `sink.close()`) proprement.
  - Ne **jamais** muter un provider ou appeler `notifyListeners()` de façon synchrone dans `State.dispose()`.
- **Licences des dépendances** :
  - N'ajouter **aucune** dépendance propriétaire ou à licence commerciale restrictive (ex. pas de *Syncfusion*, pas de Firebase obligatoire). Privilégier MIT / BSD / Apache-2.0.

---

## 5. Règles Git, Commits Réguliers, Push & Publication Autonome de Release

1. **Commits atomiques et réguliers** :
   - Découper le travail en commits propres, logiques et compilables (`feat(scope): ...`, `fix(scope): ...`, `test: ...`, `docs: ...`, `chore: ...`).
   - Vérifier `git status` avant chaque commit : **ne jamais commiter** de fichiers `.apk`, de dossiers `build/`, de keystores (`.jks`, `.keystore`, `key.properties`), ni d'artefacts `test/screenshots/failures/`.
   - Bump de version dans `pubspec.yaml` (`X.Y.Z+build`) avant le push final d'une release sur `main`.
2. **Push & Déclenchement CI rapide** :
   - Pousser sur `origin main` (`git push origin main`).
   - Ne pas pousser de tag `v*` en double manuellement si le push sur `main` déclenche déjà `.github/workflows/release.yml` (qui dérive automatiquement le tag depuis `pubspec.yaml`).
   - Les tests unitaires et widgets étant validés en local avant le push, `release.yml` exécute uniquement le build APK Release signé Android + publication GitHub Release, et `screenshots.yml` met à jour `docs/screenshots/` automatiquement (`[skip ci]`).
3. **Vérification obligatoire de la compilation et de la publication de la Release** :
   - Après chaque push sur `main`, **attendre et vérifier systématiquement** l'exécution complète de GitHub Actions (`gh run list`, `gh run watch <run_id> --exit-status`).
   - Vérifier que la GitHub Release correspondante est bien **publiée** avec ses artefacts (`OctoFree.apk`, `OctoFree-<tag>.apk`, `.sha256`) via `gh release view <tag>`.
4. **Débogage 100 % autonome en cas d'échec CI / Release** :
   - Si le build APK, les screenshots ou la publication de release échoue :
     1. Récupérer immédiatement les logs d'erreur (`gh run view <run_id> --log-failed`).
     2. Identifier la cause racine et appliquer le correctif localement **sans demander l'avis de l'utilisateur**.
     3. Revalider localement (`flutter analyze --no-pub` et `flutter test --no-pub`).
     4. Commiter le correctif, re-pousser sur `origin main`, et suivre la nouvelle exécution CI jusqu'à la publication complète et vérifiée de la release.
