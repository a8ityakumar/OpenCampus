import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_campus/core/config/app_version.dart';
import 'package:open_campus/domain/models/app_update_config.dart';
import 'package:open_campus/ui/core/theme/app_theme.dart';
import 'package:open_campus/ui/core/widgets/app_update_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('AppVersion.compare uses numeric SemVer comparison', () {
    expect(AppVersion.compare('2.13.0', '2.9.0'), greaterThan(0));
    expect(AppVersion.compare('3.0.0', '2.15.4'), greaterThan(0));
    expect(AppVersion.compare('2.10.0', '2.10.0+5'), 0);
    expect(AppVersion.compare('1.9.9', '2.0.0'), lessThan(0));
    expect(AppVersion.compare('v2.13.0', '2.13.0'), 0);
  });

  test('AppUpdateConfig evaluates force and optional updates accurately', () {
    const config = AppUpdateConfig(
      minVersion: '2.13.0',
      latestVersion: '3.1.0',
      updateUrl: 'https://github.com/a8ityakumar/OpenCampus/releases',
      apkUrl:
          'https://github.com/a8ityakumar/OpenCampus/releases/download/v3.1.0/OpenCampus-android.apk',
      forceUpdate: true,
      updateMessage: 'Please update OpenCampus.',
    );

    expect(config.requiresForceUpdate('2.9.5'), isTrue);
    expect(config.requiresForceUpdate('2.13.0'), isFalse);
    expect(config.hasOptionalUpdate('3.0.0'), isTrue);
    expect(config.hasOptionalUpdate('3.1.0'), isFalse);
    expect(config.effectiveApkUrl, endsWith('.apk'));
  });

  testWidgets('AppUpdatePrompt shows Baad me only when optional',
      (WidgetTester tester) async {
    const config = AppUpdateConfig(
      minVersion: '2.0.0',
      latestVersion: '3.1.0',
      updateUrl: 'https://github.com/a8ityakumar/OpenCampus/releases',
      apkUrl: '',
      forceUpdate: false,
      updateMessage: 'New features are ready!',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: AppUpdatePrompt(config: config, isForced: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New features are ready!'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
    expect(find.text('Baad me'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: AppUpdatePrompt(config: config, isForced: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update karo'), findsOneWidget);
    expect(find.text('Baad me'), findsNothing);
  });

  test('AppUpdatePrompt suppresses optional popup for 24h after dismiss',
      () async {
    expect(await AppUpdatePrompt.shouldShowOptional('3.1.0'), isTrue);
    await AppUpdatePrompt.recordDismissed('3.1.0');
    expect(await AppUpdatePrompt.shouldShowOptional('3.1.0'), isFalse);
    expect(await AppUpdatePrompt.shouldShowOptional('3.2.0'), isTrue);
  });
}
