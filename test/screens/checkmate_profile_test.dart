import 'package:checkmate/screens/teacher_profile_hub.dart';
import 'package:checkmate/services/teacher_settings_api.dart';
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends TeacherSettingsApi {
  int writes = 0;
  int changes = 0;
  int requests = 0, resets = 0;
  bool signedOut = false;
  @override
  Future<void> requestCode() async { requests++; }
  @override
  Future<void> resetPassword(String code, String next) async {
    if (code != '01234567') throw const RecoveryError('Invalid code');
    resets++;
  }
  Map<String,String> record = {'name':'Alec Cruz','first':'Alec','last':'Cruz','middle':'',
    'sti_email':'alex@example.edu','email':'alex@example.test','department':'IT',
    'sti_branch':'STI College-Malolos','can_edit':'true'};
  @override
  Future<Map<String,String>> profile([Map<String,String>? values]) async {
    if (values != null) {
      writes++;
      expect(values.keys, unorderedEquals(['previous','first','middle','last']));
      record = {...record, 'name':'Alex Cruz', 'first':'Alex', 'can_edit':'false'};
    }
    return record;
  }
  @override
  Future<void> changePassword(String current, String next) async {
    changes++;
  }
}

void main() {
  late _Api api;
  late SettingsSession account;
  Future<void> open(WidgetTester t, {double width = 1280}) async {
    api = _Api();
    account = SettingsSession();
    await t.binding.setSurfaceSize(Size(width, 1000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(theme: CmTheme.light,
      home: TeacherProfileHub(name:'Teacher', onRecovered: () async { api.signedOut = true; }, api:api, session:account)));
    await t.pumpAndSettle();
  }
  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label).first;
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }
  testWidgets('Only confirmed corrections use the edit', (t) async {
    await open(t);
    expect(account.displayName.value, 'Alec Cruz');
    expect(find.text('STI College-Malolos'), findsOneWidget);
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
  testWidgets('Password mismatch is rejected and successful change clears fields', (t) async {
    await open(t);
    await tap(t, 'Security and login');
    await t.enterText(find.byKey(const ValueKey('Current password')), 'test-password-A');
    await t.enterText(find.byKey(const ValueKey('New password')), 'test-password-B');
    await tap(t, 'Change password');
    expect(api.changes, 0);
    await t.enterText(find.byKey(const ValueKey('Confirm new password')), 'test-password-B');
    await tap(t, 'Change password');
    expect(api.changes, 1);
    expect(t.widget<TextField>(find.byKey(const ValueKey('Current password'))).controller!.text, isEmpty);
  });
  testWidgets('Forgot password requires a code and signs out after a successful reset', (t) async {
    await open(t);
    await tap(t, 'Security and login');
    await tap(t, 'Forgot password?');
    expect(find.byKey(const ValueKey('Current password')), findsNothing);
    await tap(t, 'Send code to STI email');
    expect(api.requests, 1);
    await t.enterText(find.byKey(const ValueKey('New password')), 'test-password-C');
    await t.enterText(find.byKey(const ValueKey('Confirm new password')), 'test-password-C');
    await t.enterText(find.byKey(const ValueKey('Verification code')), '12345678');
    await tap(t, 'Reset password');
    expect(api.signedOut, isFalse);
    await t.enterText(find.byKey(const ValueKey('Verification code')), '01234567');
    await tap(t, 'Reset password');
    expect(api.resets, 1);
    expect(api.changes, 0);
    expect(api.signedOut, isTrue);
  });
  testWidgets('Drawer and appearance work at mobile width', (t) async {
    await open(t, width:375);
    await t.tap(find.byTooltip('Toggle settings menu'));
    await t.pumpAndSettle();
    await tap(t, 'Appearance');
    await tap(t, 'Dark');
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('Desktop help and about pages', (t) async {
    await open(t, width:900);
    await tap(t, 'About CheckMate');
    expect(find.text('CheckMate Teacher Portal'), findsOneWidget);
    expect(find.text('Session only'), findsNothing);
    await tap(t, 'Help & tutorials');
    await tap(t, 'Review results');
    expect(find.text('Open review queue'), findsOneWidget);
  });
}
