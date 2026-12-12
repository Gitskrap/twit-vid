# Google Cast — fonctionnement et reprise

Implémentation v0.42.0 dans [cast_video_button.dart](lib/features/cast/cast_video_button.dart), [cast_remote_controls.dart](lib/features/cast/cast_remote_controls.dart), [cast_autoplay_queue.dart](lib/features/cast/cast_autoplay_queue.dart), [local_video_proxy.dart](lib/features/cast/local_video_proxy.dart), MainActivity.kt.

## Sélection et reprise en 0.42.0

Quand la TV lit A et que le téléphone demande B puis A, la dernière demande invalide la confirmation de B et libère l’attente du lecteur. Un changement de session ou un arrêt invalide les anciennes confirmations. Après déverrouillage, le fil recherche la vidéo confirmée dans la file courante avant de marquer une vue. Si le chargement demandé depuis le téléphone échoue sur toutes les qualités, l’application libère sa session pour rendre les commandes locales.

L’enchaînement automatique utilise la durée mesurée ou celle du média. Si elle reste inconnue, une sonde muette ouvre le MP4 sans lecture pendant six secondes au maximum. Une mesure absente ou inférieure ou égale à 15 secondes écarte le candidat. Cette décision ne crée aucune réaction.

Sur matériel, contrôler le retour rapide A → B → A, laisser passer deux vidéos écran verrouillé, puis vérifier l’image, la progression et les boutons après déverrouillage. Retirer ensuite l’application des tâches récentes pour vérifier l’arrêt de la session.

## Démarrage et transport

Le bouton Cast ouvre le sélecteur de récepteur Google Cast. Le notifier ActiveCastTweetNotifier conserve récepteur, qualité, playlist, IDs déjà castés, session média et états de chargement/avancement. Une vidéo X est choisie parmi les MP4 HTTPS vidéo.twimg.com, avec repli qualité. Le relais LAN éphémère sert les octets MP4 et les Range HTTP ; pas de duplication d'écran, texte de tweet ou cookie transmis au téléviseur.

Le client attend une session connectée puis envoie LOAD. Le succès nécessite le statut playing associé à l'URL attendue ET à une nouvelle session média ; vérification de l'état courant puis attente du flux (25 s). L'identifiant actif change après confirmation, pas au moment de l'envoi.

## Téléphone comme télécommande

Pendant Cast, TiktokMediaContainer affiche le poster et les commandes distantes ; le lecteur local est mis en pause. CastRemoteControls lit position, durée et état du client distant toutes les 500 ms. Seek à la fin du glissement ; play/pause sur le client Google Cast, pas media_kit. Boutons physiques de volume via le canal natif Android. Si la durée distante manque, utiliser la durée connue de la vidéo. Ne pas confondre une commande envoyée avec une position confirmée sur TV.

```text
Sélection téléphone -> selectFromPhone -> pendingSelection -> LOAD
TV playing confirmé -> activeCastTweetProvider -> écran aligné sur la vidéo
TV IDLE + FINISHED de la session active -> prochaine candidate -> LOAD
```

L'écran visible fournit la file : fil principal, recherche, hashtags, profil ou favoris. Les écouteurs synchronisent les pages quand l'identifiant est présent dans leur liste. Une nouvelle sélection peut superséder une ancienne via génération et sélection en attente. Ne pas déclencher un nouveau LOAD à cause d'un saut de page de synchronisation.

## Fin de lecture

`isConfirmedCastFinish` exige : aucun chargement en cours, lecture préalablement confirmée, session attendue non nulle et égale à celle du statut, IDLE et raison FINISHED. Consommer une fin une seule fois ; ignorer pause, buffering, STOP, anciennes sessions. nextCastVideo filtre non-vidéos, URL absente, clips ≤15 s connus et IDs déjà castés. La recherche de candidats supplémentaires via le fil principal est limitée au contexte home. Arrêt explicite et déconnexion doivent fermer le proxy et remettre l'état à zéro.

## Diagnostic et tests

castPlayStarted/Succeeded/Failed, castVideoFinished, castAutoNextStarted/Succeeded/Empty/Failed, castPhoneSelection/Failed, castPhoneAligned, castSeekCommand, castPlayPauseCommand, castControlFailed, castDisconnected/Stopped. Aucun identifiant ou URL dans l'export.

Test automatique : test/features/cast/cast_autoplay_queue_test.dart, cast_quality_test.dart. Ces tests ne remplacent pas un vrai Chromecast.

Checklist matérielle :
- Caster depuis chaque écran ; vérifier titre/poster et réactions sur la même vidéo.
- Seek avant/arrière et pause/reprise depuis le téléphone et la TV ; vérifier la position réellement atteinte.
- Attendre une fin naturelle sans toucher au téléphone : TV et téléphone passent au même média.
- Swipes rapides, dislike, dernière vidéo, passage à un autre onglet, retour, déconnexion/reconnexion ; aucune lecture fantôme ni boucle.
- Tester réseau Wi-Fi instable et variantes MP4, volume physique et sortie du Cast.

État : les diagnostics v0.32.0 rapportaient 10 lancements réussis et 13 commandes seek sans erreur, mais aucun enchaînement naturel concluant. Rester prudent : [KNOWN_ISSUES.md](KNOWN_ISSUES.md).


## Cycle de vie Android v0.38.0

Service natif `CastKeepAliveService` de type mediaPlayback, démarrage exclusivement à la demande du Cast et notification système. Un partial wake lock soutient le relais local pendant la session, libéré à l'arrêt ; ni écran allumé ni redémarrage automatique du service. Le canal cast_lifecycle transmet serviceStarted/serviceFailed/nativeStop à Dart. `onTaskRemoved` et activité explicitement terminée demandent au SDK `endCurrentSession(true)` ; le bouton Arrêter le Cast ferme la session et le service. `stopCastingOnAppTerminated: true` est conservé. Pas d'arrêt sur paused/hidden, grâce de huit secondes sur déconnexion transitoire, vérification du statut de fin par stream/poll et à la reprise ; jeton de génération empêche le chargement tardif après stop. La synchronisation du fil d'accueil est restaurée à la reprise. La vidéo transite toujours via le relais du téléphone ; impossible de garantir la continuité après destruction du moteur, perte de réseau, restrictions constructeur ou force-stop. Ne pas contourner les règles Android. Tester sur Pixel et Chromecast réels avant de déclarer validé. Références : https://developer.android.com/develop/background-work/services/fgs/service-types ; https://developers.google.com/android/reference/com/google/android/gms/cast/framework/SessionManager .
