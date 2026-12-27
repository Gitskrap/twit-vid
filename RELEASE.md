# Compilation, signature, publication et mise à jour

La [dernière publication](https://github.com/Gitskrap/twit-vid/releases/latest) contient l’APK ARM64 et son fichier SHA-256. Le candidat 0.42.1 utilise le numéro de compilation 43 ; sa publication reste à vérifier.

## Candidats 0.42.1

- Correctifs locaux de quarantaine/relance et du retour J’aime, tests de pagination et resynchronisation du lockfile. Validation locale : 216 tests réussis, analyse à 85 issues baseline.
- Les références actives sont alignées dans pubspec.yaml, le rapport de diagnostic et twitter-video-android.yml. L’historique des versions précédentes n’est pas réécrit.
- PR, compilation CI signée, publication des deux assets, empreinte, signature et installation sur appareil : non validés à ce stade. Ne pas déclarer cette version disponible avant ces contrôles.

## Version 0.42.0 vérifiée le 12 décembre 2026

- [PR nº 17](https://github.com/Gitskrap/twit-vid/pull/17), [tests de la PR](https://github.com/Gitskrap/twit-vid/actions/runs/48962014883) et [compilation sur master](https://github.com/Gitskrap/twit-vid/actions/runs/48962217541) réussis. Les deux exécutions ont validé 210 tests sur 53 fichiers. L’analyse Flutter ne signale aucune erreur bloquante. Deux avertissements de code inutilisé et des remarques de style subsistent.
- Le [commit applicatif 81eed90](https://github.com/Gitskrap/twit-vid/commit/81eed90b0cd4f056cc4243fc7411341dccd3efcf) correspond à la [publication v0.42.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.42.0). La vérification de la dernière version publique a retrouvé les deux fichiers attendus par le service de mise à jour.
- [APK ARM64 signé](https://github.com/Gitskrap/twit-vid/releases/download/v0.42.0/Twitter-video-0.42.0-arm64.apk) de 63 638 468 octets. L’empreinte recalculée après téléchargement correspond au [fichier SHA-256](https://github.com/Gitskrap/twit-vid/releases/download/v0.42.0/Twitter-video-0.42.0-arm64.apk.sha256) et au condensat fourni par GitHub.

SHA-256 de l’APK

    863a186c5bd959abf3c680a37c711cd5f7b6dec39aae2c04f02dcb3a1e18c150

La signature APK v2 et les condensats des données ont été vérifiés sur les deux versions. Le certificat de signature est identique à celui de la 0.41.0. Le manifeste conserve fr.twittervideo.client, passe de 41 à 42 et annonce 0.42.0. L’installation sur appareil, les transferts via Android, la lecture de flux X en direct et le comportement d’un Chromecast physique restent à contrôler. Voir [KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## Préparer une version

1. Lire AGENTS.md et les limites, attendre GO si une série de retours est en attente.
2. Relever version et build dans pubspec.yaml, latest release et état de master. Pour une version applicative, incrémenter pubspec, app_version du rapport diagnostic et attentes de tests, paramètres --build-name / --build-number, noms APK/checksum/tag et notes du workflow.
3. Mettre à jour CHANGELOG.md, TWITTER-VIDEO.md, README et docs concernées. Préférer une branche/PR et fusion après revue ; ne pas publier avant validation. Ne jamais modifier les secrets.
4. Utiliser Flutter 3.47.6 et JDK 17. Les PR et la branche principale installent les dépendances, exécutent l’analyse puis tous les fichiers de tests Flutter. Seul un déclenchement manuel depuis la branche principale signe et publie le paquet.

```bash
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter build apk --release --target-platform android-arm64
```

## Signature permanente

Android application ID fr.twittervideo.client et même clé à chaque version. Secrets GitHub Actions : ANDROID_KEYSTORE_BASE64 et ANDROID_SIGNING_PASSWORD. La CI reconstruit android/twitter-video-release.p12 et android/key.properties (alias twittervideo, mots de passe fournis via secrets), permissions restrictives, suppression des fichiers temporaires en fin de job. Ne jamais demander, afficher, committer ou embarquer les valeurs. Si la clé est perdue, l'installation par-dessus l'app existante peut devenir impossible.

## Publication

Seul un déclenchement manuel depuis la branche principale construit le fichier Twitter-video-X.Y.Z-arm64.apk et son empreinte .sha256. Un push ou une PR exécute uniquement les contrôles, sans signature, artefact APK ni publication. Le workflow conserve les deux fichiers dans les artefacts GitHub Actions pendant 30 jours lors d’une publication manuelle. Il crée ou reprend un brouillon, téléverse chaque fichier avec trois tentatives au maximum, vérifie les deux noms et rend la version publique. Le remplacement de fichiers est réservé au brouillon. Une version déjà publiée arrête le workflow avant le téléversement dans Releases.

### Vérifications après publication

```bash
gh run list --workflow twitter-video-android.yml --branch master
gh run view <run-id>
gh release view vX.Y.Z --json tagName,isDraft,assets,url
gh release download vX.Y.Z -p 'Twitter-video-*-arm64.apk*'
sha256sum -c Twitter-video-X.Y.Z-arm64.apk.sha256
```

Si possible, contrôler aussi la signature avec apksigner verify --print-certs et comparer le certificat à une version installable précédente. Ne déclarer disponible qu'après vérification du résultat CI, du bon tag publié et des deux assets. Si erreur 422 ou fichier absent, examiner les logs, relancer uniquement les jobs échoués si pertinent, vérifier les assets. Ne pas désactiver le checksum pour contourner une publication incomplète.

## Mise à jour intégrée

lib/features/update/app_update_service.dart : GET public https://api.github.com/repos/Gitskrap/twit-vid/releases/latest ; comparaison des versions, sélection du nom APK attendu et du checksum, validation des URLs HTTPS GitHub du dépôt, téléchargement en cache privé, SHA-256 calculé pendant le streaming, rejet si absent ou différent, appel natif d'installation. startup_update_check déclenche la vérification après déverrouillage. Écran Paramètres → Mises à jour permet vérification manuelle et progression. Android affiche sa confirmation normale, pas d'installation silencieuse. Pas de token GitHub dans l'APK : seuls les secrets de signature restent dans Actions.

## Modifications documentaires

Ne pas incrémenter pubspec/version pour du Markdown seul. Un commit purement documentaire peut utiliser le marqueur [skip ci] pour éviter des contrôles inutiles. Ne pas utiliser ce marqueur pour une modification applicative ou de workflow. Les pushs normaux ne publient plus d’APK. Vérifier ensuite que la dernière release n'a pas changé. Renseigner les résultats de validation et les limites dans KNOWN_ISSUES.md ; ne jamais prétendre qu'un test matériel a été exécuté sans preuve.


Référence de publication suivante vérifiée : v0.34.0, CI [46480945459](https://github.com/Gitskrap/twit-vid/actions/runs/46480945459), APK et SHA-256 présents. v0.35.0 en préparation ; ne la déclarer publiée qu'après vérification des deux assets.


v0.35.0 : CI [46964815267](https://github.com/Gitskrap/twit-vid/actions/runs/46964815267) réussie, APK et SHA-256 présents. v0.36.0 en préparation ; tests de variantes, curseurs, déduplication et cache dans test/features/search/video_search_utils_test.dart (déjà dans la suite CI). Vérifier analyse, tests, build et deux assets avant de déclarer la version disponible.


v0.36.0 : CI [46969975820](https://github.com/Gitskrap/twit-vid/actions/runs/46969975820) réussie, APK et SHA-256 vérifiés. v0.37.0 : nouveaux tests dans video_search_utils_test.dart et fresh_video_queue_test.dart, déjà inclus dans la CI ; vérifier la publication des deux assets.


v0.37.0 : CI [47386077942](https://github.com/Gitskrap/twit-vid/actions/runs/47386077942) réussie, APK et SHA-256 présents. v0.38.0 : tests de cooldown, cache positif, durée préchargée, codes HTTP dans les suites existantes. Vérifier analyse, tests, compilation Kotlin et publication des deux assets ; Cast arrière-plan et retrait des récentes exigent un test Android/Chromecast réel.


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.


## v0.40.0 — Animation de swipe

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.


## v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.
