# Limites et travaux à vérifier

## Contrôles sur appareil pour la version 0.42.1

- Installer la version signée par-dessus la 0.42.0 et vérifier que les favoris, l’historique et les réglages sont conservés.
- Provoquer des échecs de lecture successifs, quitter puis réafficher le média : vérifier l’absence de relance automatique et la présence de « Réessayer ». Tester la relance après échec de préparation du pool et vérifier qu’elle ne lève pas la quarantaine d’un autre média.
- Dans J’aime, faire échouer le dernier média et vérifier le retour à la grille sans suppression du favori.
- Vérifier lecture/pause, Cast et recherche avec et sans session X. Les tests automatisés ne reproduisent ni un téléphone physique ni un récepteur Chromecast.
- Contrôler la découverte de la release par Paramètres → Mises à jour, la correspondance du SHA-256 et la confirmation Android d’installation.

## Contrôles historiques pour la version 0.42.0

- Installer par-dessus la 0.41.0 et vérifier les favoris et l’historique après redémarrage. Les vues déjà supprimées auparavant sont irrécupérables.
- Désactiver la lecture automatique, toucher Lecture puis Pause et vérifier le son et les réactions dans les deux orientations. Tester le téléchargement sur un MP4 valide. L’accusé de réception d’Android confirme la mise en file, la notification système indique le résultat du transfert.
- Vérifier le retour rapide A → B → A pendant un chargement Cast et la reprise après verrouillage. Les tests automatisés portent sur les décisions et les durées. Ils ne reproduisent pas un récepteur physique.
- Tester la recherche et la pagination avec et sans session X. Une indisponibilité distante ou une URL expirée peut encore empêcher la lecture ou le téléchargement. Le filtrage local ne garantit aucun volume de nouveaux résultats.

## Observations historiques, version 0.33.0 et antérieures

| Sujet | État / preuve | Prochain contrôle |
| --- | --- | --- |
| Recherche X | Un échec sur une recherche dans un rapport v0.32.0. Les interfaces X non officielles changent ; FxEmbed peut renvoyer 503 ou 429. v0.33 ajoute catégories d'erreur et replis. | Tester recherche avec/sans session, plusieurs thèmes, profil @compte, pagination et retour du cache ; vérifier les catégories HTTP. Ne pas affirmer que l'accès X est réparé sans test réel. |
| Découverte de nouveaux auteurs | Trois relevés de découverte à zéro en v0.32.0. Cache et profils pertinents ajoutés en v0.33 ; le repli peut ramener des auteurs déjà connus. | Mesurer découverteDistinctAuthors, volume de rejets, source cache/profil et récurrence. Distinguer absence de candidats et mauvais classement. |
| Réserve vidéo | Stock ≥20 au début d'un rapport v0.32.0, 1–4 plus tard ; une actualisation vide et un échec de chargement. Cible 30, pas une garantie. | Sur plusieurs minutes, suivre AtTarget/BelowTarget, changements d'onglet et refus rapides. Vérifier que le provider n'est pas reconstruit inutilement. |
| Chromecast | 10/10 lancements signalés réussis, 13 commandes seek sans erreur dans un rapport v0.32.0 ; pas de fin naturelle concluante. | Vérifier position réellement atteinte, lecture/pause, passage automatique TV/téléphone, likes/dislikes sur le bon média, swipes rapides et plusieurs écrans. |
| Favoris anciens | Certaines anciennes entrées J’aime peuvent ne plus avoir d'URL/métadonnées récupérables. | Vérifier récupération via détail/profil et maintien du like si le média a disparu. |
| Diagnostic | v0.33.0 code et tests de purge intégrés ; export natif pas encore confirmé sur un téléphone par un rapport postérieur. Écriture privée best effort, stockage plein ou arrêt brutal possibles. | Export successif, redémarrage, échec disque ; contrôler que le journal exporté disparaît et que les nouveaux événements restent. |
| Durée et apprentissage | Durée inconnue validée par le lecteur ; temps de visionnage par incréments de 7 secondes, cumulé. Pas d'apprentissage de complétion Cast confirmé. | Mesurer les visionnages courts/longs, lectures répétées, Cast, effets de la blacklist et du dislike. |
| Publication | v0.30.0 avait un APK sans SHA-256 (upload 422), corrigé par relance. Workflow brouillon + vérification des assets depuis v0.31. | Ne pas contourner SHA-256 ; vérifier les deux assets et la signature stable. Une relance sur un tag déjà publié peut modifier ses assets. |

## Pistes non implémentées ou non validées

- Découverte réellement multi-sources et diversité durable sans dépasser les limites d'accès autorisé ; mieux distinguer score de pertinence, nombre d'auteurs et renouvellement.
- Mesure de confirmation distante du seek et du visionnage Cast sans export d'identité.
- Tests d'intégration Android/Chromecast ; vérifier le cycle complet export → purge → redémarrage.
- Éviter qu'un build de documentation ou une relance arbitraire republie les assets d'une version existante ; utiliser [RELEASE.md](RELEASE.md).

Ces pistes ne constituent pas des promesses de livraison. Attendre GO explicite du mainteneur avant une nouvelle série de modifications.


## Rapport v0.33.0 et validation v0.34.0

Un rapport de cinq minutes montre 3/3 recherches réussies, sept relevés de réserve à la cible, deux lots de découvertes à 20 auteurs ou plus, mais six initialisations du fil et une recherche à environ 7,4 s. Son en recherche signalé inaccessible (en-tête superposé). Les corrections v0.34.0 doivent être testées sur Android : son dans les cinq écrans, persistance sur swipe et plein écran, retour muet après relance, absence de réinitialisation de fil lors du changement d'onglet, délais de recherche et pagination. Aucun test physique encore confirmé. Les délais des services distants restent variables.


### CI v0.34.0

Le premier run 46150153929 a échoué à l'analyse statique : le double de test _FakeTwitterClient dans hashtag_provider_test.dart ne déclarait pas le nouveau paramètre nommé interactive. Signature du double alignée sur TwitterClient, sans changement de comportement de production. Nouvelle CI à vérifier avant publication.


## Rapport v0.34.0 et v0.35.0 à vérifier

Sur 143 secondes, trois chargements initiaux rapprochés, deux erreurs de volume à l'ouverture, un timeout et un échec après réessai vidéo ; deux recherches X vides avec service public indisponible. Réserve à la cible sur 12 relevés. Les corrections v0.35.0 doivent être validées sur Android : seuil 14,999/15/15,001 s, durée inconnue courte ou longue, cache et pagination, dernière vidéo filtrée, plein écran de chaque écran, favoris existants, son au swipe et redémarrage, recherche et stabilité du fil. La disponibilité des sources X n'est pas garantie. Les durées inconnues en Cast nécessitent encore une validation réelle sur récepteur.


## Rapport v0.35.0 — recherche à valider en v0.36.0

Rapport anonyme de cinq minutes : une initialisation du fil, 11/11 relevés de réserve à la cible, 3/3 avances après dislike ; recherche : un lot avec 1–4 résultats, une requête vide, une indisponibilité de la source publique. Pas de preuve d'une limite X de trois mots : la recherche était stricte et le cache exigeait tous les mots. La pagination pouvait s'arrêter sur un curseur absent ou une page vide. Vérifier requêtes 4–8 mots (français/anglais), recherches explicites par compte/hashtag/opérateur, pagination après une page filtrée vide, déduplication, fin de stock et reprise, durée >15 s, arrêt des requêtes lors d'une nouvelle recherche. Le service distant peut rester indisponible et le cache est fini. Le Cast et le téléphone doivent suivre le même média après chargement de la page de fin. Aucun test matériel de la v0.36.0 encore confirmé.


## Rapport v0.36.0 et v0.37.0 à vérifier

Sur 170 secondes : 28 pages X sans tweet décodé en 19 secondes environ, 1–4 résultats de cache, annulation après 20,3 s ; service public indisponible plus tôt. Le rapport ne distingue pas jusqu'ici une réponse réellement vide d'un échec du décodeur. Réserve à la cible 18/35 relevés, 14/14 avances après dislike, trois échecs définitifs de lecture. Vérifier les nouveaux compteurs de structure, le passage à une autre variante après trois pages sans progrès, les curseurs et la réserve. Les fixtures synthétiques ne démontrent pas le fonctionnement du service X réel. La quarantaine est temporaire, sans modification des réactions.


## Rapport v0.37.0 du dernier diagnostic et validation v0.38.0

535 événements en 185 s, réserve 0/49 à la cible, 33/33 avances après dislike, 27 erreurs HTTP génériques, 24 événements de découverte native vide, 24 indisponibilités publiques (y compris cooldown), deux lots manuels sans résultat, quatre vidéos trop courtes. Le rapport ne révèle pas les codes exacts. La nouvelle version doit distinguer vraies réponses vides, erreurs et délais de récupération. Test matériel Cast : ouvrir une vidéo, Home/changer d'app, verrouiller l'écran jusqu'à au moins deux transitions, revenir et vérifier synchronisation/progression ; retirer l'app des récentes et vérifier arrêt récepteur/notification/relais, puis relancer normalement. Vérifier également l'arrêt via l'action système. Un force-stop ou kill système peut empêcher toute notification du Chromecast. Ne pas affirmer que le Cast arrière-plan est validé sans test physique.


Validation v0.38.0 : première CI 47898067496 bloquée à l'analyse par une signature de MockPlayerPool.warmup devenue incompatible après ajout du callback onShortVideo. Signature du mock alignée ; aucune modification du lecteur de production. Relancer la CI complète.


CI v0.39.0 (48285495301) : analyse réussie, 133 tests réussis, un échec sur l'annulation d'un drag horizontal déjà accepté. Flutter peut appeler onDragEnd lors d'un PointerCancelEvent. Listener externe remet le suivi à zéro avant propagation au recognizer. Test de non-régression conservé et assertion ajoutée immédiatement après cancel. La CI doit confirmer le correctif avant publication.


CI 48287171866 : même échec (133/134). Le Listener externe reçoit l'annulation après le callback onDragEnd ; réinitialiser seulement lors de l'annulation ne suffit donc pas. Nouveau contrat : une réaction n'est validée que lorsque le recognizer confirme la distance et qu'un PointerUpEvent du même doigt est reçu, indépendamment de l'ordre des callbacks. Annulation et multitouch invalident le geste, sans supprimer le test. Vérifier également qu'un vrai swipe après annulation fonctionne.
