import 'package:dsh_app/companion/companion_voice_source.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/speech/speech_settings.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/webcross/state/distribution_policy.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/media_generation.dart';
import 'package:dsh_app/state/model_channels_state.dart';
import 'package:dsh_app/state/providers_state.dart';
import 'package:dsh_app/state/subscriptions_state.dart';
import 'package:dsh_app/ui/common/segmented_pill.dart';
import 'package:dsh_app/ui/companion/companion_voice_page.dart';
import 'package:dsh_app/ui/providers/provider_form_page.dart';
import 'package:dsh_app/ui/providers/providers_page.dart';
import 'package:dsh_app/ui/settings/media_settings_page.dart';
import 'package:dsh_app/ui/settings/voice_settings_page.dart';
import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine_settings/support.dart' hide settle;
import '../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../providers/support.dart';
import '../shell/golden_harness.dart' show goldenApp, loadGoldenFonts, usePhoneSurface;

class _PresetSpeechVoiceController extends SpeechVoiceSettingsController {
  _PresetSpeechVoiceController(this._initial);

  final CompanionVoiceSettings _initial;

  @override
  CompanionVoiceSettings? build() => _initial;

  @override
  Future<void> update(CompanionVoiceSettings next) async {
    state = next;
  }
}

Map<String, Object?> _mediaDescribe() {
  Map<String, Object?> model(String id, String label, String kind, String profile) => {
    'id': id,
    'label': label,
    'kind': kind,
    'profile': profile,
  };
  Map<String, Object?> preset({
    required String id,
    required String label,
    required String labelEn,
    required String provider,
    required String profile,
    required String baseUrl,
    required String kind,
    required List<String> models,
    required String keyGroup,
  }) => {
    'id': id,
    'label': label,
    'labelEn': labelEn,
    'provider': provider,
    'profile': profile,
    'baseUrl': baseUrl,
    'responseFormat': '',
    'models': models,
    'kind': kind,
    'keyGroup': keyGroup,
  };
  Map<String, Object?> str([String? def]) => {
    'type': 'string',
    'meta': {'default': ?def},
  };
  final catalog = {
    'v': 1,
    'contract': 'dsh-go/media/catalog',
    'capabilities': {'image': true, 'video': false},
    'models': [
      model('doubao-seedream-5-0-pro', 'Seedream 5.0', 'image', 'ark-image'),
      model('gpt-image-2', 'GPT Image 2', 'image', 'openai-gpt-image'),
      model('gemini-2.5-flash-image', 'Gemini 2.5 Flash Image', 'image', 'openai-compatible'),
    ],
    'presets': [
      preset(
        id: 'ark-image',
        label: '火山方舟 · 图片',
        labelEn: 'Volcengine Ark · Image',
        provider: 'ark',
        profile: 'ark-image',
        baseUrl: 'https://ark.cn-beijing.volces.com',
        kind: 'image',
        models: const ['doubao-seedream-5-0-pro'],
        keyGroup: 'ark',
      ),
      preset(
        id: 'openai-image',
        label: 'OpenAI · 图片',
        labelEn: 'OpenAI · Image',
        provider: 'openai',
        profile: 'openai-gpt-image',
        baseUrl: 'https://api.openai.com/v1',
        kind: 'image',
        models: const ['gpt-image-2'],
        keyGroup: 'openai',
      ),
      preset(
        id: 'gemini-image',
        label: 'Gemini · 图片',
        labelEn: 'Gemini · Image',
        provider: 'gemini',
        profile: 'openai-compatible',
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
        kind: 'image',
        models: const ['gemini-2.5-flash-image'],
        keyGroup: 'gemini',
      ),
    ],
  };
  final value = <String, Object?>{
    'services': <Object?>[],
    'defaults': {'serviceId': '', 'modelId': '', 'imageServiceId': '', 'imageModelId': '', 'videoServiceId': '', 'videoModelId': ''},
    'budget': {'dailyCny': '20', 'unknownPriceHoldCny': '20'},
  };
  return {
    'writable': true,
    'hasDocument': true,
    'namespaces': [
      {
        'ns': 'dsh-media',
        'autoGenerate': true,
        'schema': {
          'type': 'object',
          'meta': {},
          'dict': {
            'services': {
              'type': 'transform',
              'meta': {
                'default': <Object?>[],
                'extra': {'dsh-go/media/catalog': catalog},
              },
              'inner': {'type': 'array', 'meta': {}, 'inner': {'type': 'object', 'meta': {}, 'dict': {}}},
            },
            'defaults': {
              'type': 'object',
              'meta': {},
              'dict': {
                for (final k in ['serviceId', 'modelId', 'imageServiceId', 'imageModelId', 'videoServiceId', 'videoModelId'])
                  k: str(''),
              },
            },
            'budget': {
              'type': 'object',
              'meta': {},
              'dict': {'dailyCny': str('20'), 'unknownPriceHoldCny': str('20')},
            },
          },
        },
        'value': value,
        'base': value,
        'revision': 1,
      },
    ],
  };
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  group('ProvidersPage distribution policy', () {
    testWidgets('cn hides subscriptions and shows compliant hint when empty', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      usePhoneSurface(tester);
      final subs = FakeSubscriptionBackend(
        available: true,
        statuses: const [
          SubscriptionStatus(subscription: Subscription.chatgpt, signedIn: false),
          SubscriptionStatus(subscription: Subscription.claude, signedIn: false),
          SubscriptionStatus(subscription: Subscription.chatgptOfficial, signedIn: false),
        ],
      );
      await tester.pumpWidget(
        goldenApp(
          home: const ProvidersPage(),
          brightness: Brightness.light,
          overrides: [
            ...providerOverrides(FakeProviderBackend(profiles: const []), subscriptions: subs),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
          ],
        ),
      );
      await settle(tester);

      expect(find.text('ChatGPT'), findsNothing);
      expect(find.text('Claude'), findsNothing);
      expect(find.text('OpenAI'), findsNothing);
      expect(find.text(appL10n.webCrossProvidersCnHint), findsOneWidget);
      expect(subs.calls, isEmpty);
    });

    testWidgets('global shows subscriptions', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      usePhoneSurface(tester);
      final subs = FakeSubscriptionBackend(
        available: true,
        statuses: const [
          SubscriptionStatus(subscription: Subscription.chatgpt, signedIn: false),
          SubscriptionStatus(subscription: Subscription.claude, signedIn: false),
        ],
      );
      await tester.pumpWidget(
        goldenApp(
          home: const ProvidersPage(),
          brightness: Brightness.light,
          overrides: [
            ...providerOverrides(FakeProviderBackend(profiles: const []), subscriptions: subs),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.global),
          ],
        ),
      );
      await settle(tester);

      expect(find.text('ChatGPT'), findsOneWidget);
      expect(find.text('Claude'), findsOneWidget);
    });
  });

  group('ProviderFormPage cn presets', () {
    testWidgets('shows four domestic presets, locks Base URL, switches to MiniMax, and saves without DiscardGuard when untouched', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 2800);
      addTearDown(tester.view.reset);

      final backend = FakeProviderBackend(
        discoverResult: const [DiscoveredModel(id: 'MiniMax-M2.7')],
      );

      await tester.pumpWidget(
        goldenApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<String>(builder: (_) => const ProviderFormPage()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          brightness: Brightness.light,
          overrides: [
            ...providerOverrides(backend),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
          ],
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);

      expect(find.text('DeepSeek'), findsWidgets);
      expect(find.text('智谱 GLM'), findsOneWidget);
      expect(find.text('Kimi'), findsOneWidget);
      expect(find.text('MiniMax'), findsOneWidget);
      expect(find.byType(SegmentedPill<ProviderApi>), findsNothing);
      expect(find.text('https://api.deepseek.com/v1'), findsOneWidget);
      expect(find.text(appL10n.webCrossProviderEndpointLocked), findsOneWidget);

      // Untouched back navigation does not trigger discard confirmation.
      await tester.tap(find.byTooltip('返回'));
      await settle(tester);
      expect(find.text('open'), findsOneWidget);

      await tester.tap(find.text('open'));
      await settle(tester);

      await tester.tap(find.text('MiniMax'));
      await settle(tester);
      expect(find.text('https://api.minimaxi.com/v1'), findsOneWidget);

      final baseUrlField = tester.widget<TextField>(
        find.descendant(
          of: find.ancestor(of: find.text('Base URL'), matching: find.byType(Column)).first,
          matching: find.byType(TextField),
        ),
      );
      expect(baseUrlField.readOnly, isTrue);

      final keyField = find.descendant(
        of: find.ancestor(of: find.text('API Key'), matching: find.byType(Column)).first,
        matching: find.byType(TextField),
      );
      await tester.enterText(keyField, 'sk-minimax-test');
      await tester.pump();

      await tester.tap(find.text(appL10n.engineProviderAddManually));
      await settle(tester);
      await tester.enterText(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'MiniMax-M2.7',
      );
      await tester.tap(find.widgetWithText(FilledButton, appL10n.commonAdd));
      await settle(tester);

      await tester.tap(find.text(appL10n.commonSave));
      await settle(tester);

      final created = backend.calls.firstWhere((c) => c.$1 == 'create').$2;
      expect(created['baseURL'], 'https://api.minimaxi.com/v1');
      expect(created['api'], 'openai-completions');
    });

    testWidgets('editing existing provider in cn mode keeps Base URL read-only', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 2800);
      addTearDown(tester.view.reset);

      const existing = CustomProvider(
        id: 'custom-deepseek',
        displayName: 'DeepSeek',
        api: ProviderApi.openaiCompletions,
        baseUrl: 'https://api.deepseek.com/v1',
        models: [ProviderModelSpec(id: 'deepseek-chat')],
      );
      await tester.pumpWidget(
        goldenApp(
          home: const ProviderFormPage(existing: existing),
          brightness: Brightness.light,
          overrides: [
            ...providerOverrides(FakeProviderBackend()),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
          ],
        ),
      );
      await settle(tester);

      expect(find.text(appL10n.webCrossProviderPresetLabel), findsNothing);
      final baseUrlField = tester.widget<TextField>(
        find.descendant(
          of: find.ancestor(of: find.text('Base URL'), matching: find.byType(Column)).first,
          matching: find.byType(TextField),
        ),
      );
      expect(baseUrlField.readOnly, isTrue);
    });
  });

  group('Voice and Media compliance', () {
    testWidgets('CompanionVoicePage hides OpenAI preset and OpenAI-compatible source in cn and falls back from openai preset', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 2800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        goldenApp(
          home: const CompanionVoicePage(shared: true),
          brightness: Brightness.light,
          overrides: [
            operatingSystemProvider.overrideWithValue('ios'),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
            speechVoiceSettingsProvider.overrideWith(
              () => _PresetSpeechVoiceController(
                const CompanionVoiceSettings(source: CompanionVoiceSource.preset, preset: 'openai'),
              ),
            ),
          ],
        ),
      );
      await settle(tester);

      expect(find.text('小米 MiMo'), findsOneWidget);
      expect(find.text('硅基流动'), findsOneWidget);
      expect(find.text('阿里云百炼'), findsOneWidget);
      expect(find.text('OpenAI'), findsNothing);
      expect(find.text('platform.openai.com'), findsNothing);
      expect(find.text(appL10n.companionVoiceOpenai), findsNothing);
      expect(find.text(appL10n.webCrossVoicePresetHintCn), findsOneWidget);
    });

    testWidgets('CompanionVoicePage shows OpenAI preset and source in global', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 2800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        goldenApp(
          home: const CompanionVoicePage(shared: true),
          brightness: Brightness.light,
          overrides: [
            operatingSystemProvider.overrideWithValue('ios'),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.global),
            speechVoiceSettingsProvider.overrideWith(
              () => _PresetSpeechVoiceController(
                const CompanionVoiceSettings(source: CompanionVoiceSource.preset, preset: 'mimo'),
              ),
            ),
          ],
        ),
      );
      await settle(tester);

      expect(find.text('OpenAI'), findsOneWidget);
      expect(find.text(appL10n.companionVoiceOpenai), findsOneWidget);
    });

    testWidgets('VoiceSettingsPage uses cn cloud ASR hint without OpenAI/Whisper', (tester) async {
      await tester.runAsync(loadGoldenFonts);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(780, 2800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        goldenApp(
          home: const VoiceSettingsPage(),
          brightness: Brightness.light,
          overrides: [
            operatingSystemProvider.overrideWithValue('android'),
            activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
            hostsProvider.overrideWith(FixedHosts.new),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
          ],
        ),
      );
      await settle(tester);

      expect(find.text(appL10n.webCrossVoiceCloudHintCn), findsOneWidget);
      expect(find.text(appL10n.voiceModeCloudHint), findsNothing);
    });

    testWidgets('MediaSettingsPage filters openai and gemini presets in cn', (tester) async {
      final host = FakeSettingsHost(describe: _mediaDescribe());
      final client = await fakeClient(host);
      addTearDown(client.close);

      await tester.runAsync(loadGoldenFonts);
      usePhoneSurface(tester);

      await tester.pumpWidget(
        goldenApp(
          home: const MediaSettingsPage(),
          brightness: Brightness.light,
          overrides: [
            ...engineOverrides(client),
            mediaPluginProvider.overrideWithValue(MediaPluginState.ready),
            distributionPolicyProvider.overrideWithValue(DistributionPolicy.cn),
          ],
        ),
      );
      await settle(tester);

      await tester.tap(find.text(appL10n.mediaSettingsAddService));
      await settle(tester);

      expect(find.text('火山方舟 · 图片'), findsOneWidget);
      expect(find.text('OpenAI · 图片'), findsNothing);
      expect(find.text('Gemini · 图片'), findsNothing);
    });
  });

  group('Distribution policy and channel presets', () {
    test('channelPresetsFor retains only four domestic channels in cn and includes minimax in global', () {
      expect(
        channelPresetsFor(DistributionPolicy.cn).map((p) => p.id),
        ['deepseek', 'kimi', 'zhipu', 'minimax'],
      );
      expect(
        channelPresetsFor(DistributionPolicy.global).map((p) => p.id),
        containsAll(['deepseek', 'anthropic', 'openai', 'gemini', 'kimi', 'zhipu', 'minimax', 'openrouter']),
      );
    });

    test('Pocket overrides fail closed to cn when config is missing', () {
      final container = ProviderContainer(
        overrides: [
          ...webCrossAppOverrides(),
          webCrossAppConfigProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(distributionPolicyProvider).cnRestricted, isTrue);
    });

    test('Pocket overrides resolve global policy when config distribution is global', () {
      final container = ProviderContainer(
        overrides: [
          ...webCrossAppOverrides(),
          webCrossAppConfigProvider.overrideWithValue(
            WebCrossAppConfig.parse(
              environment: 'prod',
              distribution: 'global',
              accountUrl: 'https://account.example.test',
              debug: false,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(distributionPolicyProvider).cnRestricted, isFalse);
    });

  });
}
