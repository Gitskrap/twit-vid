# v0.42.1 — Lecture et favoris

Candidat de publication. Validation locale : 216 tests automatisés réussis ; analyse Flutter à sa baseline de 85 issues, sans erreur bloquante. Build CI, assets et validation sur appareil reste à vérifier.

- Après des échecs de lecture, la quarantaine temporaire est respectée lors du retour de visibilité et du remplacement du lecteur : le même média n'est pas rouvert automatiquement.
- Le bouton « Réessayer » lève uniquement la quarantaine du média sélectionné et demande explicitement sa réouverture si le pool ne l'a pas préparée. Les autres quarantaines, les réactions locales et les commandes Cast existantes sont préservés.
- Dans J’aime, l’échec du dernier média ramène à la grille au lieu de tenter d’avancer au-delà de la liste. Les métadonnées des favoris ne sont pas supprimées pour ce motif.
- Deux tests de contrat vérifient la poursuite des curseurs après pages filtrées et la demande de page suivante près de la réserve. Ils ne démontrent pas la disponibilité du service X ni ne corrigent un parseur distant non reproduit.
- Le lockfile est resynchronisé avec les dépendances déjà déclarées dans pubspec.yaml ; aucune dépendance applicative n'est ajoutée par ce correctif.

# v0.42.0 — Fil, lecture et Chromecast

[Version publiée le 12 décembre 2026](https://github.com/Gitskrap/twit-vid/releases/tag/v0.42.0). Les [210 tests automatisés](https://github.com/Gitskrap/twit-vid/actions/runs/48962217541) ont réussi.

- La migration SQLite 15 reprend les vues encore disponibles et les sépare des métadonnées temporaires. Une purge volontaire reste possible. Les vues déjà effacées avant la migration ne peuvent pas être reconstituées.
- Les refus masquent les vidéos concernées. Le poids négatif des sujets proches diminue après sept jours et disparaît après trente jours. La liste noire vérifie les hashtags complets de 2 à 40 caractères, y compris les termes génériques.
- Le fil tient compte des réglages de visionnage, d’abonnements et de cache. La découverte écarte les vidéos déjà en file avant de tirer son échantillon et distingue les motifs de rejet dans le diagnostic anonyme.
- Le lecteur partage un seul délai de six secondes entre ouverture et démarrage par tentative. Il distingue durée inconnue et vidéo trop courte. Les commandes de lecture manuelle et de téléchargement MP4 complètent le lecteur.
- Un refus par geste ou bouton retire la vidéo du profil et de la liste de lecture des favoris. Les profils et hashtags gardent un curseur par source et traversent jusqu’à trois pages par demande quand le filtrage ne laisse aucun résultat.
- La dernière sélection Cast prime sur une confirmation tardive. Le fil s’aligne après déverrouillage. Une vidéo de durée inconnue doit être mesurée avant sa diffusion automatique.
- La compilation Android exécute la suite Flutter complète. Les PR ne reçoivent aucune étape de signature ni de publication. Les vérifications de publication sont consignées dans [RELEASE.md](RELEASE.md).

# v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.

# v0.40.0 — en validation

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.

# v0.39.0 — en validation

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.

# Historique des versions — Twit Vid

Source : notes des [GitHub Releases](https://github.com/Gitskrap/twit-vid/releases), vérifiées le 28/11/2026. Les dates sont les dates UTC de publication. Les descriptions anciennes sont historiques et ne constituent pas les règles actuelles. Pour les versions antérieures à 0.16.0, voir [TWITTER-VIDEO.md](TWITTER-VIDEO.md) : il n'existe pas de release correspondante dans la liste vérifiée.

## Non publié — v0.38.0

Cast : service Android foreground mediaPlayback démarré lors d'un Cast demandé par l'utilisateur, notification système silencieuse avec action Arrêter le Cast, verrou CPU partiel tant que le relais est actif. Home, changement d'application et verrouillage ne déclenchent pas l'arrêt. onTaskRemoved et fermeture explicite demandent endCurrentSession(true), libèrent service et relais ; stopCastingOnAppTerminated reste true. Pas de redémarrage automatique. Rétablissement de l'état à la reprise et traitement du statut de fin par flux/poll toutes les 3 s ; protection contre les fins obsolètes et les chargements après arrêt. Le téléphone héberge toujours le relais MP4 : arrêt forcé du processus ou réseau perdu peuvent empêcher l'envoi de STOP ; Android peut interrompre un processus même avec un service. Validation sur Chromecast réel indispensable. Recherche : temporisation des opérations HTTP 400/404/405/410/422, pause des sources en échec, conservation du cooldown à la reprise. Codes HTTP numériques validés 100–599 associés uniquement aux événements HTTP anonymes. Cache : URLs vidéo fraîches, durée connue filtrée en SQL, repli sur sujets pertinents ou auteurs positivement signalés, sans contourner blacklist ni dislikes ; profils paginés et espacés, priorité aux auteurs peu présents dans la file. Préchargement : durée réelle mesurée dans les lecteurs en réserve, exclusion du futur clip ≤15 s sans toucher à la page active ni aux favoris. Interface de l'application inchangée (notification Android supplémentaire seulement).

## v0.37.0 — publiée

CI [47386077942](https://github.com/Gitskrap/twit-vid/actions/runs/47386077942) réussie, APK et SHA-256 présents.

Recherche : une combinaison source/requête/tri est abandonnée après trois pages consécutives sans nouvelle vidéo admissible, même si les curseurs changent. La requête exacte reste prioritaire, contraintes explicites (dont hashtags) préservées. Décodeur X : instructions, ajouts de modules, curseurs typés, enveloppes TweetWithVisibilityResults et MP4 détectées par URL ; priorité aux URL vidéo lorsqu'une photo précède une vidéo. Une première réponse vide peut déclencher une autre méthode/opération dans le budget existant ; mémorisation de l'opération uniquement si elle renvoie des tweets, curseurs associés à leur opération en mémoire. La recherche manuelle n'exclut plus automatiquement les réponses. Fil : déclenchement du remplissage sous 40 vidéos, objectif mesuré 30 inchangé, contrôle toutes les 3 s, cache de candidats élargi, jusqu'à trois sujets et quatre profils par lot, diversité sur dix auteurs récents, exclusion des vidéos déjà en file. Vidéo en échec définitif : quarantaine locale en mémoire de 30 min pour les nouveaux candidats du fil et de la recherche ; pas de dislike ni suppression des favoris. Tests CI et Android à confirmer. Les sources distantes peuvent rester indisponibles.

## v0.36.0 — publiée

CI [46969975820](https://github.com/Gitskrap/twit-vid/actions/runs/46969975820) réussie, APK ARM64 et SHA-256 présents.

Recherche longue : requête exacte prioritaire, retrait des mots de liaison et combinaisons de 3 puis 2 termes significatifs (jusqu'à 6 variantes distinctes). Les requêtes à opérateurs explicites, phrases citées ou comptes ne sont pas élargies. Pagination indépendante par source/requête/tri ; curseur valide poursuivi même si la page ne contient que des doublons ou vidéos trop courtes. Curseurs absents/répétés/cycliques terminent uniquement leur source. Réserve de recherche : préchargement quand il reste au plus 8 vidéos et préchauffage des 3 suivantes. Les lots sont bornés à 5 requêtes réseau et 18 s avant lancement d'une nouvelle requête (chaque requête a son propre délai) ; deux relances automatiques consécutives maximum après un lot vide, puis écran de continuation/réessai. Cache : recherche sur jusqu'à 4 termes, classement par nombre de termes pertinents et seuil de correspondance de 60 % arrondi au supérieur (tous les termes si 1–2). Déduplication de session par ID, mediaKey et chemin URL sans query/fragment ; durée strictement supérieure à 15 s, durée inconnue vérifiée au lecteur, dislikes exclus. Aucun résultat arbitraire ; le défilement dépend de la disponibilité des sources. Les événements anonymes distinguent requêtes, pages, rejets et épuisement. CI et test Android en attente.

## v0.35.0 — publiée (2026-12-02)

CI [46964815267](https://github.com/Gitskrap/twit-vid/actions/runs/46964815267) réussie, APK ARM64 et SHA-256 présents. Le rapport réel confirme une seule initialisation du fil et une réserve à la cible ; les difficultés de recherche et de pagination demeurent.

Durée minimale stricte >15 s dans le fil, la recherche (réseau et cache), les hashtags et les profils. Les durées absentes sont vérifiées par le lecteur ; les clips trop courts sont écartés sans modifier les likes. Les favoris existants ne sont pas filtrés par ce nouveau réglage. Le plein écran persistant du fil reste distinct du filtre. Recherche : repli Top/Latest dans les deux sens et recherche locale par mots ou profil. Audio : sérialisation des mises à jour de volume et exclusion des lecteurs détruits. Lecture : nouvel essai avec variante vidéo disponible, attente bornée et reprise. Fil : attendre les sources locales initiales, renforcer la diversité des auteurs. Validation CI et réelle en attente.

## v0.34.0 — publiée (2026-12-02)

CI [46480945459](https://github.com/Gitskrap/twit-vid/actions/runs/46480945459) réussie, APK et checksum vérifiés. Les notes ci-dessous décrivent les changements intégrés ; le diagnostic réel a identifié deux erreurs de volume à l'initialisation et deux recherches sans résultat.

Bouton son commun près de la progression, y compris recherche, profils, hashtags, favoris et plein écran natif. Préférence partagée durant la session, muet au démarrage ; Cast conserve ses commandes distantes. Fil : observation de signatures stables des sources et de l'initialisation plutôt que de tous les réglages, rafraîchissement des abonnements sans invalidation. Recherche X : priorité aux demandes manuelles en attente, réutilisation du dernier couple méthode/opération valide, budget global pour chaque appel. Événements anonymes audio et durée de recherche. CI et validation réelle à confirmer.


- Reprise documentaire : architecture, recommandations, Cast, diagnostics, limites, procédure de release et règles de maintenance. Aucun changement applicatif ni incrément de version.

## [v0.33.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.33.0) — 2026-11-27

Export direct des diagnostics dans Téléchargements, purge après sauvegarde, recherche et découverte plus robustes, diagnostics techniques anonymisés.

## [v0.32.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.32.0) — 2026-11-27

Cast synchronisé, contrôle distant de lecture, recommandations plus variées, réserve locale prioritaire, recherches temporisées et diagnostics anonymes enrichis.

## [v0.31.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.31.0) — 2026-11-26

Diagnostic anonyme automatique, export des cinq dernières minutes, conservation locale du journal récent et publication sécurisée de l’APK avec SHA-256.

## [v0.30.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.30.0) — 2026-11-25

Nouvel onglet J’aime local, vidéos favorites protégées du nettoyage du cache, miniatures de profil sans recadrage. APK signé et SHA-256.

## [v0.29.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.29.0) — 2026-11-25

Fluidité du fil : réserve cible de 30 vidéos, préchargement des trois suivantes, détection des lectures bloquées et passage sécurisé à la suivante. Diagnostic anonyme enrichi : délai de démarrage, réserve et erreurs techniques génériques. APK signé et SHA-256.

## [v0.28.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.28.0) — 2026-11-19

Fiabilité du fil Vidéos : mémorisation des recommandations effectivement regardées pour éviter les répétitions, chargements initiaux progressifs, rechargements du fil moins fréquents, conservation de la vidéo visible lors des rafraîchissements, exclusion des doublons et des vidéos de 15 s ou moins, pagination et recherches contrôlées. 👎 : diagnostic anonyme du passage à la suivante. Préférences, blacklist, Cast et mises à jour intégrées conservés. APK signé et SHA-256.

## [v0.27.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.27.0) — 2026-11-18

Diagnostic volontaire et anonyme : enregistrer l’utilisation durant plusieurs minutes, arrêter, consulter le rapport puis le partager depuis Android. Événements techniques sans identifiant de vidéo, nom de compte, abonnement, hashtag, requête, URL ni erreur brute. Chronologie relative, données en mémoire et aucun envoi automatique. APK signé et SHA-256.

## [v0.26.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.26.0) — 2026-11-18

Mise à jour depuis l’application : détection automatique des nouvelles GitHub Releases après déverrouillage, écran Mises à jour, téléchargement de l’APK avec progression et vérification SHA-256, puis installation Android avec confirmation. Les données restent en place, signature permanente conservée. Aucun token GitHub embarqué.

## [v0.25.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.25.0) — 2026-11-10

Correction de la recherche et du clic sur hashtag : source publique et cache en secours. Le fil Vidéos utilise des pages de découvertes successives et évite les vidéos déjà vues. Cast enchaîne automatiquement sur la vidéo suivante lorsque le précédent média est terminé, tant que l’application et la connexion Cast sont actives. APK ARM64 signé.

## [v0.24.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.24.0) — 2026-11-10

Son coupé par défaut au lancement avec bouton pour l’activer. Plein écran conservé pendant les changements de vidéo. Blacklist de hashtags pour exclure les recommandations. Bouton Je n’aime pas immédiat : masque la vidéo, passe à la suivante et réduit les suggestions du même style. APK ARM64 signé.

## [v0.23.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.23.0) — 2026-11-10

Fil Vidéos recommandé d’après les J’aime locaux, les vidéos réellement regardées, les abonnements et les hashtags enregistrés. Clips de plus de 15 secondes uniquement : durée X ou vérification par le lecteur. APK ARM64 signé, téléchargement direct.

## [v0.22.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.22.0) — 2026-11-10

Les hashtags enregistrés dans l’onglet Hashtags améliorent les recommandations Vidéos, avec les abonnements et les J’aime locaux. Les Je n’aime pas continuent à écarter les thèmes rejetés. APK Android ARM64 signé, téléchargement direct.

## [v0.21.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.21.0) — 2026-11-10

J’aime et Je n’aime pas 100% locaux à Twitter vidéo, sans action sur X. Préférences persistantes, vidéos similaires influencées par les likes et suppression des thèmes rejetés. Réinitialisation possible dans Stockage. APK ARM64 signé, téléchargement direct.

## [v0.20.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.20.0) — 2026-11-10

L’en-tête affiche désormais Session X : @compte à la place du logo Twitter vidéo ; suppression du badge de session dupliqué sur chaque vidéo. Les likes utilisent la session X active. APK ARM64 signé, téléchargement direct.

## [v0.19.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.19.0) — 2026-11-10

Barre de progression vidéo tactile avec glissement et temps lisibles. Badge distinct pour la session X active et la provenance Cache/Public/@compte, sans recouvrir les réglages. APK ARM64 signé, téléchargement direct.

## [v0.18.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.18.0) — 2026-11-10

Correction du Cast (widget ref), badge Cache/compte dans la fiche vidéo et découvertes similaires aux abonnements locaux, activables dans les réglages. APK ARM64 signé, téléchargement direct.

## [v0.17.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.17.0) — 2026-11-09

Fil Vidéos limité aux abonnements locaux ; badge du compte X ou de la source publique utilisée. APK ARM64 signé, téléchargement direct.

## [v0.16.0](https://github.com/Gitskrap/twit-vid/releases/tag/v0.16.0) — 2026-11-09

APK Android ARM64 signé. Téléchargement direct du .apk (pas de fichier ZIP).

## Versions anciennes (avant 0.16.0)

Voir les sections historiques de [TWITTER-VIDEO.md](TWITTER-VIDEO.md), les [notes anciennes](docs/update/) et l'historique Git. Ne pas inventer de versions, dates ou validation absentes des sources.
