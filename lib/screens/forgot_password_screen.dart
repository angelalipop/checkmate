import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/teacher_settings_api.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    this.api = const TeacherSettingsApi(),
  });
  final TeacherSettingsApi api;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final email = TextEditingController();
  final code = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool sent = false, busy = false;
  String? error;

  @override
  void dispose() {
    for (final c in [email, code, password, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit({required bool send}) async {
    if (busy) return;
    final address = email.text.trim();
    final next = password.text;
    FocusScope.of(context).unfocus();
    if (!RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(address)) {
      setState(() => error = 'Enter your registered STI email.');
      return;
    }
    if (!send &&
        (code.text.length != 8 ||
            next.trim().length < 8 ||
            next.length > 128 ||
            confirm.text != next)) {
      setState(
        () => error = 'Enter the eight-digit code and matching passwords of 8 to 128 characters.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (send) {
        await widget.api.requestCode(address);
        if (!mounted) return;
        setState(() {
          sent = true;
          code.clear();
          busy = false;
        });
      } else {
        await widget.api.resetPassword(address, code.text, next);
        if (mounted) Navigator.of(context).pop(true);
      }
    } on RecoveryError catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Could not confirm your request. Check your connection and try again.';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = CmTheme.primaryInk(context);
    final muted = CmTheme.mutedInk(context);
    Widget field(String label, TextEditingController c, {bool secret = false}) {
      final pin = c == code;
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextField(
          key: ValueKey(label),
          controller: c,
          enabled: !busy,
          readOnly: c == email && sent,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: pin
              ? 8
              : secret
              ? 128
              : 254,
          keyboardType: pin
              ? TextInputType.number
              : secret
              ? TextInputType.visiblePassword
              : TextInputType.emailAddress,
          inputFormatters: pin
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          autofillHints: [
            pin
                ? AutofillHints.oneTimeCode
                : secret
                ? AutofillHints.newPassword
                : AutofillHints.email,
          ],
          style: TextStyle(color: ink),
          decoration: InputDecoration(
            counterText: '',
            labelText: label,
            labelStyle: TextStyle(color: muted),
            filled: true,
            fillColor: CmTheme.fieldFill(context),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(CmTheme.radiusField),
              borderSide: BorderSide(color: CmTheme.brandStroke(context)),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: CmTheme.pageBackground(context),
      appBar: AppBar(title: const Text('Forgot password?')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: CmTheme.cardSurface(context),
                border: Border.all(color: CmTheme.hairline(context)),
                borderRadius: BorderRadius.circular(CmTheme.radiusCard),
                boxShadow: CmTheme.cardShadowFor(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    sent
                        ? 'Reset your password'
                        : 'Recover your teacher account',
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    sent
                        ? 'If your account is eligible, check your STI inbox for an eight-digit code. Use the newest code within 10 minutes. Wait one minute before resending.'
                        : 'Enter the STI email registered by your administrator. If you cannot access it, contact your administrator.',
                    style: TextStyle(color: muted),
                  ),
                  field('STI email', email),
                  if (sent) ...[
                    field('Verification code', code),
                    field('New password', password, secret: true),
                    field('Confirm new password', confirm, secret: true),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(error!, style: TextStyle(color: ink)),
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    style: CmTheme.primaryButtonStyle,
                    onPressed: busy ? null : () => submit(send: !sent),
                    child: Text(
                      busy
                          ? 'Please wait…'
                          : sent
                          ? 'Reset password'
                          : 'Send code',
                    ),
                  ),
                  if (sent)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: busy ? null : () => submit(send: true),
                          child: Text(
                            'Resend code',
                            style: TextStyle(color: ink),
                          ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  sent = false;
                                  error = null;
                                  code.clear();
                                  password.clear();
                                  confirm.clear();
                                }),
                          child: Text(
                            'Change email',
                            style: TextStyle(color: ink),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
