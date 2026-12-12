# Architecture et guide de reprise

La version 0.42.0 utilise Flutter, Riverpod 3, media_kit, SQLite, SharedPreferences et une intégration Android en Kotlin. Voir [RELEASE.md](RELEASE.md) pour la compilation et les contrôles de publication.

## Modifications de la version 0.42.0

- La migration SQLite 15 initialise `view_history` avec les lectures encore disponibles. Le déclencheur `remember_view` met à jour la date et la clé média. L’entretien automatique retire les métadonnées sans supprimer cette table. La purge explicite conserve les favoris.
- Les curseurs de profil et hashtag portent leur source. La collecte est bornée à trois pages et détecte les curseurs répétés. Sur un profil, une actualisation invalide les réponses précédentes.
- Le délai de démarrage couvre l’ouverture, la vérification de durée et le démarrage effectif. Un changement de page, une pause ou un passage au Cast annule les anciens rappels.
- Le cache des fichiers gérés par `CustomMediaCacheManager` retire les éléments les plus anciens après un téléchargement ou un changement du plafond en Mo. Les flux du lecteur, les MP4 enregistrés volontairement et les bases SQLite sont indépendants.
- Le canal `fr.twittervideo.client/media` remet les MP4 HTTPS directs de `video.twimg.com` à Android DownloadManager. Les deux côtés valident l’URL. Le nom est horodaté et ne contient aucun identifiant de publication. Aucun cookie X n’est joint.

## Parcours de démarrage

```text
lib/main.dart
  -> WidgetsFlutterBinding / MediaKit / PrivacyDiagnostics.initialize
  -> TwitterAccount.init + Repository.database
  -> ProviderScope / XFlowApp
  -> BiometricGate / startup_update_check
  -> navigation Riverpod et écrans
```

L'identité Android est `fr.twittervideo.client`, namespace `com.alchemistaloha.xflow`, package Dart `xflow`. Ne pas renommer : compatibilité des données, imports et mises à jour signées.

## Carte du code

| Fichier / dossier | Responsabilité |
| --- | --- |
| lib/main.dart, lib/core/navigation/navigation_provider.dart | Onglets Vidéos, Abonnements, Hashtags, J’aime et navigation des écrans secondaires |
| lib/core/client/twitter_account.dart, account_provider.dart | Sessions X, comptes sauvegardés, session active |
| lib/core/client/twitter_client.dart | Requêtes X GraphQL, parsing, pagination, gestion du débit |
| lib/core/client/public_x_client.dart | FxEmbed public, sans cookies X ; recherche et profils |
| lib/core/database/repository.dart | SQLite, migrations, cache, historique, likes, métadonnées et requêtes |
| lib/core/models/tweet.dart | Données vidéo, auteur, durée, provenance, compteurs publics, temps visionné local |
| lib/features/feed/feed_provider.dart | AsyncNotifier, réserve, rafraîchissement, chargement progressif et récupération |
| lib/features/feed/local_recommendation_profile.dart | Pondération des thèmes et filtrage des réactions |
| lib/features/feed/fresh_video_queue.dart | Déduplication, diversité des auteurs et préservation de l'ordre |
| lib/core/client/discovery_engine.dart | Entrelacement, saturation, boost des abonnements peu vus |
| lib/features/feed/tiktok_feed_screen.dart | PageView vertical, index courant, réserve et préchauffage |
| lib/features/feed/local_video_reactions_provider.dart | Réactions privées, invalidation de la liste J’aime |
| lib/features/feed/liked_videos_screen.dart | Grille et lecteur des vidéos aimées |
| lib/features/search/video_search_screen.dart | Recherche X, repli public, cache, pagination, annulation logique |
| lib/features/feed/hashtag_feed_screen.dart et hashtag_provider.dart | Hashtags suivis, blacklist, lecture des résultats |
| lib/features/profile/ | Profil, grille et lecteur de compte |
| lib/features/player/player_pool_provider.dart et widgets/media_container.dart | Pool media_kit, lecture, validation des durées, observation du visionnage |
| lib/features/cast/ | Contrôle distant, file Cast, proxy MP4 Wi-Fi |
| lib/features/diagnostics/ | Journal strictement anonymisé |
| lib/features/update/ | Version, téléchargement vérifié et installation |
| android/app/src/main/kotlin/com/alchemistaloha/xflow/MainActivity.kt | Canaux diagnostics, mises à jour, volume Cast et pont Android |
| test/ | Tests unitaires Flutter et SQLite FFI |

## Circulation des vidéos

```text
Abonnements locaux + thèmes issus des préférences
  -> X (session active) / FxEmbed public / cache pertinent
  -> métadonnées Tweet
  -> filtres (vidéo, durée, réactions, blacklist, historique)
  -> déduplication et diversité
  -> SQLite puis file FeedState immuable
  -> PageView + pool de lecteurs
  -> observation locale du visionnage et réactions
```

Le préfixe de la file reste stable pendant les chargements ; ne réordonner que la nouvelle fin de file. La réserve vise 30 vidéos, sans garantie de disponibilité. Le fil conserve son provider via keepAlive, mais une dépendance observée peut encore provoquer une reconstruction.

## Données et confidentialité

- SQLite conserve cache vidéo, métadonnées, abonnements, compteurs, historique et réactions. Vérifier le schéma et les migrations de Repository avant toute modification ; aucun reset destructif.
- SharedPreferences conserve les réglages. Le journal de diagnostic réside dans une base SQLite privée distincte. Les dates absolues restent sur le téléphone.
- Les likes/dislikes sont privés à l'app ; les compteurs affichés sont ceux de X. Les vidéos aimées conservent les métadonnées même lors de la purge, mais les liens peuvent expirer.
- Les sources distantes reçoivent les requêtes nécessaires (mots-clés, profils, authentification X pour le client X). Ne pas confondre confidentialité du diagnostic et anonymat de navigation.
- Le proxy Cast sert les octets vidéo au récepteur local, sans envoyer de cookie X à la TV.

## Conventions de reprise

Lire [AGENTS.md](AGENTS.md), puis [RECOMMENDATIONS.md](RECOMMENDATIONS.md), [CAST.md](CAST.md), [DIAGNOSTICS.md](DIAGNOSTICS.md) ou [RELEASE.md](RELEASE.md) selon le domaine. Les versions publiées et limites sont dans [CHANGELOG.md](CHANGELOG.md) et [KNOWN_ISSUES.md](KNOWN_ISSUES.md). Les plans historiques dans docs/superpowers décrivent le fork d'origine, pas nécessairement le comportement actuel.


## Évolution v0.34.0 (en validation)

Le contrôle audio commun est dans video_audio_provider.dart et widgets/video_audio_button.dart, placé par media_container.dart hors des en-têtes des écrans. PlayerPoolNotifier applique l'état global et le relit après ouverture asynchrone. Le fil observe les signatures stables des abonnements/hashtags, la session et l'initialisation plutôt que l'ensemble des réglages UI ; les réglages réseau sont relus au chargement. Le client X mémorise la dernière méthode/opération de recherche valide et donne priorité aux demandes manuelles en attente, dans un budget de temps borné. Les demandes déjà en cours ne sont pas interrompues.


## Évolution v0.35.0 (en validation)

Durée minimale stricte >15 s dans le fil, la recherche (réseau et cache), les hashtags et les profils. Les durées absentes sont vérifiées par le lecteur ; les clips trop courts sont écartés sans modifier les likes. Les favoris existants ne sont pas filtrés par ce nouveau réglage. Le plein écran persistant du fil reste distinct du filtre. Recherche : repli Top/Latest dans les deux sens et recherche locale par mots ou profil. Audio : sérialisation des mises à jour de volume et exclusion des lecteurs détruits. Lecture : nouvel essai avec variante vidéo disponible, attente bornée et reprise. Fil : attendre les sources locales initiales, renforcer la diversité des auteurs. Validation CI et réelle en attente.


## Recherche v0.36.0

video_search_utils.dart : videoSearchVariants, VideoSearchLane, videoSearchPlan, VideoSearchSeen et cachedVideoSearchScore sont des fonctions/classes pures testables. video_search_screen.dart orchestre les requêtes séquentielles, annule les résultats obsolètes par génération et conserve l'ordre des résultats déjà affichés. L'index de fin devient une vidéo dès l'ajout d'un lot ; le téléphone synchronise le Cast si nécessaire. Un écran de continuation s'affiche si le stock est temporairement vide ou épuisé. Aucun terme, curseur, ID ou URL n'est exporté dans les diagnostics.


## Évolution v0.37.0

Recherche : une combinaison source/requête/tri est abandonnée après trois pages consécutives sans nouvelle vidéo admissible, même si les curseurs changent. La requête exacte reste prioritaire, contraintes explicites (dont hashtags) préservées. Décodeur X : instructions, ajouts de modules, curseurs typés, enveloppes TweetWithVisibilityResults et MP4 détectées par URL ; priorité aux URL vidéo lorsqu'une photo précède une vidéo. Une première réponse vide peut déclencher une autre méthode/opération dans le budget existant ; mémorisation de l'opération uniquement si elle renvoie des tweets, curseurs associés à leur opération en mémoire. La recherche manuelle n'exclut plus automatiquement les réponses. Fil : déclenchement du remplissage sous 40 vidéos, objectif mesuré 30 inchangé, contrôle toutes les 3 s, cache de candidats élargi, jusqu'à trois sujets et quatre profils par lot, diversité sur dix auteurs récents, exclusion des vidéos déjà en file. Vidéo en échec définitif : quarantaine locale en mémoire de 30 min pour les nouveaux candidats du fil et de la recherche ; pas de dislike ni suppression des favoris. Tests CI et Android à confirmer. Les sources distantes peuvent rester indisponibles.

`TwitterClient.parseTimeline` est testable à partir de réponses synthétiques ; il parcourt seulement les conteneurs de timeline, pas les citations imbriquées. `VideoSearchLane.recordPageProgress` borne les pages vides ou filtrées. `TemporaryPlaybackFailures` est un registre éphémère borné à 1000 IDs, sans persistance ni export d'identifiant. La quarantaine concerne les nouvelles candidatures ; une vidéo déjà dans la file peut encore être sélectionnée manuellement.


## Évolution v0.38.0

Cast : service Android foreground mediaPlayback démarré lors d'un Cast demandé par l'utilisateur, notification système silencieuse avec action Arrêter le Cast, verrou CPU partiel tant que le relais est actif. Home, changement d'application et verrouillage ne déclenchent pas l'arrêt. onTaskRemoved et fermeture explicite demandent endCurrentSession(true), libèrent service et relais ; stopCastingOnAppTerminated reste true. Pas de redémarrage automatique. Rétablissement de l'état à la reprise et traitement du statut de fin par flux/poll toutes les 3 s ; protection contre les fins obsolètes et les chargements après arrêt. Le téléphone héberge toujours le relais MP4 : arrêt forcé du processus ou réseau perdu peuvent empêcher l'envoi de STOP ; Android peut interrompre un processus même avec un service. Validation sur Chromecast réel indispensable. Recherche : temporisation des opérations HTTP 400/404/405/410/422, pause des sources en échec, conservation du cooldown à la reprise. Codes HTTP numériques validés 100–599 associés uniquement aux événements HTTP anonymes. Cache : URLs vidéo fraîches, durée connue filtrée en SQL, repli sur sujets pertinents ou auteurs positivement signalés, sans contourner blacklist ni dislikes ; profils paginés et espacés, priorité aux auteurs peu présents dans la file. Préchargement : durée réelle mesurée dans les lecteurs en réserve, exclusion du futur clip ≤15 s sans toucher à la page active ni aux favoris. Interface de l'application inchangée (notification Android supplémentaire seulement).

`CastKeepAliveService.kt` est lancé par `MainActivity` via le canal `fr.twittervideo.client/cast_lifecycle`. La session Flutter reste app-scoped ; le service maintient le processus, il ne déplace pas le moteur Flutter vers un isolate indépendant. Le callback natif arrête le récepteur avant de fermer le relais. Les états de lifecycle `paused`/`hidden` ne sont pas assimilés à un arrêt volontaire. `SearchEndpointBackoff` garde les délais en mémoire et `VerifiedVideoDurations` limite l'index temporaire à 2000 vidéos. L'analyse et le test matériel ne doivent pas être confondus.


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.


## v0.40.0 — Animation de swipe

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.


## v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.
