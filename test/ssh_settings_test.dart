import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:notdev_vpn/models/settings.dart';
import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/ssh_settings_page.dart';

void main() {
  test('SSH settings round-trip through the profile model', () {
    const ssh = SshSettings(
      host: 'ssh.example.com',
      port: 2222,
      user: 'vpn-user',
      password: 'secret',
      privateKey: 'private-key',
      passphrase: 'key-passphrase',
      keepAliveInterval: 20,
      tcpKeepAliveInterval: 30,
    );

    final profile = Profile.fromJson({'ssh': ssh.toJson()});

    expect(profile.ssh.isConfigured, isTrue);
    expect(profile.ssh.host, 'ssh.example.com');
    expect(profile.ssh.port, 2222);
    expect(profile.ssh.user, 'vpn-user');
    expect(profile.ssh.password, 'secret');
    expect(profile.ssh.privateKey, 'private-key');
    expect(profile.ssh.passphrase, 'key-passphrase');
    expect(profile.ssh.keepAliveInterval, 20);
    expect(profile.ssh.tcpKeepAliveInterval, 30);
  });

  test('SSH credentials are excluded from exported profiles', () {
    final profile = Profile.fromJson({
      'ssh': {
        'host': 'ssh.example.com',
        'port': 22,
        'user': 'vpn-user',
        'password': 'secret',
      },
    });

    expect(profile.toExportJson().containsKey('ssh'), isFalse);

    // The existing local profile supplies private data to the imported profile.
    final imported = profile.keepingPrivate(Profile.fromJson({}));
    expect(imported.ssh.host, 'ssh.example.com');
    expect(imported.ssh.password, 'secret');
  });

  test('SSH is not configured without a password or private key', () {
    expect(
      const SshSettings(host: 'ssh.example.com', user: 'vpn-user').isConfigured,
      isFalse,
    );
  });
  test('named SSH profiles preserve independent settings and selection', () {
    final device = DeviceSettings.fromJson({
      'sshProfiles': [
        {
          'id': 'home',
          'name': 'Home',
          'settings': {
            'host': 'home.example.com',
            'port': 22,
            'user': 'home-user',
            'password': 'home-secret',
          },
        },
        {
          'id': 'work',
          'name': 'Work',
          'settings': {
            'host': 'work.example.com',
            'port': 2222,
            'user': 'work-user',
            'privateKey': 'work-private-key',
          },
        },
      ],
      'sshSelectedProfileId': 'work',
    });

    expect(device.sshProfiles, hasLength(2));
    expect(device.sshSelectedProfileId, 'work');
    expect(device.sshProfiles[0].settings.host, 'home.example.com');
    expect(device.sshProfiles[0].settings.password, 'home-secret');
    expect(device.sshProfiles[1].settings.host, 'work.example.com');
    expect(device.sshProfiles[1].settings.port, 2222);
    expect(device.sshProfiles[1].settings.privateKey, 'work-private-key');

    final restored = DeviceSettings.fromJson(device.toSparseJson());
    expect(restored.sshSelectedProfileId, 'work');
    expect(restored.sshProfiles.map((p) => p.name), ['Home', 'Work']);
    expect(restored.sshProfiles[0].settings.password, 'home-secret');
    expect(restored.sshProfiles[1].settings.privateKey, 'work-private-key');
  });

  testWidgets('SSH profile picker adds profiles and switches independent settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('bpb/state'),
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('bpb/state'),
        null,
      ),
    );
    final state = AppState(
      executablePathForTesting: r'C:\NotDev\test\NotDev-VPN.exe',
    );
    await state.init(startLanTimer: false);
    const home = SshSettings(
      host: 'home.example.com',
      user: 'home-user',
      password: 'home-secret',
    );
    const work = SshSettings(
      host: 'work.example.com',
      port: 2222,
      user: 'work-user',
      privateKey: 'work-key',
    );
    state.write('device.sshProfiles', [
      const SshProfile(id: 'home', name: 'Home', settings: home).toJson(),
      const SshProfile(id: 'work', name: 'Work', settings: work).toJson(),
    ]);
    state.write('device.sshSelectedProfileId', 'home');
    state.write('ssh', home.toJson());
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(
          home: Scaffold(body: SshSettingsPage(embedded: true)),
        ),
      ),
    );
    // Dropdown label plus the editable profile-name field.
    expect(find.text('Home'), findsNWidgets(2));
    expect(find.text('Add Profile'), findsOneWidget);

    await tester.tap(find.text('Add Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Add SSH profile'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Travel',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();

    expect(state.device.sshProfiles.map((profile) => profile.name), [
      'Home',
      'Work',
      'Travel',
    ]);
    expect(state.device.sshSelectedProfileId, startsWith('ssh-'));
    expect(find.text('Travel'), findsNWidgets(2));

    await tester.tap(find.text('Travel').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work').last);
    await tester.pumpAndSettle();

    expect(state.device.sshSelectedProfileId, 'work');
    expect(state.profile.ssh.host, 'work.example.com');
    expect(state.profile.ssh.port, 2222);

    final hostField = find.byKey(const ValueKey('ssh-host'));
    await tester.enterText(hostField, 'work-updated.example.com');
    // Renaming in the profile-name field persists on Save.
    await tester.enterText(
      find.byKey(const ValueKey('ssh-profile-name')),
      'Office',
    );
    await tester.pump();
    final saveButton = find.byKey(const ValueKey('ssh-save'));
    await tester.ensureVisible(saveButton);
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    final profiles = state.device.sshProfiles;
    expect(
      profiles.firstWhere((profile) => profile.id == 'home').settings.host,
      'home.example.com',
    );
    expect(
      profiles.firstWhere((profile) => profile.id == 'work').settings.host,
      'work-updated.example.com',
    );
    expect(
      profiles.firstWhere((profile) => profile.id == 'work').name,
      'Office',
    );

    // Saving shows a toast with a 10-second hide timer; advance fake time
    // so the test leaves no pending timer behind.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('malformed SSH profiles are ignored without corrupting other profiles', () {
    final device = DeviceSettings.fromJson({
      'sshProfiles': [
        {'id': 'missing-name', 'settings': {'host': 'ignored.example.com'}},
        {
          'id': 'valid',
          'name': 'Valid',
          'settings': {'host': 'valid.example.com'},
        },
      ],
      'sshSelectedProfileId': 'valid',
    });

    expect(device.sshProfiles, hasLength(1));
    expect(device.sshProfiles.single.name, 'Valid');
    expect(device.sshSelectedProfileId, 'valid');
    expect(
      DeviceSettings.fromJson({'sshProfiles': 'not-a-list'}).sshProfiles,
      isEmpty,
    );
  });

}
