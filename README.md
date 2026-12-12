# <img src="assets/app_icon.png" alt="Icône de Twitter vidéo" width="40" /> Twit Vid — Twitter vidéo

**Twit Vid** est un client Android open source, développé en **Flutter**, pour regarder les **vidéos publiques de X (Twitter)** dans un fil vertical, sans l'interface classique du réseau social.

> **Dépôt GitHub :** `Gitskrap/twit-vid`  
> **Nom sur le téléphone :** **Twitter vidéo**  
> [Télécharger la dernière version Android ARM64 et son fichier SHA-256](https://github.com/Gitskrap/twit-vid/releases/latest)

Ce projet est un **fork indépendant de [XFlow](https://github.com/Alchemist-Aloha/xflow)**. Il n'est ni développé ni approuvé par X Corp.

## Nouveautés de la version 0.42.0

L’historique des vidéos vues survit au nettoyage automatique du cache. Un refus masque la vidéo, puis son effet sur les thèmes voisins diminue pendant 30 jours. Pour bloquer un hashtag durablement, utiliser la liste noire. Un refus depuis un profil retire immédiatement la vidéo de la liste. La reprise du Cast tient compte de la dernière sélection du téléphone.

## Fonctionnalités

- **Fil plus stable (0.28.0)** : le lecteur conserve les vidéos visibles pendant les rafraîchissements, évite de reproposer les découvertes déjà regardées, déduplique les médias et recherche de nouveaux résultats sans répéter inutilement les mêmes pages.
- **Fil « Vidéos » personnalisé** : recommandations issues des **J’aime enregistrés dans l’application**, des vidéos effectivement regardées, des comptes suivis localement et des hashtags favoris.
- **Vidéos de plus de 15 secondes uniquement** dans le fil, les recherches, les hashtags et les profils (v0.35.0) ; durée inconnue vérifiée avant lecture locale. Les favoris déjà enregistrés restent accessibles.
- **J’aime et Je n’aime pas privés à l’application** : aucune action de like/dislike envoyée au compte X. Un 👎 masque la vidéo et réduit les propositions similaires.
- **Compteurs publics de X** : le nombre de J’aime affiché reste celui communiqué par X, et non celui des réactions locales.
- **Onglet J’aime** : grille des vidéos aimées localement, accès au lecteur vertical et retrait des favoris. Les métadonnées aimées sont protégées du nettoyage du cache ; il ne s’agit pas de téléchargements hors ligne.
- **Hashtags favoris et blacklist** : suivre un thème pour améliorer les recommandations, ou exclure les vidéos portant certains hashtags.
- **Abonnements locaux** : ajouter ou retirer des comptes publics dans l'application sans les suivre sur X ; l'accès aux vidéos dépend toutefois des sources disponibles.
- **Recherche de vidéos et de hashtags** : tentative par X, source publique de secours, puis résultats déjà présents dans le cache si le réseau ou les services échouent.
- **Lecteur vertical** : défilement fluide, barre de progression manipulable, son coupé au démarrage, mode paysage et plein écran conservé lors du changement de vidéo.
- **Diagnostic anonyme automatique**. L’export volontaire couvre jusqu’à 7 jours et 100 000 événements, sans identifiants, comptes, abonnements, hashtags, recherches ni URL.
- **Téléchargement MP4**. Sur les vidéos compatibles, toucher la flèche vers le bas. Android prend en charge le téléchargement, y compris pendant une diffusion Cast. Sur Android 10 et les versions suivantes, le fichier apparaît dans Téléchargements. Sur les versions antérieures, il se trouve dans le dossier de l’application. Les favoris restent indépendants de ces fichiers.
- **Lecture manuelle**. Quand la lecture automatique est désactivée, toucher le bouton central pour démarrer la vidéo. Le bouton de pause reste disponible avec les commandes du lecteur.
- **Mises à jour intégrées** : après déverrouillage, l'application vérifie automatiquement les nouvelles GitHub Releases ; une page dans les paramètres permet aussi la vérification manuelle, le téléchargement avec progression et l'installation confirmée par Android. Les APK sont contrôlés par SHA-256 avant installation.
- **Google Cast (bêta)** : relais Wi-Fi local, volume, lecture/pause, position distante, seek et synchronisation du téléphone avec la vidéo diffusée ; enchaînement automatique à valider sur un récepteur réel.
- **Cache et historique locaux** : mémorisation des vidéos vues pour limiter les répétitions entre les sessions.

Les fonctionnalités dépendant de X ou d'un service public tiers peuvent être limitées, interrompues ou retourner des résultats incomplets. L'enchaînement Cast reste à valider selon les téléviseurs et les formats vidéo.

## Diagnostic de fiabilité du fil (0.28.0)

Les rapports anonymes disposent de nouveaux événements techniques : `dislikeAdvanceRequested`, `dislikeAdvanceConfirmed`, `dislikeAdvanceNoNext`, `feedRepeatedCandidatesFiltered`, `feedNoFreshCandidates`, `feedRefreshCoalesced` et `feedLoadCooldown`. Ils enregistrent des catégories, quantités regroupées et temps relatifs uniquement — **jamais** d'identifiants de vidéos, de comptes, de hashtags ou de recherche.

## Installer sur Android

1. Ouvrir la [page des versions](https://github.com/Gitskrap/twit-vid/releases/latest).
2. Télécharger le fichier **`Twitter-video-…-arm64.apk`** de la dernière version.
3. L'ouvrir sur un téléphone Android ARM64 et autoriser l'installation depuis cette source si Android le demande.
4. Pour les prochaines mises à jour, installer le nouvel APK **par-dessus l'application existante** : le paquet Android et la signature doivent rester identiques.

La [dernière version](https://github.com/Gitskrap/twit-vid/releases/latest) contient l’APK signé et son fichier de contrôle.

L'accès à un compte X est facultatif pour les fonctions locales, mais certaines vidéos ou certaines recherches peuvent nécessiter une session X valide.

## Mises à jour dans l'application

À partir de la **0.26.0**, Twit Vid vérifie les nouvelles versions lors de son démarrage (après le déverrouillage biométrique). Si une mise à jour est disponible, une fenêtre propose **Plus tard** ou **Mettre à jour**. Une vérification manuelle reste accessible dans **Paramètres → Mises à jour de l’application**.

Le téléchargement utilise les fichiers publics de [GitHub Releases](https://github.com/Gitskrap/twit-vid/releases/latest). Un fichier `.sha256` est fourni avec chaque nouvel APK ; l'application vérifie son intégrité avant de demander l'installation à Android. Il peut être nécessaire d'autoriser l'installation depuis cette application lors de la première mise à jour.

**Aucun token GitHub privé n'est stocké dans l'APK.** Le dépôt étant public, le contrôle des versions ne nécessite pas de secret personnel. Les secrets de **signature Android** (`ANDROID_KEYSTORE_BASE64` et `ANDROID_SIGNING_PASSWORD`) restent sur GitHub Actions et doivent être conservés afin de permettre une installation par-dessus la version précédente.

L'installation n'est pas silencieuse : **Android demande une confirmation**. Les données de l'application sont conservées si l'identifiant Android et la clé de signature restent identiques.

## Développement

**Prérequis :** Flutter ≥ 3.44.0, Dart ≥ 3.12.0 et JDK 17 pour Android. La CI utilise Flutter 3.47.6.

```bash
git clone https://github.com/Gitskrap/twit-vid.git
cd twit-vid
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test --reporter expanded
flutter run
```

Pour générer un APK Android local :

```bash
flutter build apk --release --target-platform android-arm64
```

La génération **release** demande les informations de signature privée configurées dans `android/key.properties`. Le dépôt ne contient ni la clé ni ses mots de passe. La [CI Android](.github/workflows/twitter-video-android.yml) utilise des secrets GitHub pour signer et publier les APK avec une clé stable.

**Important :** le nom interne du package Flutter reste `xflow` et le namespace Android historique reste en place pour préserver les imports et la compatibilité. Le nom public du dépôt et celui de l'application sont indépendants de ces identifiants techniques. Le paquet Android installé est `fr.twittervideo.client`.

## Organisation du code

| Chemin | Rôle |
| --- | --- |
| `lib/features/feed/` | Fil Vidéos, hashtags, réactions et recommandations |
| `lib/features/search/` | Recherche de vidéos |
| `lib/features/cast/` | Google Cast et relais local |
| `lib/features/player/` | Lecture vidéo, barre de progression et audio |
| `lib/features/subscriptions/` | Abonnements enregistrés sur le téléphone |
| `lib/core/` | Clients X/publics, modèles et base de données |
| `test/` | Tests automatiques |
| `TWITTER-VIDEO.md` | Historique technique des anciennes versions |

## Tester le fonctionnement avec un rapport anonyme

Ouvrir **Paramètres → Diagnostic anonyme** pour enregistrer le journal disponible. Android 10 et les versions suivantes l’enregistrent dans Téléchargements. Les événements exportés sont retirés après confirmation de l’écriture. Les nouveaux événements restent disponibles. Les gros fichiers JSON sont compressés au format gzip.

**La collecte technique anonyme est automatique et locale.** Le journal récent est conservé sur le téléphone pour les redémarrages et les événements expirés sont retirés. Le journal exporté est séparé des logs techniques bruts ; il contient uniquement un nombre limité d'événements issus d'une liste fermée, des durées relatives à la fenêtre exportée et des quantités regroupées en tranches. Il ne contient **aucun identifiant ni hash** de publication/vidéo/compte, aucun abonnement, hashtag, texte saisi, URL, message d'erreur brut, cookie, token ou horodatage absolu. Aucune donnée n'est envoyée automatiquement : toi seul choisis si et comment partager le rapport. Les détails techniques non anonymisés visibles dans les anciens logs ne doivent pas être partagés.

## Confidentialité et limites

Les J’aime, Je n’aime pas, abonnements et listes de hashtags sont conservés **localement** dans l'application. Les mots-clés utilisés pour récupérer les vidéos sont envoyés aux services de recherche sollicités ; ce n'est donc **pas** un mode de navigation totalement hors ligne. Le Cast peut transmettre le flux vidéo par le réseau local, sans dupliquer l'écran du téléphone.

Le projet utilise des interfaces **non officielles** de X et peut être affecté par leurs restrictions, des liens vidéo temporaires ou les limites de Google Cast.

## Reprendre le projet (développeur ou agent IA)

Lire en premier [AGENTS.md](AGENTS.md), puis les documents ci-dessous. La référence technique est le code, pas une ancienne conversation ni une promesse de fonctionnalité.

| Document | Contenu |
| --- | --- |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Flux, navigation, stockage et responsabilités |
| [RECOMMENDATIONS.md](RECOMMENDATIONS.md) | Signaux, pondérations, diversité et récupération |
| [CAST.md](CAST.md) | État distant, commandes, relais et tests manuels |
| [DIAGNOSTICS.md](DIAGNOSTICS.md) | Journal glissant, export, purge et anonymat |
| [RELEASE.md](RELEASE.md) | CI, signature permanente, publication et mises à jour |
| [KNOWN_ISSUES.md](KNOWN_ISSUES.md) | Limites observées, validations restantes et pistes |
| [CHANGELOG.md](CHANGELOG.md) | Versions publiées et historique |
| [TWITTER-VIDEO.md](TWITTER-VIDEO.md) | Historique détaillé, y compris les versions anciennes |

Consulter [les résultats des compilations](https://github.com/Gitskrap/twit-vid/actions/workflows/twitter-video-android.yml) et [le guide de publication](RELEASE.md) pour les vérifications effectuées. La lecture sur téléphone et sur Chromecast demande des essais sur matériel.

## Licence et crédits

Projet distribué sous licence **MIT**, voir [LICENSE](LICENSE). Fork de [XFlow](https://github.com/Alchemist-Aloha/xflow) ; une partie de la couche de connexion et de données provient également de [Squawker](https://github.com/j-fb/squawker). Merci aux contributeurs des projets d'origine.

Les contributions et signalements de bugs sont bienvenus via les [issues GitHub](https://github.com/Gitskrap/twit-vid/issues).


### v0.34.0 — code en validation

Bouton son commun près de la progression, y compris recherche, profils, hashtags, favoris et plein écran natif. Préférence partagée durant la session, muet au démarrage ; Cast conserve ses commandes distantes. Fil : observation de signatures stables des sources et de l'initialisation plutôt que de tous les réglages, rafraîchissement des abonnements sans invalidation. Recherche X : priorité aux demandes manuelles en attente, réutilisation du dernier couple méthode/opération valide, budget global pour chaque appel. Événements anonymes audio et durée de recherche. CI et validation réelle à confirmer.


### v0.35.0 — code en validation

Durée minimale stricte >15 s dans le fil, la recherche (réseau et cache), les hashtags et les profils. Les durées absentes sont vérifiées par le lecteur ; les clips trop courts sont écartés sans modifier les likes. Les favoris existants ne sont pas filtrés par ce nouveau réglage. Le plein écran persistant du fil reste distinct du filtre. Recherche : repli Top/Latest dans les deux sens et recherche locale par mots ou profil. Audio : sérialisation des mises à jour de volume et exclusion des lecteurs détruits. Lecture : nouvel essai avec variante vidéo disponible, attente bornée et reprise. Fil : attendre les sources locales initiales, renforcer la diversité des auteurs. Validation CI et réelle en attente.


### v0.36.0 — code en validation

Recherche longue : requête exacte prioritaire, retrait des mots de liaison et combinaisons de 3 puis 2 termes significatifs (jusqu'à 6 variantes distinctes). Les requêtes à opérateurs explicites, phrases citées ou comptes ne sont pas élargies. Pagination indépendante par source/requête/tri ; curseur valide poursuivi même si la page ne contient que des doublons ou vidéos trop courtes. Curseurs absents/répétés/cycliques terminent uniquement leur source. Réserve de recherche : préchargement quand il reste au plus 8 vidéos et préchauffage des 3 suivantes. Les lots sont bornés à 5 requêtes réseau et 18 s avant lancement d'une nouvelle requête (chaque requête a son propre délai) ; deux relances automatiques consécutives maximum après un lot vide, puis écran de continuation/réessai. Cache : recherche sur jusqu'à 4 termes, classement par nombre de termes pertinents et seuil de correspondance de 60 % arrondi au supérieur (tous les termes si 1–2). Déduplication de session par ID, mediaKey et chemin URL sans query/fragment ; durée strictement supérieure à 15 s, durée inconnue vérifiée au lecteur, dislikes exclus. Aucun résultat arbitraire ; le défilement dépend de la disponibilité des sources. Les événements anonymes distinguent requêtes, pages, rejets et épuisement. CI et test Android en attente.


### v0.37.0 — code en validation

Recherche : une combinaison source/requête/tri est abandonnée après trois pages consécutives sans nouvelle vidéo admissible, même si les curseurs changent. La requête exacte reste prioritaire, contraintes explicites (dont hashtags) préservées. Décodeur X : instructions, ajouts de modules, curseurs typés, enveloppes TweetWithVisibilityResults et MP4 détectées par URL ; priorité aux URL vidéo lorsqu'une photo précède une vidéo. Une première réponse vide peut déclencher une autre méthode/opération dans le budget existant ; mémorisation de l'opération uniquement si elle renvoie des tweets, curseurs associés à leur opération en mémoire. La recherche manuelle n'exclut plus automatiquement les réponses. Fil : déclenchement du remplissage sous 40 vidéos, objectif mesuré 30 inchangé, contrôle toutes les 3 s, cache de candidats élargi, jusqu'à trois sujets et quatre profils par lot, diversité sur dix auteurs récents, exclusion des vidéos déjà en file. Vidéo en échec définitif : quarantaine locale en mémoire de 30 min pour les nouveaux candidats du fil et de la recherche ; pas de dislike ni suppression des favoris. Tests CI et Android à confirmer. Les sources distantes peuvent rester indisponibles.


### v0.38.0 — code en validation

Cast : service Android foreground mediaPlayback démarré lors d'un Cast demandé par l'utilisateur, notification système silencieuse avec action Arrêter le Cast, verrou CPU partiel tant que le relais est actif. Home, changement d'application et verrouillage ne déclenchent pas l'arrêt. onTaskRemoved et fermeture explicite demandent endCurrentSession(true), libèrent service et relais ; stopCastingOnAppTerminated reste true. Pas de redémarrage automatique. Rétablissement de l'état à la reprise et traitement du statut de fin par flux/poll toutes les 3 s ; protection contre les fins obsolètes et les chargements après arrêt. Le téléphone héberge toujours le relais MP4 : arrêt forcé du processus ou réseau perdu peuvent empêcher l'envoi de STOP ; Android peut interrompre un processus même avec un service. Validation sur Chromecast réel indispensable. Recherche : temporisation des opérations HTTP 400/404/405/410/422, pause des sources en échec, conservation du cooldown à la reprise. Codes HTTP numériques validés 100–599 associés uniquement aux événements HTTP anonymes. Cache : URLs vidéo fraîches, durée connue filtrée en SQL, repli sur sujets pertinents ou auteurs positivement signalés, sans contourner blacklist ni dislikes ; profils paginés et espacés, priorité aux auteurs peu présents dans la file. Préchargement : durée réelle mesurée dans les lecteurs en réserve, exclusion du futur clip ≤15 s sans toucher à la page active ni aux favoris. Interface de l'application inchangée (notification Android supplémentaire seulement).


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.


## v0.40.0 — Animation de swipe

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.


## v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.
