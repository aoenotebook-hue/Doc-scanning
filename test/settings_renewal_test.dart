import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scan_and_open/core/settings.dart';
import 'package:scan_and_open/screens/settings_screen.dart';

void main() {
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');

  Future<void> openSettings(WidgetTester tester) async {
    final settings = AppSettings();
    addTearDown(settings.dispose);
    await tester
        .pumpWidget(MaterialApp(home: SettingsScreen(settings: settings)));
    await tester.scrollUntilVisible(find.text('Your data'), 250);
  }

  testWidgets('iPhone renewal opens the named shortcut and offers setup help',
      (tester) async {
    String? launchedUrl;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      launchedUrl = (call.arguments as Map)['url'] as String;
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await openSettings(tester);
    await tester.ensureVisible(find.text('Renew on Mac'));
    await tester.tap(find.text('Renew on Mac'));
    await tester.pumpAndSettle();

    expect(
        launchedUrl, 'shortcuts://run-shortcut?name=Renew%20Scan%20%26%20Open');
    expect(find.text('Set up renewal from iPhone'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('Android settings hide iPhone renewal', (tester) async {
    await openSettings(tester);
    expect(find.text('Renew on Mac'), findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('iPhone Settings shows the installed profile expiration',
      (tester) async {
    const platform = MethodChannel('app.scanandopen/platform');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final expiry = DateTime(2026, 12, 27, 22, 7);
    messenger.setMockMethodCallHandler(platform, (call) async {
      return switch (call.method) {
        'getProvisioningExpiration' => expiry.millisecondsSinceEpoch / 1000,
        'getExpiryReminderEnabled' => false,
        _ => throw MissingPluginException(call.method),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
    await openSettings(tester);
    await tester.pumpAndSettle();
    final row = find.text('App expires');
    await tester.ensureVisible(row);
    final localizations = MaterialLocalizations.of(tester.element(row));
    final day = localizations.formatFullDate(expiry);
    final time = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(expiry));
    expect(find.text('$day · $time'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('the renewal screen lets users schedule and cancel a reminder',
      (tester) async {
    const platform = MethodChannel('app.scanandopen/platform');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final expiry = DateTime(2026, 12, 27, 22, 7);
    final requests = <bool>[];
    messenger.setMockMethodCallHandler(platform, (call) async {
      if (call.method == 'getProvisioningExpiration') {
        return expiry.millisecondsSinceEpoch / 1000;
      }
      if (call.method == 'getExpiryReminderEnabled') return false;
      expect(call.method, 'setExpiryReminder');
      final enabled = call.arguments['enabled'] as bool;
      requests.add(enabled);
      return enabled;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(platform, null));
    final settings = AppSettings();
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
      home: SettingsScreen(settings: settings, renewalOnly: true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Renew on Mac'), findsOneWidget);
    expect(find.text('3 days before expiration'), findsOneWidget);
    final reminder = find.byType(SwitchListTile);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(reminder).value, isFalse);
    expect(requests, [true, false]);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('Settings ends with the data controls', (tester) async {
    await openSettings(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Delete all documents'), findsOneWidget);
    expect(find.text('Privacy'), findsNothing);
  });
}
