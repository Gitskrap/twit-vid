# Diagnostic anonyme — v0.42.0

Source unique des rapports partageables : [privacy_diagnostics.dart](lib/features/diagnostics/privacy_diagnostics.dart). Interface [anonymous_diagnostics_screen.dart](lib/features/diagnostics/anonymous_diagnostics_screen.dart) et canal Kotlin fr.twittervideo.client/diagnostics.

## Cycle de vie

- Collecte automatique pendant sept jours au maximum, dans la limite de 100 000 événements. Les plus récents sont conservés.
- Stockage privé SQLite avec migration des anciennes entrées SharedPreferences, regroupement des écritures chaque seconde et sauvegarde au passage en arrière-plan.
- Dans Paramètres → Diagnostic anonyme, télécharger le journal disponible. Le JSON est compressé au format gzip au-delà de 1 Mo.
- Capturer les entrées, la borne de séquence, les compteurs et l'instant de référence, recharger les métadonnées avec une attente maximale de 2 secondes, puis générer le JSON. Écrire via Android, retirer seulement les entrées capturées après confirmation, persister le journal réduit. Le rapport et la purge utilisent la même borne, y compris pendant le rechargement des métadonnées. Les événements reçus durant le rechargement ou la sauvegarde restent pour le prochain export. L'origine des horodatages est figée avec le rapport ; un effacement concurrent n'est jamais annulé par la finalisation de l'export. Les entrées capturées déjà évincées par la limite pendant la sauvegarde restent comptées comme perdues si la sauvegarde échoue et ne gonflent pas le compteur suivant si elle réussit. En cas d'erreur de sauvegarde, le journal reste disponible et le compteur corrigé est persisté avant la fin de l'export ; des évictions continues restent couvertes par l'écriture différée habituelle.
- Android 10+ : MediaStore.Downloads avec IS_PENDING, nom twit-vid-anonyme.json (Android peut suffixer les doublons) ; aucun sélecteur de dossier. Android antérieur : répertoire externe de l'application. Effacer le journal manuellement n'efface pas les fichiers déjà téléchargés.
- Les fichiers enregistrés dans Téléchargements restent sous le contrôle de l'utilisateur. Aucun envoi automatique.

## Contrat de données

Format twit_vid_anonymous_diagnostics_v1 : app_version (nom de version installé), app_build_number (numéro de build Android, sous forme de chaîne), window_seconds, elapsed_seconds, event_count, events_dropped_due_to_limit, privacy, summary et timeline. Entrées : elapsed_ms relatif à la fenêtre, event enum, count_bucket et duration_bucket facultatifs. Si les métadonnées Android sont indisponibles, ne répondent pas dans le délai ou échouent lors d'un rechargement, les deux champs valent « unknown » sans conserver d'anciennes valeurs et sans interrompre le diagnostic.

Quantités : zero, one_to_four, five_to_nineteen, twenty_plus. Durées : under_250ms, 250ms_to_1s, 1s_to_3s, 3s_to_6s, 6s_plus. Les événements AtTarget/BelowTarget distinguent le seuil 30 de la réserve ; twenty_plus seul ne suffit pas.

Les heures absolues nécessaires au stockage privé ne sortent jamais dans le JSON. Ne jamais exporter identifiants ou hashes de vidéos/compte, abonnements, hashtags, termes de recherche, URL, contenu, erreurs brutes, cookies, jetons ni identifiant de téléphone. AppLogger et debugPrint sont distincts, et potentiellement sensibles. Ne jamais les joindre à un rapport.

Erreurs réseau : enum fermé (auth HTTP 401/403, rate limit 429, serveur 500/502/503/504, autre, format invalide, timeout, erreur réseau). Ne pas transmettre le texte de l'exception au recorder. Un événement n'est pas une preuve que l'opération distante a abouti si l'API confirme seulement l'envoi.

## Mesures ajoutées en 0.42.0

Les compteurs de découverte distinguent durée, auteur, doublon et préférence. Ils portent sur les recherches de sujets et utilisent des tranches. Leur somme ne restitue pas un décompte exact. Une expiration correspond à une tentative de lecture. En fin de tentatives, une durée restée inconnue est distincte d’une mesure de 15 secondes ou moins. Ces événements ne créent aucun refus.

## Tests et analyse

test/features/diagnostics/privacy_diagnostics_test.dart : démarrage auto, expiration, plafond, anonymat, restauration, purge après succès, conservation en cas d'échec, événements concurrents (rechargement des métadonnées, sauvegarde, effacement, dépassement de capacité) et persistance après redémarrage. Test manuel Android : sauvegarder deux fois, vérifier le dossier, redémarrer, vérifier que les anciens événements ne réapparaissent pas. Tester échec de stockage. La CI ne réalise pas ce test matériel.

Ne jamais déposer de diagnostics utilisateur dans le dépôt public. Documenter les métriques agrégées et leur limite, pas les traces individuelles.


## Évolution v0.34.0

Événements fermés audioMuted, audioUnmuted, audioApplyFailed ; durées bucketées sur searchFound/searchFailed. Un changement de préférence ne garantit pas que la piste audio contient du son. Aucun identifiant ou donnée audio exportée.


## Évolution v0.35.0

Le filtre de durée réutilise videoSkippedTooShort et videoDurationUnknown dans la recherche, les hashtags et les profils. Les erreurs de volume après éviction d'un lecteur ne sont plus comptées comme des erreurs actives. Les autres catégories et le format du rapport restent stables.


## Recherche v0.36.0

searchQueryWords : nombre de mots (bucket uniquement) ; searchQueryBroadened : démarrage d'une variante ; searchPageRequested : lancement d'un lot de pagination ; searchPageAdded/searchPageFiltered : nombre de vidéos acceptées par page ; searchCandidatesRejected : nombre de candidats rejetés (durée, doublons, dislikes ou format) ; searchCursorExhausted : curseur absent/répété/cyclique pour une source ; searchPaginationExhausted : plus de sources en attente. searchFound/searchEmpty/searchFailed couvrent le résultat d'un lot initial ou paginé, ne pas les diviser uniquement par searchStarted. Aucune chaîne de recherche ni curseur dans le JSON.


## Évolution v0.37.0

`searchLaneNoProgress` : abandon après trois pages consécutives sans ajout. `searchTimelineInstructions`, `searchTimelineTweetCandidates`, `searchTimelineDecodeRejected` : nombres bucketés d'instructions, candidats et résultats non décodés. `searchTimelineCursorOnly` : aucun tweet décodé avec curseur bas. `searchOperationEmptyFallback` : essai d'une autre opération après première page vide. `videoTemporaryQuarantine` : échec définitif ajouté à la quarantaine en mémoire. Aucun terme, curseur, ID, URL ni corps HTTP dans le JSON.


## Évolution v0.38.0

Les quatre catégories searchHttp* peuvent contenir `http_status` (entier 100–599 uniquement) ; aucune URL, corps, jeton, requête ni identifiant. `searchEndpointCooldown`, `discoveryNativeCooldown`, `discoveryPublicCooldown` distinguent les requêtes non envoyées, `discoveryNativeFailed` les échecs réels. `castKeepAliveStarted` indique la promotion effective du service ; `castKeepAliveFailed` un échec, `castBackgrounded`, `castResumed`, `castBackgroundAutoNext`, `castNativeStop` les transitions anonymes. `videoPreloadTooShort` indique une durée réelle courte détectée par un lecteur préchargé. L'export garde le format v1 avec un champ optionnel validé. Les codes HTTP ne permettent pas seuls d'identifier la cause d'une indisponibilité.


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.
