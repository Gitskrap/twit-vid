import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  late YamlMap workflow;
  late List<YamlMap> steps;

  setUpAll(() {
    workflow =
        loadYaml(
              File(
                '.github/workflows/twitter-video-android.yml',
              ).readAsStringSync(),
            )
            as YamlMap;
    steps = (workflow['jobs'] as YamlMap)['apk']['steps']
        .cast<YamlMap>()
        .toList(growable: false);
  });

  YamlMap? namedStep(String name) => steps.cast<YamlMap?>().firstWhere(
    (step) => step?['name'] == name,
    orElse: () => null,
  );

  bool conditionMatches(YamlMap step, String eventName, String ref) {
    final rawCondition = step['if'] ?? step[true];
    if (rawCondition == null) return true;
    final condition = rawCondition.toString();
    final terms = condition
        .split('&&')
        .map((term) => term.trim())
        .where((term) => term.isNotEmpty);
    return terms.every((term) {
      final match = RegExp(
        r"^(github\.(event_name|ref))\s*(==|!=)\s*'([^']+)'$",
      ).firstMatch(term);
      expect(match, isNotNull, reason: 'Unsupported release condition: $term');
      final property = match!.group(1);
      final operator = match.group(3);
      final expected = match.group(4);
      final actual = property == 'github.event_name' ? eventName : ref;
      return operator == '==' ? actual == expected : actual != expected;
    });
  }

  void expectReleaseSteps(String eventName, String ref, bool expected) {
    const releaseSteps = [
      'Restore permanent signing key',
      'Build release ARM64',
      'Name APK',
      'Publish APK checksum',
      'Publish direct APK in GitHub Releases',
    ];
    for (final name in releaseSteps) {
      final step = namedStep(name);
      expect(step, isNotNull, reason: 'Missing step: $name');
      expect(
        conditionMatches(step!, eventName, ref),
        expected,
        reason: '$name for event=$eventName ref=$ref',
      );
    }
    final upload = steps.firstWhere(
      (step) => step['uses'] == 'actions/upload-artifact@v4',
    );
    expect(
      conditionMatches(upload, eventName, ref),
      expected,
      reason: 'APK artifact upload for event=$eventName ref=$ref',
    );
  }

  test('push and pull request run checks without signing or publishing', () {
    for (final context in [
      ('push', 'refs/heads/master'),
      ('pull_request', 'refs/pull/19/merge'),
    ]) {
      for (final name in ['Analyze app', 'Test full Flutter suite']) {
        expect(
          conditionMatches(namedStep(name)!, context.$1, context.$2),
          isTrue,
        );
      }
      expectReleaseSteps(context.$1, context.$2, false);
    }
  });

  test('only manual dispatch on master may sign and publish', () {
    expectReleaseSteps('workflow_dispatch', 'refs/heads/master', true);
    expectReleaseSteps('workflow_dispatch', 'refs/heads/topic', false);
    expectReleaseSteps('push', 'refs/heads/master', false);
    expectReleaseSteps('pull_request', 'refs/pull/19/merge', false);
  });

  test('signing material is always cleared after the job', () {
    final cleanup = namedStep('Clear local signing material')!;
    expect(
      cleanup['if']?.toString() ?? cleanup[true].toString(),
      contains('always()'),
    );
    expect(cleanup['run'].toString(), contains('android/key.properties'));
    expect(cleanup['run'].toString(), contains('twitter-video-release.p12'));
  });
}
