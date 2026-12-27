# Twit Vid — repository instructions

## Project overview

**Twit Vid** (GitHub repository `Gitskrap/twit-vid`) is the Flutter Android application branded **Twitter vidéo**. It is an independent fork of [XFlow](https://github.com/Alchemist-Aloha/xflow) focused on public X/Twitter videos, local viewing preferences, and Google Cast.

- Android application ID: **`fr.twittervideo.client`**. Preserve this ID for in-place APK updates.
- Flutter package name: **`xflow`**, retained for import compatibility (`package:xflow/...`). Do not casually rename it.
- Android namespace: **`com.alchemistaloha.xflow`**, also retained to avoid breaking the native app.
- Flutter entrypoint: `lib/main.dart`.
- User-facing README: `README.md`; historical changelog: `TWITTER-VIDEO.md`.
- No affiliation with X Corp.

## Current app behavior

- The Videos tab presents videos longer than 15 seconds and recommends content from *local likes*, meaningfully watched videos, locally followed accounts, and favorite hashtags.
- Likes/dislikes are **local-only**, never POSTed to X. Displayed public like counts come from X's metadata.
- Dislikes exclude clips and related topics. Blacklisted hashtags override favorable signals.
- Search and hashtag pages can use X, public fallback, and cached media; these sources are not always available.
- Video playback starts muted; full-screen mode follows the feed rather than individual videos.
- Google Cast uses a LAN relay for MP4 streaming. Autoplay-next is implemented but receiver compatibility can vary.

## Source map

| Area | Purpose |
| --- | --- |
| `lib/core/` | X/public clients, models, caching and SQLite migrations |
| `lib/features/feed/` | Vertical feed, personalized discovery, hashtags, reactions |
| `lib/features/search/` | Video keyword and hashtag searches |
| `lib/features/player/` | media_kit player pool, seek bar, volume and fullscreen |
| `lib/features/cast/` | Chromecast integration and LAN video proxy |
| `lib/features/subscriptions/` | Local account following |
| `lib/features/settings/` | User preferences |
| `test/` | Flutter tests, with FFI tests for local SQLite |
| `android/` | Android platform configuration and permanent signing setup |

## Environment and commands

- Flutter SDK **3.44+** (GitHub Actions currently uses **3.47.6**).
- Dart SDK **3.12+**, JDK 17, Android SDK.

```bash
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter run
```

Local signed release build (requires configured private Android signing key):

```bash
flutter build apk --release --target-platform android-arm64
```

Never commit `android/key.properties`, Android keystore files, or authentication secrets.

## Publishing and versioning

- **Canonical Android CI / Release workflow:** [`.github/workflows/twitter-video-android.yml`](.github/workflows/twitter-video-android.yml).
- Every signed APK release must publish a matching SHA-256 checksum file as a GitHub Release asset for the in-app updater. The checksum filename is the APK filename followed by `.sha256`.
- Keep the update API endpoint at `Gitskrap/twit-vid` and do not embed any GitHub token in the Android app.
- New releases must increment both version and build number in `pubspec.yaml`, plus the workflow's build/release version and filename.
- The workflow signs releases using GitHub secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_SIGNING_PASSWORD`. The key must remain stable for updates over the existing app.
- GitHub Releases and build artifacts are published in **`Gitskrap/twit-vid`**, not the old `Gitskrap/X-vid` address.
- `.github/workflows/release.yml` is legacy automation, not the primary release procedure. The obsolete one-time v0.16.0 APK publishing workflow was removed to avoid accidentally republishing an old release.
- A documentation-only change does **not** require a new Android version. Normal pushes run checks without signing or publishing; `[skip ci]` may skip checks for a docs-only commit, but never for application or CI changes.
- Signing and publication require a manual `workflow_dispatch` run from `master`; pushes and pull requests only run checks.

## Home video feed stability contract

- Keep the active `PageView` prefix stable during background refreshes and load-more operations; append vetted unseen videos instead of inserting/reordering currently displayed pages.
- Only a real change in normalized local creator handles should invalidate the home feed. The subscriptions tab refreshes counters, sort order, search text, and loading flags often.
- Persist discovered/recommended videos before presenting them; mark the viewed video record on first display so it is filtered on next start.
- Enforce the strictly greater-than-15-seconds rule, local dislikes and hashtag blacklist on every home feed ingress.
- Deduplicate by tweet ID, media key and stable URL (without ephemeral query) where possible. Use short cooldowns when a cursor or topic is exhausted rather than repeatedly requesting page one.
- Keep diagnostics strictly content-blind: only fixed enum events, relative time and bucketed counts. Never export video identifiers or hashes.

## Anonymous diagnostic privacy contract

- `lib/features/diagnostics/privacy_diagnostics.dart` is the **only** source for user-shareable diagnostics.
- The export receives only a closed `DiagnosticEvent` enum and optional **bucketed** result counts. Do not add dynamic strings, hashes, tweet IDs, account identifiers, subscriptions, hashtags, URLs, arbitrary HTTP errors, raw stack traces, or absolute timestamps.
- Diagnostics use a private SQLite journal with a rolling seven-day, 100,000-event limit. Internal timestamps are never exported. Only the export is user-initiated.
- **Never serialize `AppLogger.logs`** or `debugPrint` output into an exported diagnostic report. Raw logs may contain private media or account data.
- Android 10+ writes JSON directly to public Downloads using MediaStore; older Android uses app-specific external Downloads. Delete only exported entries after confirmed write; preserve new entries and failed exports. No chooser, no auto-send.

## Coding constraints

- Use Riverpod 3 APIs that exist in `flutter_riverpod: ^3.3.1`; do not assume `StateProvider` is supported.
- Preserve local user data across SQLite upgrades; add non-destructive migrations and tests for schema changes.
- Reactions stay local; do not revive X like/unlike mutation endpoints.
- Treat X/public APIs as unreliable. Keep fallback paths, visible error handling, cursor separation, and deduplication.
- Since 0.35.0, enforce strictly greater than 15 seconds in the home feed, search (network and cache), hashtags and profiles. Unknown durations must be validated by the player. Keep existing liked videos accessible; skipping invalid duration must never save a dislike or erase a favorite. Do not couple duration validation to persistent home fullscreen.
- Ensure UI changes work during Cast sessions and when no X account is connected.
- Do not overwrite or disable the permanent Android release signature.

## Validation and documentation

- Add focused tests under `test/` for code changes; use `sqflite_common_ffi` for SQLite.
- Run `flutter analyze`, `flutter test`, and validate Android APK builds for release changes.
- Update `README.md`, `CHANGELOG.md`, `TWITTER-VIDEO.md`, relevant technical documentation, `KNOWN_ISSUES.md` and release notes with each version. Do not mark a release as published before checking CI and both assets.
- Keep public repository branding **Twit Vid** and Android branding **Twitter vidéo** distinct from internal package identifiers.
- Project license: MIT; preserve credits and notices for XFlow/Squawker.


## Mandatory handover workflow

1. Read this file, [ARCHITECTURE.md](ARCHITECTURE.md), [KNOWN_ISSUES.md](KNOWN_ISSUES.md), [CHANGELOG.md](CHANGELOG.md), and the relevant subsystem document ([recommendations](RECOMMENDATIONS.md), [Cast](CAST.md), [diagnostics](DIAGNOSTICS.md), [release](RELEASE.md)).
2. Inspect the current branch, latest release, workflow result and source code; documentation can lag. Never assume a reported bug is solved just because code was committed.
3. The maintainer collects feedback in batches. Do not change code, commit, build or publish before explicit GO when a batch is pending. On GO, preserve existing local user data and previously agreed behavior. Prefer a branch and review; if direct master integration is necessary, disclose it.
4. Add targeted regression tests. Validate analyze, the test list in the canonical CI, Android build and actual release assets. Hardware and live service tests remain separate; document what was not tested.
5. Increment the semantic version/build consistently (pubspec, workflow and diagnostic report version) for code releases. Keep the stable package ID/signature. Never republish an existing version merely for documentation.
6. Record the user-visible changes, technical decisions, limitations, regression tests and exact CI/release evidence. For unresolved problems, update KNOWN_ISSUES with reproduction and next checks. Never include the user's raw logs, credentials or identifiers in a public commit.
7. Report the exact stage: code integrated, CI queued/running, tests successful/failed, APK and SHA-256 present, or hardware validation outstanding. No claim of background work.

Additional invariants:
- Chromecast is the playback source of truth during Cast. Remote controls must not seek or play the local media_kit player. Ignore stale FINISHED events during LOAD or from another media session.
- Preserve queue prefix and diversity; recommendation percentages are not hard quotas. Prefer topic relevance and fresh distinct creators without bypassing feedback and blacklist.
- The J’aime tab is local metadata, not offline video storage; never prune liked metadata solely because it is old.
- Diagnostics export must atomically distinguish saved events from events arriving during the write; keep journal on failed export. No absolute timestamps, identifiers or free-form errors in exported JSON.


## Contrat de recherche v0.36.0

Ne pas tronquer arbitrairement une requête à trois mots. Garder la recherche exacte prioritaire ; n'élargir que des recherches simples, sans supprimer les contraintes explicites. Le curseur appartient au triplet source/requête/tri. Une page filtrée vide n'est pas une fin tant que son curseur progresse. Dédupliquer les vidéos sur toute la session, y compris les vidéos retirées, ne jamais contourner le filtre de durée ni le dislike. Précharger et afficher un état de continuation explicite ; limiter les tentatives et respecter les indisponibilités/limites du service. Ne jamais présenter le défilement comme garanti infini. Ajouter tests et diagnostics sans termes ni identifiants.


- v0.37.0: retire search lanes after three consecutive no-progress pages; preserve explicit hashtag syntax and cursor ownership. Decoder tests must use synthetic timelines. Diagnostics may record bounded counts and enum events, never raw payloads or identifiers. Playback quarantine is temporary and must not modify likes or favorites. Retain the 30-video diagnostic target even if refills start sooner.


- v0.38.0: preserve the current visual design. Casting may continue on Home, app switching and screen lock, but explicit Cast stop or removal from recent apps must request receiver stop and release service/proxy. Keep stopCastingOnAppTerminated enabled. No boot or sticky restart. Do not promise receiver STOP on force-stop/process death. Never clear X rate-limit cooldown on normal app resume. HTTP diagnostics may include only validated integer status codes on HTTP events. Early duration rejection must not shift the active page or create a dislike. Preserve existing favorites.


## v0.39.0 — swipes et diagnostics prolongés

Swipe horizontal sur la vidéo : gauche = dislike local puis avance, droite = like local (idempotent, jamais de toggle) puis avance ; le défilement vertical et les boutons restent inchangés. Le recognizer horizontal nécessite 60 px logiques, ignores gestes courts/annulés et laisse les sliders enfants gérer le seek. Retour haptique, pas de changement permanent de DA. Les pages accueil, recherche, hashtag, profil et J’aime branchent les callbacks sur leurs files existantes et la sélection Cast ; au bout d’une file finie sans résultat, aucune nouvelle vidéo ne peut être garantie. En vrai plein écran media_kit hors accueil, la route séparée conserve ses contrôles existants. Diagnostics : jusqu’à 7 jours et 100 000 événements locaux, SQL privé séparé, migration unique du journal SharedPreferences, insertion par lots toutes les secondes (flush à la mise en arrière-plan). Export relatif JSON compact, gzip automatique au-delà de 1 Mo, purge des seuls événements du snapshot après sauvegarde confirmée, nouvelles entrées conservées. Pas d’identifiants, d’URL, de texte, ni de timestamp absolu dans l’export ; compte des événements écartés pour limite. Aperçu tronqué au-delà de 30 000 caractères, export complet. Données antérieures déjà purgées par les anciennes versions irrécupérables. Vérifier compilation, tests et gestes réels Android/Cast.


## v0.40.0 — Animation de swipe

Animation Tinder v0.40.0 : transformation de peinture de la carte vidéo sous le doigt (translation, rotation plafonnée à environ 7°, halo vert menthe avec cœur à droite ou rouge avec pouce à gauche). L’indicateur apparaît progressivement, sans déplacer ni recréer le lecteur. Retour élastique 220 ms si geste insuffisant/annulé, sortie 180 ms pour geste validé. Réduction des animations système respectée (rotation désactivée, transition quasi immédiate). Un PointerUpEvent réel et un drag horizontal reconnu d’au moins 60 px restent obligatoires ; validation de la réaction unique après la sortie, avec protection si page désactivée/détruite. Aucun nouveau like/dislike à l’annulation ou au seek. Si la réserve est vide la carte revient au centre et la logique existante de remplissage prend le relais. Boutons, défilement vertical, Cast, stockage local des réactions et diagnostics 7 jours inchangés. Tests widget : retour, annulation, confirmation après animation, désactivation, isolation du slider. v0.39.0 publiée et CI 48287656019 réussie ; v0.40.0 en validation, test physique Android/Cast nécessaire.


## v0.41.0 — Commandes en paysage

v0.41.0 : commandes de lecture adaptées à l’orientation. Le bouton haut-parleur local (contraste renforcé, zone tactile 48 px, en bas à droite avec marge système) reste présent même si le chrome ou le seek est masqué, y compris pendant le chargement. Le seek réserve son espace et le Cast conserve ses propres commandes et volume. Le son reste muet à chaque nouveau processus, choix partagé entre lecteurs. En paysage, le bloc auteur/description disparaît ; les réactions, réponses et Cast utilisent une rangée d’IconButton compacts au lieu d’une colonne susceptible de déborder. Le cœur en portrait/paysage/plein écran utilise le même VideoReactionButton et le même provider local (tap toggle, swipe like idempotent). Le vrai plein écran media_kit reçoit explicitement le ProviderContainer existant et ne montre pas de date en paysage. Portrait conserve présentation et texte. Tests widget : rotation, hit-test du cœur et toggle, bouton son accessible sans timeline ; validation physique Android/Cast reste nécessaire. Les améliorations algorithmiques évoquées antérieurement ne sont pas incluses dans cette correction ciblée.

## v0.42.0 regression checks

Keep the SQLite 15 view index independent from cache eviction. Check the full Flutter suite on PRs. Verify manual playback, explicit MP4 downloads, receiver alignment after unlock, rapid A → B → A, duplicate-only pages and literal blocked tags up to 40 characters. Preserve local-only reactions and existing favorites. Keep signing and publication on master. See RELEASE.md for the signed build and KNOWN_ISSUES.md for remaining device checks.
