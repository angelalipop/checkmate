import 'package:checkmate/screens/forgot_password_screen.dart';
import 'package:checkmate/screens/login_screen.dart';
import 'package:checkmate/screens/teacher_profile_hub.dart';
import 'package:checkmate/services/teacher_settings_api.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends TeacherSettingsApi {
  int writes = 0;
  int requests = 0, resets = 0;
  @override
  Future<void> requestCode(String email) async {
    expect(email, 'alex.cruz@malolos.sti.edu.ph');
    requests++;
  }

  @override
  Future<void> resetPassword(String email, String code, String next) async {
    if (code != '01234567') throw const RecoveryError('Invalid code');
    resets++;
  }

  Map<String, String> record = {
    'name': 'Alec Cruz',
    'first': 'Alec',
    'last': 'Cruz',
    'middle': '',
    'sti_email': 'alex.cruz@malolos.sti.edu.ph',
    'email': 'alex.cruz@malolos.sti.edu.ph',
    'department': 'IT',
    'sti_branch': 'STI College-Malolos',
    'can_edit': 'true',
  };
  @override
  Future<Map<String, String>> profile([Map<String, String>? values]) async {
    if (values != null) {
      writes++;
      expect(
        values.keys,
        unorderedEquals(['previous', 'first', 'middle', 'last']),
      );
      record = {
        ...record,
        'name': 'Alex Cruz',
        'first': 'Alex',
        'can_edit': 'false',
      };
    }
    return record;
  }
}

void main() {
  late _Api api;
  late SettingsSession account;
  Future<void> open(WidgetTester t, {double width = 1280}) async {
    api = _Api();
    account = SettingsSession();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 1000);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: CmTheme.light,
        home: TeacherProfileHub(name: 'Teacher', api: api, session: account),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.pumpAndSettle();
    final f = find.text(label).first;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Test accounts show their login and correct recovery instructions',
    (t) async {
      api = _Api();
      api.record.addAll({
        'is_test_account': 'true',
        'sti_email': '',
        'email': 'binene.20260001@sti.checkmate.com',
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 1000);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          theme: CmTheme.light,
          home: TeacherProfileHub(
            name: 'Teacher',
            api: api,
            session: SettingsSession(),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Test account login'), findsOneWidget);
      expect(find.text('binene.20260001@sti.checkmate.com'), findsOneWidget);
      expect(find.text('STI Email'), findsNothing);
      expect(
        find.textContaining('Contact your administrator for help signing in.'),
        findsOneWidget,
      );
      expect(find.textContaining('Security and login'), findsNothing);
    },
  );
  testWidgets('Only confirmed corrections use the edit', (t) async {
    await open(t);
    expect(account.displayName.value, 'Alec Cruz');
    expect(find.text('STI College-Malolos'), findsOneWidget);
    expect(find.text('STI Email'), findsOneWidget);
    expect(find.text('CheckMate Email'), findsNothing);
    expect(find.text('alex.cruz@malolos.sti.edu.ph'), findsOneWidget);
    await tap(t, 'Edit once');
    await tap(t, 'Save changes');
    expect(api.writes, 0);
    await t.enterText(find.byKey(const ValueKey('First name')), 'Alex');
    await tap(t, 'Save changes');
    await tap(t, 'Go back');
    expect(api.writes, 0);
    await tap(t, 'Save changes');
    await tap(t, 'Confirm correction');
    expect(api.writes, 1);
    expect(account.displayName.value, 'Alex Cruz');
    expect(find.text('Edit once'), findsNothing);
  });
  testWidgets('Settings exclude password controls and search results', (
    t,
  ) async {
    await open(t);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('Security and login'), findsNothing);
    expect(find.text('Change password'), findsNothing);
    expect(find.byKey(const ValueKey('Current password')), findsNothing);
    expect(find.text('Forgot password?'), findsNothing);
    final search = find.widgetWithText(TextField, 'Search settings');
    await t.enterText(search, 'security');
    await t.pumpAndSettle();
    expect(find.text('No matching settings'), findsOneWidget);
    await t.enterText(search, 'general');
    await t.pumpAndSettle();
    await tap(t, 'General');
    expect(find.text('Academic defaults'), findsOneWidget);
  });
  testWidgets('Recovery stays available at teacher sign-in', (t) async {
    await t.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: CmTheme.light,
        home: const LoginScreen(),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Password requirements'), findsNothing);
    await tap(t, 'Forgot password?');
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
  });
  testWidgets('Recovery verifies the code then returns to sign in', (t) async {
    api = _Api();
    await t.pumpWidget(
      MaterialApp(
        theme: CmTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => ForgotPasswordScreen(api: api),
                ),
              ),
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tap(t, 'Start');
    await t.enterText(
      find.byKey(const ValueKey('STI email')),
      'alex.cruz@malolos.sti.edu.ph',
    );
    await tap(t, 'Send code');
    expect(api.requests, 1);
    await t.enterText(
      find.byKey(const ValueKey('New password')),
      'Teacher@Reset123',
    );
    await t.enterText(
      find.byKey(const ValueKey('Confirm new password')),
      'Teacher@Reset123',
    );
    await t.enterText(
      find.byKey(const ValueKey('Verification code')),
      '12345678',
    );
    await t.pump();
    await tap(t, 'Reset password');
    expect(api.resets, 0);
    expect(find.text('Invalid code'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('Verification code')),
      '01234567',
    );
    await t.pump();
    await tap(t, 'Reset password');
    expect(api.resets, 1);
    expect(find.text('Start'), findsOneWidget);
  });
  testWidgets('Drawer and appearance work at mobile width', (t) async {
    await open(t, width: 375);
    await t.tap(find.byTooltip('Toggle settings menu'));
    await t.pumpAndSettle();
    expect(find.text('Security and login'), findsNothing);
    expect(find.text('Change password'), findsNothing);
    await tap(t, 'Appearance');
    await tap(t, 'Dark');
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Desktop help and about pages', (t) async {
    await open(t, width: 900);
    await tap(t, 'About CheckMate');
    expect(find.text('CheckMate Teacher Portal'), findsOneWidget);
    expect(find.text('Session only'), findsNothing);
    await tap(t, 'Help & tutorials');
    await tap(t, 'Review results');
    expect(find.text('Open review queue'), findsOneWidget);
  });
}
