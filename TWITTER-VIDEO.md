# Twit Vid — historique de Twitter vidéo

> **Ce document conserve l'historique des versions.** Les descriptions ci-dessous peuvent
> refléter des limitations ou des choix techniques **qui ne sont plus actuels**.
> La présentation et les instructions d'installation à jour sont dans le [README](README.md).

**Dépôt :** [Gitskrap/twit-vid](https://github.com/Gitskrap/twit-vid)  
**Nom Android :** « Twitter vidéo » (`fr.twittervideo.client`)  
[Télécharger le dernier APK ARM64 signé et son fichier SHA-256](https://github.com/Gitskrap/twit-vid/releases/latest)

### 0.42.0 — Corrections du fil, de la lecture et des profils

L’historique est séparé du cache. Le refus reste local et son effet sur les autres vidéos diminue avec le temps. Les profils et hashtags reprennent à la première page lors d’un changement de source. Le lecteur propose une commande de lecture manuelle et un téléchargement MP4 pour les flux compatibles. Le Cast conserve la dernière demande du téléphone et contrôle la durée avant l’enchaînement automatique. Voir [le journal des versions](CHANGELOG.md) pour les limites de validation.

Fork libre de [XFlow](https://github.com/Alchemist-Aloha/xflow), sous licence MIT.
Non affilié à X Corp.

## Versions récentes

### 0.36.0 — recherche progressive et pagination (en validation)

Recherche longue : requête exacte prioritaire, retrait des mots de liaison et combinaisons de 3 puis 2 termes significatifs (jusqu'à 6 variantes distinctes). Les requêtes à opérateurs explicites, phrases citées ou comptes ne sont pas élargies. Pagination indépendante par source/requête/tri ; curseur valide poursuivi même si la page ne contient que des doublons ou vidéos trop courtes. Curseurs absents/répétés/cycliques terminent uniquement leur source. Réserve de recherche : préchargement quand il reste au plus 8 vidéos et préchauffage des 3 suivantes. Les lots sont bornés à 5 requêtes réseau et 18 s avant lancement d'une nouvelle requête (chaque requête a son propre délai) ; deux relances automatiques consécutives maximum après un lot vide, puis écran de continuation/réessai. Cache : recherche sur jusqu'à 4 termes, classement par nombre de termes pertinents et seuil de correspondance de 60 % arrondi au supérieur (tous les termes si 1–2). Déduplication de session par ID, mediaKey et chemin URL sans query/fragment ; durée strictement supérieure à 15 s, durée inconnue vérifiée au lecteur, dislikes exclus. Aucun résultat arbitraire ; le défilement dépend de la disponibilité des sources. Les événements anonymes distinguent requêtes, pages, rejets et épuisement. CI et test Android en attente.

### 0.35.0 — durée minimale et fiabilité (publiée)

Durée minimale stricte >15 s dans le fil, la recherche (réseau et cache), les hashtags et les profils. Les durées absentes sont vérifiées par le lecteur ; les clips trop courts sont écartés sans modifier les likes. Les favoris existants ne sont pas filtrés par ce nouveau réglage. Le plein écran persistant du fil reste distinct du filtre. Recherche : repli Top/Latest dans les deux sens et recherche locale par mots ou profil. Audio : sérialisation des mises à jour de volume et exclusion des lecteurs détruits. Lecture : nouvel essai avec variante vidéo disponible, attente bornée et reprise. Fil : attendre les sources locales initiales, renforcer la diversité des auteurs. Validation CI et réelle en attente.

### 0.34.0 — son et recherche (publiée)

Bouton son commun près de la progression, y compris recherche, profils, hashtags, favoris et plein écran natif. Préférence partagée durant la session, muet au démarrage ; Cast conserve ses commandes distantes. Fil : observation de signatures stables des sources et de l'initialisation plutôt que de tous les réglages, rafraîchissement des abonnements sans invalidation. Recherche X : priorité aux demandes manuelles en attente, réutilisation du dernier couple méthode/opération valide, budget global pour chaque appel. Événements anonymes audio et durée de recherche. CI et validation réelle à confirmer.


### 0.33.0 — diagnostic direct et récupération des vidéos

- Export JSON direct dans Téléchargements sur Android 10+, sans choix d'emplacement ; suppression des événements sauvegardés après succès seulement, collecte automatique maintenue.
- Catégories anonymes d'erreurs HTTP, disponibilité des sources, rejet des candidats et niveau de réserve.
- Recherche : repli Latest lorsque pertinent, profils @compte, cache ; temporisation du service public sur 429/503.
- Découverte : cache inédit correspondant aux thèmes et profils publics de créateurs précédemment aimés/regardés en secours. File conservée lors des changements d'onglet.
- CI [46034662094](https://github.com/Gitskrap/twit-vid/actions/runs/46034662094) réussie ; APK et SHA-256 publiés. Validation réelle de la recherche et de l'export encore nécessaire.

### 0.32.0 — contrôle Cast et recommandations

- Barre de progression distante, lecture/pause TV, synchronisation par identifiant actif et sélection du téléphone vers le Cast.
- Fin de média acceptée uniquement après lecture confirmée de la session correspondante ; sélection concurrente mise en attente.
- Diversité sur six auteurs récents, thèmes élargis à douze, temps de visionnage pondéré, cache prioritaire et diagnostics de diversité.
- CI [46030882795](https://github.com/Gitskrap/twit-vid/actions/runs/46030882795) réussie ; commandes Cast observées dans un rapport réel, enchaînement automatique non confirmé.

### 0.31.0 — journal automatique

- Fenêtre glissante de cinq minutes, maximum 4 000 événements, stockage privé et reprise au redémarrage, export sans démarrage manuel.
- Publication en brouillon jusqu'à présence des deux assets, avec nouvelles tentatives en cas d'échec d'upload.
- CI [45863079177](https://github.com/Gitskrap/twit-vid/actions/runs/45863079177) réussie.

### 0.30.0 — favoris locaux

- Onglet J’aime, grille de miniatures respectant le format, lecteur vertical, retrait d'un favori ; métadonnées protégées du nettoyage.
- Certaines anciennes vidéos aimées peuvent manquer de métadonnées récupérables ; aucune promesse de lecture hors ligne.
- Première publication incomplète (SHA-256 absent après erreur 422), puis relance CI réussie. Ne jamais contourner la vérification de l'intégrité.

### 0.29.0 — réserve et préchargement

- Cible 30 vidéos à venir, préchauffage des trois suivantes, détection des lectures bloquées, avance sécurisée, événements anonymes sur la latence et la réserve.
- CI [45646453139](https://github.com/Gitskrap/twit-vid/actions/runs/45646453139) réussie.

Les descriptions ci-dessous restent historiques ; pour le fonctionnement actuel, voir [ARCHITECTURE.md](ARCHITECTURE.md) et [CHANGELOG.md](CHANGELOG.md).

### 0.28.0 — fiabilité et renouvellement du fil principal
- Le rechargement des abonnements ne réinitialise plus le fil tant que la liste de comptes n'a pas réellement changé.
- Les vidéos de découverte sont conservées localement **avant** affichage ; leur lecture est mémorisée pour éviter qu'elles reviennent au prochain démarrage.
- Les contenus déjà affichés restent à leur place lorsque de nouvelles vidéos arrivent ; seules les nouveautés sont ajoutées à la fin.
- Requêtes de recherche contrôlées, pause sur les sujets épuisés, suppression des doublons par vidéo, média ou URL normalisée.
- Le fil récupère aussi des vidéos déjà mises en cache et correspondant aux préférences locales lorsqu'aucun compte n'est suivi.
- Chargement progressif pour réduire les écrans d'attente ; nouveau bouton pour relancer la recherche lorsqu'aucune vidéo n'est disponible.
- Diagnostic anonyme enrichi : succès/absence du passage à la vidéo suivante après un 👎, doublons évités, absence de nouveautés, requêtes regroupées.

## Versions récentes

### 0.27.0 — diagnostic de fonctionnement anonyme sur demande
- L'utilisateur démarre et arrête explicitement une session dans **Paramètres → Diagnostic anonyme**.
- Enregistre seulement des catégories d'événements techniques avec des durées relatives et des quantités regroupées.
- **Jamais** de vidéo, compte, abonnement, hashtag, recherche, URL, cookie ou erreur brute dans le rapport.
- Aperçu du JSON complet avant partage ; aucun envoi automatique et effacement possible.
- Journal indépendant des logs bruts de l'application, non adapté au partage.


### 0.26.0 — mises à jour directement depuis Twitter vidéo
- Vérification automatique des dernières versions publiques GitHub après déverrouillage de l'application et contrôle manuel dans les paramètres.
- Téléchargement et installation depuis l'application, avec indication de progression et confirmation par Android.
- Vérification de l'empreinte SHA-256 fournie avec chaque nouvel APK signé.
- Aucun secret GitHub intégré au téléphone ; les secrets de signature permanente restent dans GitHub Actions.


### 0.25.0 — recherche, fraîcheur et Cast automatique
- Recherche vidéo et hashtag avec accès X si possible, recherche publique de secours et cache local.
- Recommandations paginées, exclusion des vidéos vues et davantage de renouvellement du fil.
- Tentative d'enchaînement automatique de la vidéo suivante sur Chromecast ; le résultat dépend du téléviseur et des flux disponibles.

### 0.24.0 — lecture et choix personnels
- Son coupé par défaut au lancement.
- Plein écran conservé pendant le défilement vertical.
- Blacklist de hashtags séparée des favoris.
- 👎 local : masquage immédiat et passage à la vidéo suivante.

### 0.23.0 — recommandations et durée
- Recommandations fondées sur les J’aime internes, les vidéos réellement visionnées, les abonnements locaux et les hashtags.
- Dans le fil principal, seules les vidéos de **plus de 15 secondes** sont admissibles.

### 0.21.0–0.22.0 — réactions privées et hashtags
- Les ❤️ et 👎 sont enregistrés localement, **sans liker ni disliker sur X**.
- Le compteur de J’aime affiché provient de X ; un chiffre indisponible est représenté par un tiret.
- Les hashtags suivis orientent les sujets recommandés.

### 0.19.0–0.20.0 — navigation
- Barre de progression tactile avec temps de lecture.
- Session X active affichée dans l'en-tête à la place du nom de l'application.

## Anciennes notes de versions

### Bêta 0.1.0
- Fil vertical exclusivement vidéo, premières optimisations du lecteur et du cache.
- Choix du nom Android « Twitter vidéo » et identifiant `fr.twittervideo.client`.

**Attention :** les premières versions mentionnaient une signature de test.
Les APK récents sont publiés avec une signature Android permanente via GitHub Actions.
Ne pas remplacer cette signature ni l'identifiant Android : cela empêcherait les
mises à jour par-dessus une installation existante.

## Version 0.3.0
- Lecture fiable des dates Twitter (format classique, ISO 8601 et epoch millisecondes).
- Date de secours extraite de l'identifiant Snowflake X, y compris pour les vidéos anciennes en cache.
- Affichage de la date complète et de l'heure sur chaque commentaire.
- Tests automatiques des conversions temporelles avant compilation.

## Version 0.4.0 — Google Cast (bêta)
- Bouton **Caster** sur chaque vidéo, remplaçant l'ancien bouton Partager qui n'était pas fonctionnel.
- Recherche des Chromecast / TV Google Cast et sélection du récepteur.
- Envoie uniquement l'URL HTTPS MP4 au récepteur standard Google Cast. **Pas de mirroring** du téléphone, aucun texte du tweet ni commentaire envoyé.
- Lecture du flux sur le téléviseur, et pause de la même vidéo sur le téléphone ; arrêt de diffusion depuis le sélecteur.
- Limitation importante : les URL X/Twitter protégées, temporaires ou nécessitant des cookies peuvent ne pas fonctionner sur le téléviseur. L'appareil Cast doit pouvoir accéder directement au CDN de X.
- Bibliothèque : flutter_chrome_cast 2.0.0 (BSD-3-Clause).

## Version 0.5.0
- Attend que la session Cast soit réellement connectée avant d'envoyer LOAD.
- N'affiche la réussite qu'après confirmation de la lecture (état PLAYING remonté par le téléviseur).
- Affiche les erreurs et délais d'attente dans le sélecteur Cast.
- Bouton fiole sur chaque appareil pour tester un MP4 public Google, isolant les erreurs du lecteur Cast de celles des vidéos X.

## Signature stable — à configurer une fois
Les anciennes versions utilisaient une clé Android de debug différente à chaque build. Pour ne plus devoir désinstaller aux prochaines mises à jour, les builds nécessitent désormais la même clé de signature permanente. Ne publiez jamais cette clé ou son mot de passe.

Dans le dépôt GitHub : Settings → Secrets and variables → Actions → New repository secret. Créer **ANDROID_KEYSTORE_BASE64** (valeur du fichier privé fourni) et **ANDROID_SIGNING_PASSWORD** (valeur du second fichier privé). Rejouer le workflow GitHub Actions après avoir configuré les deux secrets.

Le fichier de clé original (.p12) et son mot de passe doivent être conservés à part, en lieu sûr. Une fois le premier APK signé avec cette clé installé, les versions suivantes pourront être installées sans perte de données à condition de préserver le même identifiant Android (`fr.twittervideo.client`), la même signature et d'incrémenter le numéro de version. Une **dernière désinstallation** de la 0.4.0 peut être nécessaire : la clé de debug originale de ses builds n'est plus disponible.

## Version 0.6.0 — toucher pour passer en plein écran
- Un appui sur la zone de la vidéo ouvre le lecteur en plein écran, sans couper la lecture.
- Orientation paysage automatique pour les vidéos horizontales et portrait pour les autres.
- Les boutons d’interaction au-dessus de la vidéo restent cliquables et ne déclenchent pas le plein écran.
- Retour avec le bouton quitter le plein écran du lecteur ou la navigation Android ; les commandes de lecture restent accessibles dans le lecteur plein écran.
- Signature Android permanente identique à la version 0.5.0.

## Version 0.7.0
- Un appui sur la vidéo masque la fiche auteur/date/texte, les actions, la barre du haut, la navigation inférieure et la barre de progression. Le second appui les restaure, sans lancer un autre mode plein écran ni changer l'orientation.
- Cast via passerelle HTTP temporaire sur le Wi-Fi local du téléphone, limitée aux MP4 de Twitter (pas de recopie de l'écran, ni transmission des cookies X).
- Transmission HTTP avec Range/CORS pour faciliter le chargement par la TV ; variantes vidéo de qualité inférieure proposées en cas d'incompatibilité.
- Le Cast ne peut pas fonctionner si les appareils ne communiquent pas directement sur le Wi-Fi (réseau invité, isolation des clients), si la connexion X est privée, ou si le codec n'est pas pris en charge.

## Version 0.8.0 — Compteurs fiables
- Corrige la perte des likes, des réponses et de l'état « J'aime » lorsque la vidéo vient du cache.
- Migration locale sans effacer les données ni l'historique de lecture.
- Ne présente plus une donnée inconnue comme un vrai zéro : « — » signifie que les chiffres n'ont pas été reçus de X.
- Actualise les compteurs stockés lorsque la vidéo est récupérée à nouveau depuis X.

- Mise à jour automatique limitée des compteurs de la vidéo affichée lorsque le compte X est connecté (une requête détaillée au maximum toutes les 25 secondes et une tentative par vidéo toutes les 15 minutes).
- Vérification de l'état J'aime avant une action si le cache ne l'a jamais fourni, pour éviter de compter un like inexistant.

## Version 0.9.0 — Qualité du Cast
- Le sélecteur Cast propose **Auto** (défaut), **Haute qualité** et **Économie de données** ; le choix est mémorisé sur le téléphone.
- Auto tente d'abord le MP4 au débit le plus élevé, puis les variantes inférieures seulement en cas d'échec confirmé.
- Haute qualité tente uniquement la meilleure variante, sans baisse de qualité silencieuse. Économie utilise la plus petite variante.
- Le relais Wi-Fi ne réencode pas la vidéo. La qualité dépend des fichiers fournis par X et des capacités du téléviseur.

## Version 0.10.0 — Recherche de vidéos
- Loupe dans le fil pour rechercher des vidéos X par mots-clés ou hashtags, sans être abonné aux comptes.
- Résultats MP4 uniquement, en lecture verticale avec réactions, commentaires et Cast.
- Onglets de tri Récentes et Populaires (Top X), pagination et déduplication.
- Recherche basée sur l'interface X existante : connexion éventuellement nécessaire, accès non officiel susceptible de changer.

## 0.11.0 — Recherche X, volume Cast, paysage
- Cast : boutons Volume +/− du téléphone agissent sur la TV connectée ; réglette de secours dans la fenêtre Cast.
- Recherche : identifiants X mis à jour, méthodes GET/POST, erreurs X visibles, décodage de toutes les instructions de timeline au lieu de la première.
- Lecteur : bouton « Full » retiré ; bascule en paysage avec l'option rotation automatique Android active, en gardant le lecteur et masquant les barres superflues.

## Version 0.12.0 — Recherche X sans session
- La recherche native de X nécessite une session connectée : X répond HTTP 403 sinon. Cette restriction est explicitement signalée avant une recherche, au lieu d'afficher une erreur laissant croire à une panne ou une absence de vidéos.
- Bouton « Se connecter à X » depuis la recherche : l'utilisateur revient à sa requête après authentification.
- La consultation de vidéos locales disponibles sans compte continue de fonctionner ; aucun mécanisme non vérifié de recherche anonyme n'est présenté comme fonctionnel.

## 0.13.0 — Abonnements locaux sans identifiants X
- Ajouter un compte public par @identifiant ou URL, sans se connecter à X, dans une liste conservée sur l'appareil. Retirer un compte reste local, sans modifier les abonnements X.
- Les fiches de comptes enregistrés restent accessibles avec leur identifiant lorsque X bloque le profil ; les vidéos disponibles en cache restent visibles.
- Limite clairement affichée : enregistrer un compte n'autorise pas à consulter ses nouvelles vidéos si X refuse l'accès anonyme.

## 0.14.0 — Recherche et comptes sans connexion X
- La barre Abonnements continue de filtrer les comptes locaux, mais une loupe dédiée et la validation clavier ouvrent maintenant une **recherche globale** de comptes publics.
- Source publique indépendante FxEmbed : suggestions par nom et @identifiant via `/2/typeahead` et profils via `/2/profile/{handle}` (aucune donnée de connexion X transmise).
- Bouton d'ajout manuel disponible même si les résultats de recherche publics échouent ou si le cache local est en chargement.
- Dans la fiche d'un compte enregistré, récupération des vidéos publiques via `/2/profile/{handle}/media` en absence de compte X, lorsqu'elles sont disponibles ; le cache vidéo reste utilisable hors réseau.
- Les résultats de ce service tiers peuvent être limités, incomplets ou indisponibles et ne donnent pas accès aux comptes privés.

## 0.15.0 — Abonnements visibles sans revenir à l'accueil
- Après ajout d'un compte (manuel ou recherche publique), la liste d'abonnements est mise à jour dans le même état Riverpod sans attendre un changement d'onglet.
- Le filtre de recherche local est réinitialisé et son champ synchronisé afin de ne plus cacher les nouveaux comptes.
- Le bouton Ajouter depuis la recherche revient directement à la liste mise à jour ; les recherches réseau facultatives ne bloquent pas l'ajout local.
- Test de non-régression : nouvel abonnement visible même lorsqu'un filtre précédent excluait son nom.


### 0.37.0 — fiabilité recherche et réserve (en validation)

Recherche : une combinaison source/requête/tri est abandonnée après trois pages consécutives sans nouvelle vidéo admissible, même si les curseurs changent. La requête exacte reste prioritaire, contraintes explicites (dont hashtags) préservées. Décodeur X : instructions, ajouts de modules, curseurs typés, enveloppes TweetWithVisibilityResults et MP4 détectées par URL ; priorité aux URL vidéo lorsqu'une photo précède une vidéo. Une première réponse vide peut déclencher une autre méthode/opération dans le budget existant ; mémorisation de l'opération uniquement si elle renvoie des tweets, curseurs associés à leur opération en mémoire. La recherche manuelle n'exclut plus automatiquement les réponses. Fil : déclenchement du remplissage sous 40 vidéos, objectif mesuré 30 inchangé, contrôle toutes les 3 s, cache de candidats élargi, jusqu'à trois sujets et quatre profils par lot, diversité sur dix auteurs récents, exclusion des vidéos déjà en file. Vidéo en échec définitif : quarantaine locale en mémoire de 30 min pour les nouveaux candidats du fil et de la recherche ; pas de dislike ni suppression des favoris. Tests CI et Android à confirmer. Les sources distantes peuvent rester indisponibles.


### 0.38.0 — Cast en arrière-plan et résilience recherche (en validation)

Cast : service Android foreground mediaPlayback démarré lors d'un Cast demandé par l'utilisateur, notification système silencieuse avec action Arrêter le Cast, verrou CPU partiel tant que le relais est actif. Home, changement d'application et verrouillage ne déclenchent pas l'arrêt. onTaskRemoved et fermeture explicite demandent endCurrentSession(true), libèrent service et relais ; stopCastingOnAppTerminated reste true. Pas de redémarrage automatique. Rétablissement de l'état à la reprise et traitement du statut de fin par flux/poll toutes les 3 s ; protection contre les fins obsolètes et les chargements après arrêt. Le téléphone héberge toujours le relais MP4 : arrêt forcé du processus ou réseau perdu peuvent empêcher l'envoi de STOP ; Android peut interrompre un processus même avec un service. Validation sur Chromecast réel indispensable. Recherche : temporisation des opérations HTTP 400/404/405/410/422, pause des sources en échec, conservation du cooldown à la reprise. Codes HTTP numériques validés 100–599 associés uniquement aux événements HTTP anonymes. Cache : URLs vidéo fraîches, durée connue filtrée en SQL, repli sur sujets pertinents ou auteurs positivement signalés, sans contourner blacklist ni dislikes ; profils paginés et espacés, priorité aux auteurs peu présents dans la file. Préchargement : durée réelle mesurée dans les lecteurs en réserve, exclusion du futur clip ≤15 s sans toucher à la page active ni aux favoris. Interface de l'application inchangée (notification Android supplémentaire seulement).


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.


## v0.40.0 — Animation de swipe

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.


## v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.
