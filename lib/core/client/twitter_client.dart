import 'dart:async';
import 'dart:convert';
import 'twitter_account.dart';
import 'search_endpoint_backoff.dart';
import '../models/tweet.dart';
import '../database/entities.dart';
import '../database/repository.dart';
import '../utils/app_logger.dart';
import '../utils/date_utils.dart';
import '../utils/engagement_utils.dart';
import '../../features/settings/settings_provider.dart';
import '../../features/diagnostics/privacy_diagnostics.dart';

class TweetResponse {
  List<Tweet> tweets;
  final String? cursorTop;
  final String? cursorBottom;

  TweetResponse({required this.tweets, this.cursorTop, this.cursorBottom});
}

class TwitterClient {
  // X regularly rotates query IDs; use several independently tracked clients.
  static const String graphqlSearchTimelineUriPath =
      '/graphql/BYppgupFFS2yqVmmRNjlsw/SearchTimeline';
  static const String _alternateGraphqlSearchTimelineUriPath =
      '/graphql/flaR-PUMshxFWZWPNpq4zA/SearchTimeline';
  static const String _legacyGraphqlSearchTimelineUriPath =
      '/graphql/4fpceYZ6-YQCx_JSl_Cn_A/SearchTimeline';
  static const String _olderGraphqlSearchTimelineUriPath =
      '/graphql/R0u1RWRf748KzyGBXvOYRA/SearchTimeline';
  static const String graphqlUserByScreenNameUriPath =
      '/graphql/oUZZZ8Oddwxs8Cd3iW3UEA/UserByScreenName';
  static const String graphqlUserTweetsUriPath =
      '/graphql/rIIwMe1ObkGh_ByBtTCtRQ/UserTweets';
  static const String graphqlFavoriteTweetUriPath =
      '/graphql/lI07N6Otwv1PhnEgXILM7A/FavoriteTweet';
  static const String graphqlUnfavoriteTweetUriPath =
      '/graphql/ZYKSe-w7KEslx3JhSIk5LA/UnfavoriteTweet';
  static const String graphqlTweetDetailUriPath =
      '/graphql/tCivIG3o9ls-9cLxTsdxZQ/TweetDetail';

  // Rate limiting prevention
  static bool _isRequestInProgress = false;
  static DateTime? _rateLimitResetTime;
  static final List<Completer<void>> _requestQueue = [];
  static int _subscriptionChunkIndex = 0;
  static String? _lastSubscribedQuery;
  static (String, String)? _workingSearchOperation;
  static final _searchBackoff = SearchEndpointBackoff();
  static String? _searchAccountId;

  static void _checkSearchAccount() {
    final current = TwitterAccount.currentAccount?.id;
    if (current != _searchAccountId) {
      _searchAccountId = current;
      _searchBackoff.reset();
      _workingSearchOperation = null;
      _cursorOperations.clear();
    }
  }

  static bool get nativeSearchCoolingDown {
    _checkSearchAccount();
    return _searchBackoff.coolingDown || _rateLimitResetTime?.isAfter(DateTime.now()) == true;
  }
  // Bind continuation cursors to their originating operation in memory.
  static final _cursorOperations = <(String, String, String), (String, String)>{};

  static Future<void> _waitForTurn({bool interactive = false, Duration? maxWait}) async {
    final clock = Stopwatch()..start();
    if (_rateLimitResetTime != null) {
      final now = DateTime.now();
      if (now.isBefore(_rateLimitResetTime!)) {
        final waitTime = _rateLimitResetTime!.difference(now);
        AppLogger.log('Rate limit active. Waiting ${waitTime.inSeconds}s...');
        if (maxWait != null && waitTime >= maxWait) {
          throw TimeoutException('X rate limit active');
        }
        await Future.delayed(waitTime);
        _rateLimitResetTime = null;
      }
    }

    if (!_isRequestInProgress) {
      _isRequestInProgress = true;
      return;
    }

    final completer = Completer<void>();
    if (interactive) {
      _requestQueue.insert(0, completer);
    } else {
      _requestQueue.add(completer);
    }
    if (maxWait == null) {
      await completer.future;
    } else {
      final remaining = maxWait - clock.elapsed;
      await completer.future.timeout(remaining.isNegative ? Duration.zero : remaining,
          onTimeout: () {
        _requestQueue.remove(completer);
        throw TimeoutException('X request queue timeout');
      });
    }
  }

  static void _releaseTurn() {
    if (_requestQueue.isNotEmpty) {
      final next = _requestQueue.removeAt(0);
      next.complete();
    } else {
      _isRequestInProgress = false;
    }
  }

  static void resetQueue() {
    AppLogger.log('XFLOW: Resetting request queue');
    _isRequestInProgress = false;
    _rateLimitResetTime = null;
    while (_requestQueue.isNotEmpty) {
      final next = _requestQueue.removeAt(0);
      if (!next.isCompleted) {
        next.completeError(
            Exception('Queue reset due to app lifecycle change'));
      }
    }
  }

  static void _handleRateLimit(int minutes) {
    // minutes comes from settings
    _rateLimitResetTime = DateTime.now().add(Duration(minutes: minutes));
    AppLogger.log(
        '429 Rate Limit Exceeded. Pausing requests for $minutes minutes.');
  }

  static const Map<String, dynamic> defaultFeatures = {
    'android_ad_formats_media_component_render_overlay_enabled': false,
    'android_graphql_skip_api_media_color_palette': false,
    'android_professional_link_spotlight_display_enabled': false,
    'articles_api_enabled': false,
    'articles_preview_enabled': true,
    'blue_business_profile_image_shape_enabled': false,
    'c9s_tweet_anatomy_moderator_badge_enabled': true,
    'commerce_android_shop_module_enabled': false,
    'communities_web_enable_tweet_community_results_fetch': true,
    'creator_subscriptions_quote_tweet_preview_enabled': false,
    'creator_subscriptions_subscription_count_enabled': false,
    'creator_subscriptions_tweet_preview_api_enabled': true,
    'freedom_of_speech_not_reach_fetch_enabled': true,
    'graphql_is_translatable_rweb_tweet_is_translatable_enabled': true,
    'grok_android_analyze_trend_fetch_enabled': false,
    'grok_translations_community_note_auto_translation_is_enabled': false,
    'grok_translations_community_note_translation_is_enabled': false,
    'grok_translations_post_auto_translation_is_enabled': false,
    'grok_translations_timeline_user_bio_auto_translation_is_enabled': false,
    'hidden_profile_likes_enabled': false,
    'highlights_tweets_tab_ui_enabled': false,
    'immersive_video_status_linkable_timestamps': false,
    'interactive_text_enabled': false,
    'longform_notetweets_consumption_enabled': true,
    'longform_notetweets_inline_media_enabled': true,
    'longform_notetweets_richtext_consumption_enabled': true,
    'longform_notetweets_rich_text_read_enabled': true,
    'mobile_app_spotlight_module_enabled': false,
    'payments_enabled': false,
    'post_ctas_fetch_enabled': true,
    'premium_content_api_read_enabled': false,
    'profile_label_improvements_pcf_label_in_post_enabled': true,
    'profile_label_improvements_pcf_label_in_profile_enabled': false,
    'responsive_web_edit_tweet_api_enabled': true,
    'responsive_web_enhance_cards_enabled': false,
    'responsive_web_graphql_exclude_directive_enabled': true,
    'responsive_web_graphql_skip_user_profile_image_extensions_enabled': false,
    'responsive_web_graphql_timeline_navigation_enabled': true,
    'responsive_web_grok_analysis_button_from_backend': true,
    'responsive_web_grok_analyze_button_fetch_trends_enabled': false,
    'responsive_web_grok_analyze_post_followups_enabled': true,
    'responsive_web_grok_annotations_enabled': true,
    'responsive_web_grok_image_annotation_enabled': true,
    'responsive_web_grok_imagine_annotation_enabled': true,
    'responsive_web_grok_share_attachment_enabled': true,
    'responsive_web_grok_show_grok_translated_post': false,
    'responsive_web_jetfuel_frame': true,
    'responsive_web_media_download_video_enabled': false,
    'responsive_web_profile_redirect_enabled': false,
    'responsive_web_text_conversations_enabled': false,
    'responsive_web_twitter_article_notes_tab_enabled': false,
    'responsive_web_twitter_article_tweet_consumption_enabled': true,
    'responsive_web_twitter_blue_verified_badge_is_enabled': true,
    'rweb_lists_timeline_redesign_enabled': true,
    'rweb_tipjar_consumption_enabled': true,
    'rweb_video_screen_enabled': false,
    'rweb_video_timestamps_enabled': false,
    'spaces_2022_h2_clipping': true,
    'spaces_2022_h2_spaces_communities': true,
    'standardized_nudges_misinfo': true,
    'subscriptions_feature_can_gift_premium': false,
    'subscriptions_verification_info_enabled': true,
    'subscriptions_verification_info_is_identity_verified_enabled': false,
    'subscriptions_verification_info_reason_enabled': true,
    'subscriptions_verification_info_verified_since_enabled': true,
    'super_follow_badge_privacy_enabled': false,
    'super_follow_exclusive_tweet_notifications_enabled': false,
    'super_follow_tweet_api_enabled': false,
    'super_follow_user_api_enabled': false,
    'tweet_awards_web_tipping_enabled': false,
    'tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled':
        true,
    'tweetypie_unmention_optimization_enabled': false,
    'unified_cards_ad_metadata_container_dynamic_card_content_query_enabled':
        false,
    'unified_cards_destination_url_params_enabled': false,
    'verified_phone_label_enabled': false,
    'vibe_api_enabled': false,
    'view_counts_everywhere_api_enabled': true,
    'hidden_profile_subscriptions_enabled': false,
  };

  static const Map<String, dynamic> followingFeatures = defaultFeatures;

  static const Map<String, dynamic> searchTimelineFeatures = {
    'rweb_video_screen_enabled': false,
    'rweb_cashtags_enabled': true,
    'profile_label_improvements_pcf_label_in_post_enabled': true,
    'responsive_web_profile_redirect_enabled': false,
    'rweb_tipjar_consumption_enabled': false,
    'verified_phone_label_enabled': false,
    'creator_subscriptions_tweet_preview_api_enabled': true,
    'responsive_web_graphql_timeline_navigation_enabled': true,
    'responsive_web_graphql_skip_user_profile_image_extensions_enabled': false,
    'premium_content_api_read_enabled': false,
    'communities_web_enable_tweet_community_results_fetch': true,
    'c9s_tweet_anatomy_moderator_badge_enabled': true,
    'responsive_web_grok_analyze_button_fetch_trends_enabled': false,
    'responsive_web_grok_analyze_post_followups_enabled': false,
    'responsive_web_jetfuel_frame': true,
    'responsive_web_grok_share_attachment_enabled': true,
    'responsive_web_grok_annotations_enabled': true,
    'articles_preview_enabled': true,
    'responsive_web_edit_tweet_api_enabled': true,
    'graphql_is_translatable_rweb_tweet_is_translatable_enabled': true,
    'view_counts_everywhere_api_enabled': true,
    'longform_notetweets_consumption_enabled': true,
    'responsive_web_twitter_article_tweet_consumption_enabled': true,
    'content_disclosure_indicator_enabled': true,
    'content_disclosure_ai_generated_indicator_enabled': true,
    'responsive_web_grok_show_grok_translated_post': true,
    'responsive_web_grok_analysis_button_from_backend': true,
    'post_ctas_fetch_enabled': false,
    'freedom_of_speech_not_reach_fetch_enabled': true,
    'standardized_nudges_misinfo': true,
    'tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled':
        true,
    'longform_notetweets_rich_text_read_enabled': true,
    'longform_notetweets_inline_media_enabled': false,
    'responsive_web_grok_image_annotation_enabled': true,
    'responsive_web_grok_imagine_annotation_enabled': true,
    'responsive_web_grok_community_note_auto_translation_is_enabled': true,
    'responsive_web_enhance_cards_enabled': false,
  };

  static const Map<String, dynamic> searchTimelineFieldToggles = {
    'withArticleRichContentState': true,
    'withArticlePlainText': false,
    'withGrokAnalyze': false,
    'withDisallowedReplyControls': false,
  };

  void _logTimelineRequest(
    String label,
    Uri uri, {
    Object? context,
  }) {
    final contextText = context == null
        ? ''
        : ' context=${TwitterAccount.compactForLog(context)}';
    AppLogger.log(
        'Timeline request [$label]: ${TwitterAccount.formatUriForLog(uri)}$contextText');
  }

  void _logTimelineResult(
    String label,
    TweetResponse response, {
    Object? context,
  }) {
    final contextText = context == null
        ? ''
        : ' context=${TwitterAccount.compactForLog(context)}';
    AppLogger.log(
        'Timeline result [$label]: tweets=${response.tweets.length} cursorTop=${response.cursorTop ?? 'null'} cursorBottom=${response.cursorBottom ?? 'null'}$contextText');
  }

  static const String graphqlUserByScreenNameNewUriPath =
      '/graphql/IGgvgiOx4QZndDHuD3x9TQ/UserByScreenName';

  static const Map<String, dynamic> newProfileFeatures = {
    'hidden_profile_subscriptions_enabled': true,
    'profile_label_improvements_pcf_label_in_post_enabled': true,
    'responsive_web_profile_redirect_enabled': false,
    'rweb_tipjar_consumption_enabled': false,
    'verified_phone_label_enabled': false,
    'subscriptions_verification_info_is_identity_verified_enabled': true,
    'subscriptions_verification_info_verified_since_enabled': true,
    'highlights_tweets_tab_ui_enabled': true,
    'responsive_web_twitter_article_notes_tab_enabled': true,
    'subscriptions_feature_can_gift_premium': true,
    'creator_subscriptions_tweet_preview_api_enabled': true,
    'responsive_web_graphql_skip_user_profile_image_extensions_enabled': false,
    'responsive_web_graphql_timeline_navigation_enabled': true,
  };

  static const Map<String, dynamic> newProfileFieldToggles = {
    'withPayments': true,
    'withAuxiliaryUserLabels': true,
  };

  Future<Subscription?> fetchProfile(String screenName) async {
    if (screenName.startsWith('@')) screenName = screenName.substring(1);

    // 1. Attempt using the NEW query ID (IGgvgiOx4QZndDHuD3x9TQ)
    try {
      AppLogger.log(
          'Attempting to fetch profile using new query ID (IGgvgiOx4QZndDHuD3x9TQ) for @$screenName');
      final newUri =
          Uri.https('x.com', '/i/api$graphqlUserByScreenNameNewUriPath', {
        'variables': jsonEncode({
          'screen_name': screenName,
          'withHighlightedLabel': true,
          'withSafetyModeUserFields': true,
          'withSuperFollowsUserFields': true
        }),
        'features': jsonEncode({...defaultFeatures, ...newProfileFeatures}),
        'fieldToggles': jsonEncode(newProfileFieldToggles),
      });

      final response = await TwitterAccount.fetch(newUri);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final userRes = data['data']?['user']?['result'];
        if (userRes != null) {
          final legacy = userRes['legacy'];
          AppLogger.log(
              'Successfully fetched profile using NEW query for @$screenName');
          return Subscription(
            id: userRes['rest_id'],
            screenName: legacy?['screen_name'] ?? screenName,
            name: legacy?['name'] ?? screenName,
            profileImageUrl: userRes['avatar']?['image_url'] ??
                legacy?['profile_image_url_https'],
            description: legacy?['description'],
            followersCount: legacy?['followers_count'],
            followingCount: legacy?['friends_count'],
          );
        }
      }
      AppLogger.log(
          'New query returned status ${response.statusCode} or empty data. Attempting fallback...');
    } catch (e) {
      AppLogger.log(
          'New query failed for @$screenName: $e. Attempting fallback...');
    }

    // 2. Fallback to the OLD query ID (oUZZZ8Oddwxs8Cd3iW3UEA)
    try {
      AppLogger.log(
          'Attempting fallback fetch using old query ID (oUZZZ8Oddwxs8Cd3iW3UEA) for @$screenName');
      final oldUri = Uri.https(
          'x.com', '/i/api/graphql/oUZZZ8Oddwxs8Cd3iW3UEA/UserByScreenName', {
        'variables': jsonEncode({
          'screen_name': screenName,
          'withHighlightedLabel': true,
          'withSafetyModeUserFields': true,
          'withSuperFollowsUserFields': true
        }),
        'features': jsonEncode(defaultFeatures)
      });

      final response = await TwitterAccount.fetch(oldUri);
      if (response.statusCode != 200) {
        AppLogger.log(
            'Fallback query also failed with status ${response.statusCode}');
        return null;
      }

      final data = json.decode(response.body);
      final userRes = data['data']?['user']?['result'];
      if (userRes == null) {
        AppLogger.log('Fallback query returned status 200 but no user result');
        return null;
      }

      final legacy = userRes['legacy'];
      AppLogger.log(
          'Successfully fetched profile using FALLBACK query for @$screenName');
      return Subscription(
        id: userRes['rest_id'],
        screenName: legacy?['screen_name'] ?? screenName,
        name: legacy?['name'] ?? screenName,
        profileImageUrl: userRes['avatar']?['image_url'] ??
            legacy?['profile_image_url_https'],
        description: legacy?['description'],
        followersCount: legacy?['followers_count'],
        followingCount: legacy?['friends_count'],
      );
    } catch (e) {
      AppLogger.log('Error in fallback profile fetch: $e');
      return null;
    }
  }

  Future<TweetResponse> fetchUserTweets(String screenName,
      {String? cursor,
      FeedSort? sort,
      Set<MediaFilter>? filters,
      int count = 20,
      int timeoutSeconds = 15}) async {
    AppLogger.log(
        'Timeline request [fetchUserTweets]: screenName=$screenName cursor=${cursor ?? 'null'} sort=${sort?.name ?? 'latest'} count=$count filters=${filters?.map((f) => f.name).join(',') ?? 'none'}');
    return fetchTrendingMedia(
      query: "from:$screenName",
      cursor: cursor,
      sort: sort,
      filters: filters,
      count: count,
      timeoutSeconds: timeoutSeconds,
    );
  }

  Future<List<Subscription>> fetchFollowing(String userId,
      {int maxCount = 2000, int cooldownMinutes = 15}) async {
    final allSubs = <Subscription>[];
    String? currentCursor;

    try {
      while (allSubs.length < maxCount) {
        final variables = {
          "userId": userId,
          "count": 100,
          "includePromotedContent": false,
          "withGrokTranslatedBio": false
        };
        if (currentCursor != null) {
          variables["cursor"] = currentCursor;
        }

        final uri = Uri.https(
            'x.com', '/i/api/graphql/FEcMGoVOUjm0aU9BJrrGZA/Following', {
          'variables': jsonEncode(variables),
          'features': jsonEncode(followingFeatures),
        });

        _logTimelineRequest(
          'fetchFollowing',
          uri,
          context: {
            'userId': userId,
            'cursor': currentCursor,
            'foundSoFar': allSubs.length,
          },
        );

        await _waitForTurn();
        final response = await TwitterAccount.fetch(uri,
            cacheDuration: const Duration(hours: 1));
        _releaseTurn();

        if (response.statusCode == 429) {
          _handleRateLimit(cooldownMinutes);
          break;
        }
        if (response.statusCode != 200) {
          AppLogger.log(
              'fetchFollowing Error: ${response.statusCode} ${response.body}');
          break;
        }

        final data = json.decode(response.body);
        final instructions = List.from(data['data']?['user']?['result']
                ?['timeline']?['timeline']?['instructions'] ??
            []);

        if (instructions.isEmpty) break;

        Map<String, dynamic>? addEntries;
        for (final instruction in instructions) {
          if (instruction is Map<String, dynamic> &&
              (instruction['type'] == 'TimelineAddEntries' ||
                  instruction['__typename'] == 'TimelineAddEntries')) {
            addEntries = instruction;
            break;
          }
        }
        if (addEntries == null) break;

        final entries = List.from(addEntries['entries'] ?? []);
        if (entries.isEmpty) break;

        String? nextCursor;
        int newFound = 0;

        for (final entry in entries) {
          final entryId = entry['entryId'] as String? ?? '';
          if (entryId.startsWith('cursor-bottom-') ||
              entryId.startsWith('sq-cursor-bottom-')) {
            nextCursor = entry['content']?['value'];
            continue;
          }

          final userResult =
              entry["content"]?["itemContent"]?["user_results"]?["result"];
          if (userResult == null) continue;

          final legacy = userResult["core"]?["screen_name"] != null
              ? userResult["core"]
              : userResult["legacy"];
          if (legacy == null) continue;

          allSubs.add(Subscription(
            id: userResult["rest_id"],
            screenName: legacy["screen_name"],
            name: legacy["name"] ?? '',
            profileImageUrl: userResult["avatar"]?["image_url"] ??
                legacy["profile_image_url_https"],
          ));
          newFound++;
        }

        if (newFound == 0 ||
            nextCursor == null ||
            nextCursor == currentCursor) {
          AppLogger.log(
              'Timeline result [fetchFollowing]: stopping newFound=$newFound nextCursor=${nextCursor ?? 'null'} currentCursor=${currentCursor ?? 'null'} total=${allSubs.length}');
          break;
        }
        AppLogger.log(
            'Timeline result [fetchFollowing]: batchAdded=$newFound nextCursor=$nextCursor total=${allSubs.length}');
        currentCursor = nextCursor;
      }
      return allSubs;
    } catch (e) {
      AppLogger.log('Error fetching following: $e');
      return allSubs;
    }
  }

  Future<TweetResponse> fetchTrendingMedia({
    String? cursor,
    String? query,
    FeedSort? sort,
    Set<MediaFilter>? filters,
    int count = 20,
    int cooldownMinutes = 15,
    int? minFaves,
    int timeoutSeconds = 15,
    bool reportErrors = false,
    bool interactive = false,
  }) async {
    _checkSearchAccount();
    if (nativeSearchCoolingDown) {
      if (reportErrors) {
        PrivacyDiagnostics.instance.record(DiagnosticEvent.searchEndpointCooldown);
        throw StateError('Recherche X temporairement en attente.');
      }
      return TweetResponse(tweets: []);
    }
    String finalQuery = query ?? "";

    // Always exclude replies from feed discovery/trending queries to avoid duplicates and noise
    if (!interactive && !finalQuery.contains("-filter:replies")) {
      finalQuery = finalQuery.isEmpty
          ? "-filter:replies"
          : "$finalQuery -filter:replies";
    }

    if (filters != null && filters.isNotEmpty) {
      final filterQueries = <String>[];
      for (final f in filters) {
        switch (f) {
          case MediaFilter.video:
            filterQueries.add("filter:videos");
            break;
          case MediaFilter.image:
            filterQueries.add("filter:images");
            break;
          case MediaFilter.text:
            filterQueries.add("-filter:images -filter:videos");
            break;
        }
      }
      final combinedFilter = filterQueries.length == 1
          ? filterQueries.single : "(${filterQueries.join(' OR ')})";
      finalQuery =
          finalQuery.isEmpty ? combinedFilter : "$finalQuery $combinedFilter";
    } else if (query == null) {
      // Default "All" case: empty query means no extra filters
      finalQuery = "";
    }

    if (sort == FeedSort.popular) {
      final faves = minFaves ?? 100;
      finalQuery += " min_faves:$faves";
    }

    final variables = {
      "rawQuery": finalQuery,
      "count": count,
      "product": sort == FeedSort.trending ? "Top" : "Latest",
      "querySource": "typed_query",
      "withDownvotePerspective": false,
      "withReactionsMetadata": false,
      "withReactionsPerspective": false
    };

    if (cursor != null) variables['cursor'] = cursor;

    Uri buildSearchTimelineUri(String path) =>
        Uri.https('x.com', '/i/api$path', {
          'variables': jsonEncode(variables),
          'features': jsonEncode(searchTimelineFeatures),
          'fieldToggles': jsonEncode(searchTimelineFieldToggles),
        });

    try {
      final operationPaths = <String>[
        graphqlSearchTimelineUriPath,
        _alternateGraphqlSearchTimelineUriPath,
        _legacyGraphqlSearchTimelineUriPath,
        _olderGraphqlSearchTimelineUriPath,
      ];

      final product = variables['product'] as String;
      final cursorOperation = cursor == null ? null : _cursorOperations[(finalQuery, product, cursor)];
      final preferred = cursorOperation ?? _workingSearchOperation;
      final attempts = <(String, String)>[
        if (preferred != null && _searchBackoff.available(preferred)) preferred,
        for (final path in operationPaths)
          for (final method in const ['GET', 'POST'])
            if (cursorOperation == null && (path, method) != preferred &&
                _searchBackoff.available((path, method))) (path, method),
      ];
      if (attempts.isEmpty) {
        if (cursorOperation == null) _searchBackoff.pause(const Duration(seconds: 20));
        if (reportErrors) {
          PrivacyDiagnostics.instance.record(DiagnosticEvent.searchEndpointCooldown);
          throw StateError('Aucune opération X disponible pour cette page.');
        }
        return TweetResponse(tweets: []);
      }
      final budget = Duration(seconds: timeoutSeconds);
      final clock = Stopwatch()..start();
      int? lastStatus;
      TweetResponse? firstEmpty;
      (String, String)? firstEmptyOperation;
      void rememberCursor(TweetResponse page, (String, String) operation) {
        final next = page.cursorBottom;
        if (next == null || next.isEmpty) return;
        _cursorOperations[(finalQuery, product, next)] = operation;
        if (_cursorOperations.length > 256) _cursorOperations.remove(_cursorOperations.keys.first);
      }
      for (final (path, method) in attempts) {
        final getUri = buildSearchTimelineUri(path);
        if (clock.elapsed >= budget) {
          if (firstEmpty != null) break;
          throw TimeoutException('X search deadline');
        }
        {
          _logTimelineRequest('fetchTrendingMedia', getUri, context: {
            'query': finalQuery,
            'method': method,
            'operation': path,
            'cursor': cursor,
          });

          await _waitForTurn(interactive: interactive, maxWait: budget - clock.elapsed);
          late final dynamic response;
          try {
            response = await TwitterAccount.fetch(
              method == 'GET' ? getUri : Uri.https('x.com', '/i/api$path'),
              method: method,
              body: method == 'POST'
                  ? jsonEncode({
                      'variables': variables,
                      'features': searchTimelineFeatures,
                      'fieldToggles': searchTimelineFieldToggles,
                      'queryId': path.split('/')[2],
                    })
                  : null,
            ).timeout(budget - clock.elapsed);
          } finally {
            // Always unblock other X requests even after network timeouts.
            _releaseTurn();
          }

          lastStatus = response.statusCode as int;
          if (lastStatus != 200 && reportErrors) recordSearchHttpStatus(lastStatus);
          if (lastStatus == 429) {
            _handleRateLimit(cooldownMinutes);
            if (reportErrors) {
              throw StateError('X limite actuellement les recherches '
                  '(HTTP 429). Réessaie plus tard.');
            }
            return TweetResponse(tweets: []);
          }
          if (lastStatus == 401 || lastStatus == 403) {
            _searchBackoff.pause(const Duration(minutes: 1));
            if (reportErrors) {
              throw StateError('Accès à la recherche X refusé '
                  '(HTTP $lastStatus). Reconnecte ton compte X.');
            }
            return TweetResponse(tweets: []);
          }
          if (lastStatus == 400 ||
              lastStatus == 404 ||
              lastStatus == 405 || lastStatus == 410 || lastStatus == 422) {
            _searchBackoff.rejected((path, method), lastStatus);
            if (_workingSearchOperation == (path, method)) _workingSearchOperation = null;
            // GET has become unsupported in some clients; try POST and
            // other operation IDs before declaring the search unavailable.
            AppLogger.log('SearchTimeline $method $path HTTP $lastStatus '
                '- trying another method/operation ID');
            continue;
          }
          if (lastStatus != 200) {
            if (lastStatus >= 500) _searchBackoff.pause(const Duration(seconds: 45));
            if (reportErrors) {
              throw StateError('La recherche X a échoué '
                  '(HTTP $lastStatus).');
            }
            return TweetResponse(tweets: []);
          }

          final payload = json.decode(response.body);
          if (payload is! Map<String, dynamic>) {
            if (reportErrors) {
              PrivacyDiagnostics.instance.record(DiagnosticEvent.searchInvalidResponse);
              throw StateError('La réponse de recherche X est invalide.');
            }
            return TweetResponse(tweets: []);
          }
          if (payload['errors'] is List &&
              (payload['errors'] as List).isNotEmpty) {
            final firstError = (payload['errors'] as List).first;
            final details = firstError is Map
                ? firstError['message']?.toString() ?? 'inconnue'
                : 'inconnue';
            if (reportErrors) {
              throw StateError('X a refusé la recherche : $details');
            }
            return TweetResponse(tweets: []);
          }
          final timeline =
              payload['data']?['search_by_raw_query']?['search_timeline'];
          if (timeline is! Map<String, dynamic>) {
            if (reportErrors) {
              PrivacyDiagnostics.instance.record(DiagnosticEvent.searchInvalidResponse);
              throw StateError('La structure des résultats de recherche X '
                  'a changé (timeline absente).');
            }
            return TweetResponse(tweets: []);
          }
          final parsed = parseTimeline(timeline, reportDiagnostics: reportErrors);
          _logTimelineResult('fetchTrendingMedia', parsed, context: {
            'query': finalQuery,
            'operation': path,
            'method': method,
          });
          if (reportErrors && parsed.tweets.isEmpty &&
              (timeline['instructions'] ??
                  timeline['timeline']?['instructions']) is! List) {
            throw StateError('La structure du fil de recherche X '
                'est incompatible avec cette version.');
          }
          // A cursor-only first page is not proof this operation works.
          // Try at most one more successful response on another operation.
          if (parsed.tweets.isEmpty && cursor == null && firstEmpty == null && attempts.length > 1) {
            firstEmpty = parsed;
            firstEmptyOperation = (path, method);
            if (reportErrors) PrivacyDiagnostics.instance.record(DiagnosticEvent.searchOperationEmptyFallback);
            continue;
          }
          _searchBackoff.succeeded((path, method));
          if (parsed.tweets.isNotEmpty) _workingSearchOperation = (path, method);
          rememberCursor(parsed, (path, method));
          return parsed;
        }
      }
      if (firstEmpty != null && firstEmptyOperation != null) {
        rememberCursor(firstEmpty, firstEmptyOperation);
        return firstEmpty;
      }
      if (cursor == null) _searchBackoff.pause(const Duration(seconds: 30));
      if (reportErrors) {
        throw StateError('La recherche X est indisponible : ses identifiants '
            'GraphQL ne répondent plus (dernier code HTTP ' +
            (lastStatus?.toString() ?? 'inconnu') + ').');
      }
      return TweetResponse(tweets: []);
    } catch (e) {
      AppLogger.log('Exception in fetchTrendingMedia: $e');
      if (reportErrors) rethrow;
      return TweetResponse(tweets: []);
    }
  }

  Future<TweetResponse> fetchSubscribedMedia({
    String? cursor,
    FeedSort? sort,
    Set<MediaFilter>? filters,
    int subBatchSize = 10,
    int loadBatchSize = 20,
    int cooldownMinutes = 15,
    bool strictSubscriptionsOnly = true,
    bool includeNativeRetweets = false,
    bool useChunkedSubscriptions = true,
    int? minFaves,
    int maxQueryLength = 480,
    int timeoutSeconds = 15,
  }) async {
    var subs = await Repository.getSubscriptions();

    // Never auto-import the authenticated X account's follows into the
    // separate, locally maintained Twitter vidéo subscriptions.

    if (subs.isEmpty) {
      if (strictSubscriptionsOnly) {
        return TweetResponse(tweets: []);
      }
      return fetchTrendingMedia(
        cursor: cursor,
        sort: sort,
        filters: filters,
        count: loadBatchSize,
        cooldownMinutes: cooldownMinutes,
        minFaves: minFaves,
      );
    }

    String buildUsersClause(Iterable<Subscription> selectedSubs) {
      return selectedSubs.map((s) => 'from:${s.screenName}').join(' OR ');
    }

    String buildQueryFromUsersClause(String usersClause) {
      final base = includeNativeRetweets
          ? 'include:nativeretweets ($usersClause) -filter:replies'
          : '($usersClause) -filter:replies -filter:retweets';
      return base;
    }

    List<String> buildChunkedQueries(List<Subscription> list) {
      final shuffled = [...list]..shuffle();
      final queries = <String>[];

      String currentUsers = '';
      for (final sub in shuffled) {
        final candidate = currentUsers.isEmpty
            ? 'from:${sub.screenName}'
            : '$currentUsers OR from:${sub.screenName}';
        final candidateQuery = buildQueryFromUsersClause(candidate);

        // Keep query comfortably below API query size limits.
        if (candidateQuery.length > maxQueryLength && currentUsers.isNotEmpty) {
          queries.add(buildQueryFromUsersClause(currentUsers));
          currentUsers = 'from:${sub.screenName}';
        } else {
          currentUsers = candidate;
        }
      }

      if (currentUsers.isNotEmpty) {
        queries.add(buildQueryFromUsersClause(currentUsers));
      }
      return queries;
    }

    String query;
    if (cursor != null && _lastSubscribedQuery != null) {
      // Continue pagination on the same query chunk.
      query = _lastSubscribedQuery!;
      AppLogger.log(
          'Fetching subscribed media (Pagination) using last query: $query');
    } else if (useChunkedSubscriptions) {
      final queries = buildChunkedQueries(subs);
      if (queries.isEmpty) {
        if (strictSubscriptionsOnly) return TweetResponse(tweets: []);
        return fetchTrendingMedia(
          cursor: cursor,
          sort: sort,
          filters: filters,
          count: loadBatchSize,
          cooldownMinutes: cooldownMinutes,
          minFaves: minFaves,
          timeoutSeconds: timeoutSeconds,
        );
      }
      final idx = _subscriptionChunkIndex % queries.length;
      query = queries[idx];
      AppLogger.log(
          'Fetching subscribed media (Chunked): Chunk ${idx + 1} of ${queries.length}. Total Subs: ${subs.length}');
      _subscriptionChunkIndex = (_subscriptionChunkIndex + 1) % queries.length;
      _lastSubscribedQuery = query;
    } else {
      final pickedSubs = (subs.toList()..shuffle()).take(subBatchSize);
      final users = buildUsersClause(pickedSubs);
      query = buildQueryFromUsersClause(users);
      AppLogger.log(
          'Fetching subscribed media (Random Sample): ${pickedSubs.length} accounts selected');
      _lastSubscribedQuery = query;
    }

    final response = await fetchTrendingMedia(
      cursor: cursor,
      query: query,
      sort: sort,
      filters: filters,
      count: loadBatchSize,
      cooldownMinutes: cooldownMinutes,
      minFaves: minFaves,
      timeoutSeconds: timeoutSeconds,
    );

    if (!strictSubscriptionsOnly &&
        cursor == null &&
        response.tweets.length < 5) {
      final trendingResponse = await fetchTrendingMedia(
        sort: sort,
        filters: filters,
        count: loadBatchSize,
        cooldownMinutes: cooldownMinutes,
        timeoutSeconds: timeoutSeconds,
      );
      final combined = [...response.tweets];
      final seenIds = response.tweets.map((t) => t.id).toSet();
      for (final t in trendingResponse.tweets) {
        if (!seenIds.contains(t.id)) combined.add(t);
      }
      return TweetResponse(
        tweets: combined,
        cursorTop: response.cursorTop,
        cursorBottom: response.cursorBottom,
      );
    }

    return response;
  }

  Future<TweetResponse> fetchUserTimeline(String userId,
      {String? cursor,
      int cooldownMinutes = 15,
      int count = 20,
      int timeoutSeconds = 15}) async {
    AppLogger.log(
        'Fetching user timeline for userId: $userId, cursor: $cursor');
    final variables = {
      "userId": userId,
      "count": count,
      "includePromotedContent": false,
      "withQuickPromoteEligibilityTweetFields": true,
      "withVoice": true,
      "withV2Timeline": true
    };

    if (cursor != null) variables['cursor'] = cursor;

    final uri = Uri.https('x.com', '/i/api$graphqlUserTweetsUriPath', {
      'variables': jsonEncode(variables),
      'features': jsonEncode(defaultFeatures),
      'fieldToggles': jsonEncode({'withArticlePlainText': false})
    });

    try {
      _logTimelineRequest(
        'fetchUserTimeline',
        uri,
        context: {
          'userId': userId,
          'cursor': cursor,
          'count': count,
        },
      );
      await _waitForTurn();
      late final dynamic response;
      try {
        response = await TwitterAccount.fetch(uri)
            .timeout(Duration(seconds: timeoutSeconds));
      } finally {
        // Never block subsequent search requests when the timeline times out.
        _releaseTurn();
      }

      if (response.statusCode == 429) {
        _handleRateLimit(cooldownMinutes);
        return TweetResponse(tweets: []);
      }
      if (response.statusCode != 200) {
        AppLogger.log(
            'Error fetching user timeline: Status ${response.statusCode}');
        return TweetResponse(tweets: []);
      }

      final data = json.decode(response.body);
      final timeline =
          data['data']?['user']?['result']?['timeline_v2']?['timeline'];
      if (timeline == null) {
        AppLogger.log('User timeline result is null for userId: $userId');
        return TweetResponse(tweets: []);
      }

      AppLogger.log('Successfully fetched user timeline for userId: $userId');
      final tweetResponse = _parseTweets(timeline);
      _logTimelineResult(
        'fetchUserTimeline',
        tweetResponse,
        context: {
          'userId': userId,
          'cursor': cursor,
          'count': count,
        },
      );
      return tweetResponse;
    } catch (e) {
      AppLogger.log('Error fetching user timeline: $e');
      return TweetResponse(tweets: []);
    }
  }

  Future<TweetResponse> fetchUserTimelineByScreenName(String screenName,
      {String? cursor, int cooldownMinutes = 15}) async {
    AppLogger.log(
        'Timeline request [fetchUserTimelineByScreenName]: screenName=$screenName cursor=${cursor ?? 'null'} cooldownMinutes=$cooldownMinutes');
    return fetchTrendingMedia(
      query: "from:$screenName",
      cursor: cursor,
      filters: {}, // All content
      cooldownMinutes: cooldownMinutes,
    );
  }

  Future<TweetResponse> fetchTweetDetail(String focalTweetId,
      {String? cursor}) async {
    final variables = {
      "focalTweetId": focalTweetId,
      "with_rux_injections": false,
      "includePromotedContent": true,
      "withCommunity": true,
      "withQuickPromoteEligibilityTweetFields": true,
      "withBirdwatchNotes": true,
      "withVoice": true,
      "withV2Timeline": true
    };
    if (cursor != null) variables["cursor"] = cursor;

    final uri = Uri.https('x.com', '/i/api$graphqlTweetDetailUriPath', {
      'variables': jsonEncode(variables),
      'features': jsonEncode(defaultFeatures),
    });

    try {
      _logTimelineRequest(
        'fetchTweetDetail',
        uri,
        context: {
          'focalTweetId': focalTweetId,
          'cursor': cursor,
        },
      );
      await _waitForTurn();
      final response = await TwitterAccount.fetch(uri);

      if (response.statusCode != 200) return TweetResponse(tweets: []);
      final result = json.decode(response.body);

      // Agnostic parser can handle the nested instructions in TweetDetail
      final tweetResponse = _parseAgnosticTimeline(result);
      _logTimelineResult(
        'fetchTweetDetail',
        tweetResponse,
        context: {
          'focalTweetId': focalTweetId,
          'cursor': cursor,
        },
      );
      return tweetResponse;
    } catch (e) {
      AppLogger.log('Error fetching tweet detail: $e');
      return TweetResponse(tweets: []);
    } finally {
      _releaseTurn();
    }
  }

  Future<TweetResponse> fetchVideoMixer({
    String? cursor,
    int count = 20,
    Set<MediaFilter>? filters,
  }) async {
    final variables = {
      "count": count,
      "includePromotedContent": true,
      "latestControlAvailable": true,
      "requestContext": "launch",
    };
    if (cursor != null) variables['cursor'] = cursor;

    final uri = Uri.https(
        'x.com', '/i/api/graphql/rAqW5uh6Unfi46lidxFwzA/MediaTabVideoMixer', {
      'variables': jsonEncode(variables),
      'features': jsonEncode(followingFeatures),
    });

    try {
      _logTimelineRequest(
        'fetchVideoMixer',
        uri,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      await _waitForTurn();
      final response = await TwitterAccount.fetch(uri);
      _releaseTurn();

      if (response.statusCode != 200) return TweetResponse(tweets: []);
      final result = json.decode(response.body);
      final tweetResponse = _parseAgnosticTimeline(result);

      if (filters != null && filters.isNotEmpty) {
        tweetResponse.tweets = _applyFilters(tweetResponse.tweets, filters);
      }

      _logTimelineResult(
        'fetchVideoMixer',
        tweetResponse,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      return tweetResponse;
    } catch (e) {
      AppLogger.log('Error fetching VideoMixer: $e');
      return TweetResponse(tweets: []);
    }
  }

  Future<TweetResponse> fetchAlgorithmicTimeline({
    String? cursor,
    int count = 20,
    Set<MediaFilter>? filters,
  }) async {
    final variables = {
      "count": count,
      "includePromotedContent": true,
      "latestControlAvailable": true,
      "requestContext": "launch",
    };
    if (cursor != null) variables['cursor'] = cursor;

    final uri = Uri.https(
        'x.com', '/i/api/graphql/Yf4WJo0fW46TnqrHUw_1Ow/HomeTimeline', {
      'variables': jsonEncode(variables),
      'features': jsonEncode(followingFeatures),
    });

    try {
      _logTimelineRequest(
        'fetchAlgorithmicTimeline',
        uri,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      await _waitForTurn();
      final response = await TwitterAccount.fetch(uri);
      _releaseTurn();

      if (response.statusCode != 200) return TweetResponse(tweets: []);
      final result = json.decode(response.body);
      final tweetResponse = _parseAgnosticTimeline(result);

      if (filters != null && filters.isNotEmpty) {
        tweetResponse.tweets = _applyFilters(tweetResponse.tweets, filters);
      }

      _logTimelineResult(
        'fetchAlgorithmicTimeline',
        tweetResponse,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      return tweetResponse;
    } catch (e) {
      AppLogger.log('Error fetching algorithmic timeline: $e');
      return TweetResponse(tweets: []);
    }
  }

  Future<TweetResponse> fetchChronologicalTimeline({
    String? cursor,
    int count = 20,
    Set<MediaFilter>? filters,
  }) async {
    final variables = {
      "count": count,
      "includePromotedContent": true,
      "latestControlAvailable": true,
      "requestContext": "launch",
    };
    if (cursor != null) variables['cursor'] = cursor;

    final uri = Uri.https(
        'x.com', '/i/api/graphql/hlno2aLQsxiQlOrK-a2V-w/HomeLatestTimeline', {
      'variables': jsonEncode(variables),
      'features': jsonEncode(followingFeatures),
    });

    try {
      _logTimelineRequest(
        'fetchChronologicalTimeline',
        uri,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      await _waitForTurn();
      final response = await TwitterAccount.fetch(uri);
      _releaseTurn();

      if (response.statusCode != 200) return TweetResponse(tweets: []);
      final result = json.decode(response.body);
      final tweetResponse = _parseAgnosticTimeline(result);

      if (filters != null && filters.isNotEmpty) {
        tweetResponse.tweets = _applyFilters(tweetResponse.tweets, filters);
      }

      _logTimelineResult(
        'fetchChronologicalTimeline',
        tweetResponse,
        context: {
          'cursor': cursor,
          'count': count,
          'filters': filters?.map((f) => f.name).toList(),
        },
      );
      return tweetResponse;
    } catch (e) {
      AppLogger.log('Error fetching chronological timeline: $e');
      return TweetResponse(tweets: []);
    }
  }

  List<Tweet> _applyFilters(List<Tweet> tweets, Set<MediaFilter> filters) {
    return tweets.where((tweet) {
      bool matches = false;
      for (final filter in filters) {
        switch (filter) {
          case MediaFilter.video:
            if (tweet.isVideo) matches = true;
            break;
          case MediaFilter.image:
            if (!tweet.isVideo && tweet.mediaUrls.isNotEmpty) matches = true;
            break;
          case MediaFilter.text:
            if (tweet.mediaUrls.isEmpty) matches = true;
            break;
        }
        if (matches) break;
      }
      return matches;
    }).toList();
  }

  /// Deep search for the 'instructions' array within the GraphQL response.
  TweetResponse _parseAgnosticTimeline(Map<String, dynamic> response) {
    Map<String, dynamic>? findTimeline(dynamic obj) {
      if (obj is! Map) return null;
      if (obj.containsKey('instructions')) return obj as Map<String, dynamic>;
      for (final value in obj.values) {
        final result = findTimeline(value);
        if (result != null) return result;
      }
      return null;
    }

    final timeline = findTimeline(response['data'] ?? {});
    if (timeline == null) {
      AppLogger.log(
          'Agnostic Parser: Could not find instructions in response keys: ${response.keys}');
      return TweetResponse(tweets: []);
    }
    return _parseTweets(timeline);
  }

  TweetResponse _parseTweets(Map<String, dynamic> timeline) => parseTimeline(timeline);

  /// Accept entries, replacements and module additions. Walk only timeline
  /// containers, never nested quoted/reposted tweet result payloads.
  TweetResponse parseTimeline(Map<String, dynamic> timeline, {bool reportDiagnostics = false}) {
    final tweets = <Tweet>[];
    final instructions = timeline['instructions'] ?? timeline['timeline']?['instructions'];
    String? cursorTop;
    String? cursorBottom;
    var candidateCount = 0;
    var instructionCount = 0;
    void visit(dynamic node, String entryId, [int depth = 0]) {
      if (depth > 8 || node is! Map) return;
      final id = node['entryId']?.toString() ?? entryId;
      final type = node['cursorType']?.toString().toLowerCase();
      final value = node['value'];
      if (value is String && value.isNotEmpty) {
        if (type == 'bottom' || id.startsWith('cursor-bottom-') || id.startsWith('sq-cursor-bottom-')) {
          cursorBottom = value;
        } else if (type == 'top' || id.startsWith('cursor-top-') || id.startsWith('sq-cursor-top-')) {
          cursorTop = value;
        }
      }
      if (node['tweet_results'] is Map || node['tweetResult'] is Map) {
        candidateCount++;
        parseTweetResult(Map<String, dynamic>.from(node), id, tweets);
        return;
      }
      for (final key in const ['content', 'item', 'itemContent', 'entry']) {
        final child = node[key];
        if (child is Map) visit(child, id, depth + 1);
      }
      for (final key in const ['entries', 'items', 'moduleItems']) {
        final children = node[key];
        if (children is List) {
          for (final child in children) { visit(child, id, depth + 1); }
        }
      }
    }
    if (instructions is List) {
      instructionCount = instructions.length;
      for (final instruction in instructions) { visit(instruction, ''); }
    }
    if (reportDiagnostics) {
      final diagnostics = PrivacyDiagnostics.instance;
      diagnostics.record(DiagnosticEvent.searchTimelineInstructions, resultCount: instructionCount);
      diagnostics.record(DiagnosticEvent.searchTimelineTweetCandidates, resultCount: candidateCount);
      if (candidateCount > tweets.length) {
        diagnostics.record(DiagnosticEvent.searchTimelineDecodeRejected, resultCount: candidateCount - tweets.length);
      }
      if (tweets.isEmpty && cursorBottom != null) {
        diagnostics.record(DiagnosticEvent.searchTimelineCursorOnly);
      }
    }
    final seen = <String>{};
    return TweetResponse(
      tweets: tweets.where((tweet) => seen.add(tweet.id)).toList(),
      cursorTop: cursorTop,
      cursorBottom: cursorBottom,
    );
  }

  void parseTweetResult(
      Map<String, dynamic> itemContent, String entryId, List<Tweet> tweets) {
    try {
      var tweetResult = itemContent['itemContent']?['tweet_results']
              ?['result'] ??
          itemContent['tweet_results']?['result'] ?? itemContent['tweetResult']?['result'];
      if (tweetResult == null) return;

      if (tweetResult['__typename'] == 'TweetWithVisibilityResults') {
        tweetResult = tweetResult['tweet'] ?? tweetResult['tweet_results']?['result'];
      }
      if (tweetResult == null) return;

      if (tweetResult['rest_id'] == null && tweetResult['tweet'] != null) {
        tweetResult = tweetResult['tweet'];
      }

      var legacy = tweetResult['legacy'];
      if (legacy == null) return;

      String tweetId =
          (tweetResult['rest_id'] ?? tweetResult['tweet']?['rest_id'] ?? legacy['id_str'] ?? entryId).toString();
      if (tweetId.isEmpty) return;

      var retweetedStatusResult = tweetResult['retweeted_status_result'] ??
          legacy['retweeted_status_result'] ??
          legacy['repostedStatusResults'];
      if (retweetedStatusResult != null &&
          retweetedStatusResult['result'] != null) {
        var retweetedResult = retweetedStatusResult['result'];
        if (retweetedResult['rest_id'] == null &&
            retweetedResult['tweet'] != null) {
          retweetedResult = retweetedResult['tweet'];
        }
        if (retweetedResult['legacy'] != null) {
          legacy = retweetedResult['legacy'];
          // Use original tweet ID for retweets to allow deduplication
          tweetId = retweetedResult['rest_id'] ?? tweetId;

          var retweetedCore =
              retweetedResult['core'] ?? retweetedResult['tweet']?['core'];
          var retweetedUserResults = retweetedCore?['user_results']?['result'];
          var retweetedScreenName =
              retweetedUserResults?['legacy']?['screen_name'];
          if (retweetedScreenName != null || retweetedCore != null) {
            tweetResult['core'] = retweetedCore;
          }
        }
      }

      final core = tweetResult['core'] ?? tweetResult['tweet']?['core'];
      final userResults = core?['user_results']?['result'];

      final screenName = userResults?['legacy']?['screen_name'] ??
          userResults?['core']?['screen_name'] ??
          'Unknown';

      final userAvatarUrl = userResults?['legacy']
              ?['profile_image_url_https'] ??
          userResults?['avatar']?['image_url'];

      final media = List.from(legacy['entities']?['media'] ?? []);
      final extendedMedia =
          List.from(legacy['extended_entities']?['media'] ?? []);
      final allMedia = extendedMedia.isNotEmpty ? extendedMedia : media;

      if (allMedia.isEmpty) {
        var noteTweetResult =
            tweetResult['note_tweet']?['note_tweet_results']?['result'];
        if (noteTweetResult != null) {
          final noteMedia =
              List.from(noteTweetResult['entity_set']?['media'] ?? []);
          final noteExtendedMedia =
              List.from(noteTweetResult['extended_entities']?['media'] ?? []);
          allMedia.addAll(
              noteExtendedMedia.isNotEmpty ? noteExtendedMedia : noteMedia);
        }
      }

      final mediaUrls = <String>[];
      String? thumbnailUrl;
      String? mediaKey;
      bool isVideo = false;
      int? durationMs;

      if (allMedia.isNotEmpty && allMedia.first['media_url_https'] != null) {
        thumbnailUrl = allMedia.first['media_url_https'];
        mediaKey = allMedia.first['media_key'];
      }

      for (final m in allMedia) {
        if (m is! Map) continue;
        if (m['type'] == 'video' || m['type'] == 'animated_gif') {
          isVideo = true;
          // X returns duration_millis for native videos. Animated GIFs
          // are not treated as long-form clips without verification.
          final rawDuration = m['video_info']?['duration_millis'];
          if (rawDuration is num && rawDuration > 0) {
            durationMs = rawDuration.toInt();
          }
          final variants = List.from(m['video_info']?['variants'] ?? []);
          if (variants.isEmpty) continue;

          var bestVariant = variants
              .where((v) => v is Map && v['url'] != null &&
                  (v['content_type'] == 'video/mp4' || Uri.tryParse(v['url'].toString())?.path.toLowerCase().endsWith('.mp4') == true))
              .toList()
            ..sort((a, b) => (b['bitrate'] ?? 0).compareTo(a['bitrate'] ?? 0));

          if (bestVariant.isNotEmpty) {
            // A photo preceding the video must not become the playback URL.
            if (!mediaUrls.any((url) => Uri.tryParse(url)?.path.toLowerCase().endsWith('.mp4') == true)) mediaUrls.clear();
            thumbnailUrl = m['media_url_https']?.toString() ?? thumbnailUrl;
            mediaKey = m['media_key']?.toString() ?? mediaKey;
            // Keep highest quality first for playback on the phone.
            // Preserve lower-bitrate MP4 variants as Cast fallbacks.
            for (final variant in bestVariant) {
              final url = variant['url']?.toString();
              if (url != null && !mediaUrls.contains(url)) {
                mediaUrls.add(url);
              }
            }
          } else if (variants.first['url'] != null) {
            mediaUrls.add(variants.first['url']);
          }
        } else if (m['type'] == 'photo' && !isVideo) {
          if (m['media_url_https'] != null) {
            mediaUrls.add(m['media_url_https']);
          }
        }
      }

      // X can omit legacy dates. The Snowflake ID provides a reliable
      // timestamp for modern numeric tweet identifiers.
      final createdAt = parseTwitterDateTime(
            legacy['created_at']?.toString() ??
                tweetResult['created_at']?.toString(),
          ) ??
          parseTwitterDateTime(
            legacy['created_at_ms']?.toString() ??
                tweetResult['created_at_ms']?.toString(),
          ) ??
          tweetDateFromSnowflakeId(tweetId);
      if (createdAt == null) {
        AppLogger.log('XFLOW: Unavailable date for tweet $tweetId');
      }

      final rawFavoriteCount = readXCount(legacy['favorite_count']);
      final rawReplyCount = readXCount(legacy['reply_count']);
      final isLiked = legacy['favorited'];

      tweets.add(Tweet(
        id: tweetId,
        text: legacy['full_text'] ?? legacy['text'] ?? '',
        userHandle: '@$screenName',
        retrievedVia: TwitterAccount.currentAccount == null
            ? null
            : '@${TwitterAccount.currentAccount!.screenName}',
        userAvatarUrl: userAvatarUrl,
        mediaKey: mediaKey,
        mediaUrls: mediaUrls,
        thumbnailUrl: thumbnailUrl,
        isVideo: isVideo,
        durationMs: durationMs,
        createdAt: createdAt,
        isLiked: isLiked == true,
        favoriteCount: rawFavoriteCount ?? 0,
        replyCount: rawReplyCount ?? 0,
        favoriteCountKnown: rawFavoriteCount != null,
        replyCountKnown: rawReplyCount != null,
        isLikedKnown: isLiked is bool,
      ));
    } catch (e) {
      AppLogger.log('Error in parseTweetResult for $entryId: $e');
    }
  }
}
