# Recommandations — règles du fil v0.42.0

Sources principales : [local_recommendation_profile.dart](lib/features/feed/local_recommendation_profile.dart), [feed_provider.dart](lib/features/feed/feed_provider.dart), [fresh_video_queue.dart](lib/features/feed/fresh_video_queue.dart), [similar_video_discovery.dart](lib/features/feed/similar_video_discovery.dart). Algorithme heuristique local ; pas de modèle IA entraîné ni de classification visuelle du contenu.

## 1. Profil des intérêts

Les légendes fournissent hashtags normalisés et mots de 4–30 caractères, hors URL, mentions et mots génériques. Les sujets provenant des abonnements sont d'abord extraits et classés ; au plus 8 contribuent au score final.

| Signal | Points ajoutés |
| --- | --- |
| Sujet issu des vidéos des abonnements | +2 par sujet sélectionné |
| Hashtag suivi explicitement | +6 |
| Hashtag d'une vidéo aimée | +8 |
| Mot d'une vidéo aimée | +3 |
| Hashtag visionné, proportion <40 % | +2 |
| Hashtag visionné, proportion 40–79 % | +4 |
| Hashtag visionné, proportion ≥80 % | +7 |
| Mot visionné | +1, ou +2 si proportion ≥80 % |

Le temps significatif est enregistré par incréments de 7 secondes de lecture contiguë, en ignorant les grands sauts de position. Historique récupéré via Repository (40 vidéos récentes par défaut), trois exemples visionnés au maximum par auteur dans le calcul. Lorsque durée ou temps est inconnu, ratio de repli 0,5. Le temps stocké peut être cumulé sur plusieurs lectures : ce ratio est un proxy, pas une mesure parfaite de complétion individuelle.

Un refus retire deux points par thème associé pendant les sept premiers jours, puis un point jusqu’au trentième jour. Les pénalités s’additionnent. Un hashtag explicitement suivi conserve au minimum un point, sauf blocage explicite. Le classement départage les scores égaux par ordre lexical. Le fil demande jusqu’à douze sujets et fait tourner le point de départ.

## 2. Candidats et récupération

- Fil de départ : cache éligible, limité à 45 vidéos ; récupération réseau en parallèle du rendu.
- Sources : abonnements locaux, recherche X authentifiée (Latest), FxEmbed public si échec/absence, puis cache et profils pertinents en secours.
- Chaque appel de découverte interroge jusqu’à trois thèmes et demande 35 candidats par thème. Un curseur qui avance reste utilisable même sur une page vide. Les temporisations des services restent actives.
- Sous 20 candidats, le fil cherche jusqu’à 800 vidéos en cache avec un lien thématique ou un auteur apprécié. Les vidéos déjà sélectionnées sont écartées avant l’échantillonnage.
- Si le lot reste inférieur à 20 vidéos ou à six auteurs, jusqu’à quatre profils publics pertinents peuvent compléter la sélection. La rotation respecte le délai de chaque profil.
- Le fil retient au plus 40 découvertes par appel. Il enregistre les vidéos en cache avant de les proposer.
- En cas de stock étroit, le cache thématique peut fournir des découvertes même avec des abonnements. Aucun ajout de contenu arbitraire ni contournement des restrictions de source.

## 3. Filtres

Le fil requiert une URL utilisable et une durée supérieure à 15 secondes. Le lecteur vérifie les durées inconnues. Le refus explicite porte sur la vidéo. Le classement pénalise temporairement les similarités. Un hashtag de la liste noire exclut la vidéo, même si ce terme est ignoré dans le calcul des affinités. Comparer les hashtags complets de 2 à 40 caractères avant tout filtrage de mots génériques.

Le réglage « Avoid Seen Content » consulte les identifiants de publication et les clés média de l’historique. Une fois désactivé, il autorise les redécouvertes lors des chargements suivants. Les doublons restent éliminés dans la file active. « Strict Subscriptions » contrôle le repli de la requête d’abonnements. Les suggestions personnalisées ont leur propre réglage et les compléments doivent rester liés aux centres d’intérêt.

## 4. Diversité et réserve

`diversifyAuthors` minimise, parmi les candidats restants, la pénalité 5 × occurrences de l'auteur dans les dix derniers emplacements + 10 si auteur identique au précédent. Normalisation des handles, maintien du préfixe, pas de quota dur si peu d'auteurs disponibles. `mixRelatedVideos` alterne par défaut abonnement/découverte (intervalle 1), puis peut compléter avec des découvertes ; le mélange réel dépend des sources et de la disponibilité. Les réglages de saturation et le boost de comptes peu vus s'appliquent également à certains chemins. Aucun ratio 40/25/25/10 n'est implémenté comme quota.

Cible 30 vidéos en réserve, préchauffage courant + trois suivantes, maintenance toutes les 3 s lorsque le fil principal est actif. Charger d'abord le cache, puis le réseau, respecter coalescence et cooldown (25 s en cas de manque de résultats/échec). Ne jamais annoncer que 30 sont garanties.

## 5. Évaluation et tests

Événements anonymes : feedReserveSample, feedReserveAtTarget, feedReserveBelowTarget, feedReserveEmpty, feedDistinctAuthors (fenêtre de 20 candidates), discoveryDistinctAuthors, discoveryTopicCount, discoveryCandidatesRejected, discoveryCacheFallback, discoveryProfileFallback, feedRepeatedCandidatesFiltered, feedNoFreshCandidates.

Un bucket five_to_nineteen ne prouve pas une diversité suffisante ; les commandes Cast ne mesurent pas le temps réellement visionné sur TV. Voir [KNOWN_ISSUES.md](KNOWN_ISSUES.md). Tests : fresh_video_queue_test, similar_video_discovery_test, local_recommendation_profile_test, watched_video_recommendations_test, followed_hashtag_recommendations_test, hashtag_blacklist_test, viewed_video_ids_test, discovery_playback_persistence_test et feed_pagination_cursor_test. Tous sous test/ ; liste CI dans [RELEASE.md](RELEASE.md).


## Évolution v0.34.0

Le fil n'observe plus les modifications générales des réglages UI pour reconstruire la file ; il relit les réglages au chargement et conserve les dépendances de préférences/sources pertinentes. La cible de 30 et les filtres restent inchangés. Les paramètres de récupération sont appliqués aux prochains chargements ou à une actualisation explicite.


## Évolution v0.35.0

Le filtre de durée est désormais partagé par les flux de découverte et la recherche, et contrôlé au lecteur. Les favoris déjà enregistrés sont exemptés. La pénalité de répétition récente d'un auteur passe de 3 à 5 ; les réserves et sources restent prioritaires, pas de garantie de diversité si le stock est limité.


## Recherche indépendante du fil (v0.36.0)

L'élargissement concerne les recherches manuelles, pas les sujets du profil de recommandation ni le fil principal. Recherche longue : requête exacte prioritaire, retrait des mots de liaison et combinaisons de 3 puis 2 termes significatifs (jusqu'à 6 variantes distinctes). Les requêtes à opérateurs explicites, phrases citées ou comptes ne sont pas élargies. Pagination indépendante par source/requête/tri ; curseur valide poursuivi même si la page ne contient que des doublons ou vidéos trop courtes. Curseurs absents/répétés/cycliques terminent uniquement leur source. Réserve de recherche : préchargement quand il reste au plus 8 vidéos et préchauffage des 3 suivantes. Les lots sont bornés à 5 requêtes réseau et 18 s avant lancement d'une nouvelle requête (chaque requête a son propre délai) ; deux relances automatiques consécutives maximum après un lot vide, puis écran de continuation/réessai. Cache : recherche sur jusqu'à 4 termes, classement par nombre de termes pertinents et seuil de correspondance de 60 % arrondi au supérieur (tous les termes si 1–2). Déduplication de session par ID, mediaKey et chemin URL sans query/fragment ; durée strictement supérieure à 15 s, durée inconnue vérifiée au lecteur, dislikes exclus. Aucun résultat arbitraire ; le défilement dépend de la disponibilité des sources. Les événements anonymes distinguent requêtes, pages, rejets et épuisement. CI et test Android en attente.


## Évolution v0.37.0

Préremplissage sous 40, cible de diagnostic 30 inchangée. Jusqu'à 600 candidats locaux (découvertes) et quatre profils de repli ; pénalité de répétition 5 par occurrence dans les dix dernières positions, +10 pour répétition adjacente. Les résultats restent soumis aux filtres de durée, feedback et blacklist ; diversité dépendante du stock disponible. Les curseurs de découverte sont réinitialisés lors du changement de source. L'indisponibilité publique ne doit pas bloquer les autres sujets X.


## Évolution v0.38.0

Repli local : jusqu'à 800 candidats pour la découverte, sujets en priorité puis affinité auteur positive (like explicite, au moins 40 % d'une vidéo regardée avec 7 s minimum, ou deux vidéos regardées de façon significative). Toujours exclure blacklist, dislikes, déjà vus, doublons, vidéos courtes et quarantaine. Préférer les auteurs absents des 20 derniers éléments de file dans la rotation de profils. Les profils ayant un nouveau curseur sont éligibles après 90 s, sinon 5 min ; lots espacés de 12 s. Ne pas solliciter les endpoints de recherche pendant leur cooldown. La cible de réserve reste 30, déclenchement sous 40. Aucun stock infini garanti lorsque les sources sont indisponibles.
