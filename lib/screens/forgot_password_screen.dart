import 'dart:convert';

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
            !validPassword ||
            next.length > 128 ||
            confirm.text != next)) {
      setState(
        () => error = 'Check the verification code and password requirements.',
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

  bool reveal = false, repeatVisible = false;
  Map<String, bool> get rules {
    final v = password.text;
    return {
      '8 to 128 characters': v.trim().length >= 8 && v.length <= 128,
      'At least 1 uppercase letter': RegExp('[A-Z]').hasMatch(v),
      'At least 1 lowercase letter': RegExp('[a-z]').hasMatch(v),
      'At least 1 digit': RegExp('[0-9]').hasMatch(v),
      r'At least 1 special character (!@#$%^&*())': RegExp(r'[!@#$%^&*()]')
          .hasMatch(v),
    };
  }

  bool get validPassword => rules.values.every((ok) => ok);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const navy = Color(0xff111c33), pale = Color(0xfff8fafc);
    final bg = dark ? const Color(0xff0b1120) : pale;
    final surface = dark ? const Color(0xff111a2e) : Colors.white;
    final ink = dark ? pale : navy;
    final muted = dark ? const Color(0xff94a3b8) : const Color(0xff52647c);
    final line = dark ? const Color(0xff334155) : const Color(0xffe2e8f0);
    final green = dark ? const Color(0xff6ee7b7) : const Color(0xff047857);
    final bad = dark ? const Color(0xfffca5a5) : const Color(0xffb91c1c);
    final match = confirm.text.isNotEmpty && confirm.text == password.text;
    final ready =
        !busy && (!sent || (match && validPassword && code.text.length == 8));
    final theme = ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      colorSchemeSeed: navy,
    );
    Widget gap(double h) => SizedBox(height: h);
    Widget field(String label, TextEditingController c) {
      final pin = c == code, secret = c == password || c == confirm;
      final visible = c == password ? reveal : repeatVisible;
      final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: line),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          gap(18),
          Text(
            '$label *',
            style: TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          gap(8),
          TextField(
            controller: c,
            enabled: !busy,
            readOnly: c == email && sent,
            obscureText: secret && !visible,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: pin
                ? TextInputType.number
                : secret
                ? TextInputType.visiblePassword
                : TextInputType.emailAddress,
            inputFormatters: pin
                ? [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ]
                : null,
            autofillHints: [
              pin
                  ? AutofillHints.oneTimeCode
                  : secret
                  ? AutofillHints.newPassword
                  : AutofillHints.email,
            ],
            textInputAction: c == confirm || !sent
                ? TextInputAction.done
                : TextInputAction.next,
            onSubmitted: (_) {
              if (ready && (c == confirm || !sent)) submit(send: !sent);
            },
            onChanged: (_) => setState(() => error = null),
            style: TextStyle(color: ink, fontSize: 15),
            decoration: InputDecoration(
              hintText: label,
              hintStyle: TextStyle(color: muted, fontSize: 14),
              contentPadding: const EdgeInsets.all(14),
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: muted, width: 2),
              ),
              suffixIcon: secret
                  ? TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              if (c == password) {
                                reveal = !reveal;
                              } else {
                                repeatVisible = !repeatVisible;
                              }
                            }),
                      child: Text(
                        visible ? 'Hide' : 'Show',
                        style: TextStyle(color: muted),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      );
    }

    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1600),
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        BackButton(color: ink),
                        Flexible(
                          child: Image.memory(
                            _checkMateWordmark,
                            cacheWidth: 468,
                            filterQuality: FilterQuality.low,
                            errorBuilder: (context, error, stack) => Text(
                              'CheckMate',
                              style: TextStyle(
                                color: ink,
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            width: 156,
                            height: 52,
                            fit: BoxFit.contain,
                            alignment: Alignment.centerLeft,
                            semanticLabel: 'CheckMate',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: line),
                  Center(
                    child: Container(
                      width: 428,
                      margin: const EdgeInsets.fromLTRB(16, 36, 16, 16),
                      padding: EdgeInsets.all(
                        MediaQuery.sizeOf(context).width < 420 ? 18 : 30,
                      ),
                      decoration: BoxDecoration(
                        color: surface,
                        border: Border.all(color: line),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0a0f172a),
                            blurRadius: 40,
                            offset: Offset(0, 12),
                          ),
                        ],
                      ),
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: navy,
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Icon(
                                  sent
                                      ? Icons.lock_outline
                                      : Icons.mark_email_unread_outlined,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            gap(18),
                            Text(
                              sent ? 'Reset your password' : 'Forgot password?',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                letterSpacing: -.8,
                                color: ink,
                              ),
                            ),
                            gap(8),
                            Text(
                              sent
                                  ? 'If eligible, use the newest eight-digit code sent to your STI inbox within 10 minutes. Wait one minute before resending.'
                                  : 'Enter your registered STI email to receive a verification code. If you cannot access it, contact your administrator.',
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.55,
                                color: muted,
                              ),
                            ),
                            field('STI email', email),
                            if (sent) ...[
                              field('Verification code', code),
                              field('New password', password),
                              gap(12),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: bg,
                                  border: Border.all(color: line),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Password requirements',
                                      style: TextStyle(
                                        color: ink,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    for (final rule in rules.entries)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 9),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(
                                              rule.value
                                                  ? Icons.check_circle
                                                  : Icons
                                                        .radio_button_unchecked,
                                              color: rule.value ? green : muted,
                                              size: 17,
                                              semanticLabel: rule.value
                                                  ? 'Met'
                                                  : 'Required',
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                rule.key,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: rule.value
                                                      ? green
                                                      : muted,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              field('Confirm password', confirm),
                              gap(8),
                              Text(
                                confirm.text.isEmpty
                                    ? 'Both passwords must match.'
                                    : match
                                    ? '✓ Passwords match.'
                                    : 'Passwords do not match.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: confirm.text.isEmpty
                                      ? muted
                                      : match
                                      ? green
                                      : bad,
                                ),
                              ),
                            ],
                            if (error != null) ...[
                              gap(12),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  error!,
                                  style: TextStyle(color: bad),
                                ),
                              ),
                            ],
                            gap(24),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: surface,
                                disabledBackgroundColor: line,
                                disabledForegroundColor: muted,
                                minimumSize: const Size(0, 48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              onPressed: ready
                                  ? () => submit(send: !sent)
                                  : null,
                              child: Text(
                                busy
                                    ? 'Please wait…'
                                    : sent
                                    ? 'Reset password'
                                    : 'Send code',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (sent)
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                children: [
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => submit(send: true),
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
                                            reveal = repeatVisible = false;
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
                  Text(
                    'CheckMate · Account recovery',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  gap(32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Original transparent_logo1.webp, decoded once and shared across rebuilds.
// This screen needs no separate asset registration.
final _checkMateWordmark = base64Decode(
  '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'
  'VevwLO38QZ87H752H4C4sJqNHmMh+00oHwpQPhSgfClA+FKB8KUD4UoHwpQPhSgfClA+FKB8KUD4UoHwpQPhSge1eWyC0xUHCQLp'
  '8NjuIT8IfqTJQSStohurplj986LQ5fCeMoUamEoHwpLh9u5tHfMCmlA+FKB8KUD4UoHwpQPhSgfClA+FKB8KUD4UoHwpQPhSgfCl'
  'A+FKB8KUD4UGGohbf20qkVASjZ/yuaSh7LmjYowPusuB8Gj7eJz7lDbF++dhw6jaoXZCordVI1wdWsISG2L987H752P3zsfvnY/f'
  'Ox++dj987H752P3zsfvnY/fOx++dj987E43ouFKFFmVYOjm0/VpdfLd4WY41rM+dPAsqA/XdNawlA+FJcHZtxSQtIznRskwwpYro'
  'ZDbF++dj987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987H6ix6j3YXeWxvop2we2HIpgN+JewRYC4jsDuT+xKIZ1'
  'hzJM4UoHwaC/qIsxZqA8+dj987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987H752P3zsekyHeSnPzQHmTUFwwga1'
  '+zR7V2Vh+tz+OtYshWrxFROxfvnR0Bo7FqrNoEGCAPTZiqe4dWsISG2L987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++'
  'dj987H750XOYtsu/ay8efu3xm0QpevJHZw6unQ0YGby3QyCCSY3987H7zsf38ETaODrA+RNj0zBO6VawhIbYv3zsfvnY/fOx++dj'
  '987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/XhodYRtaDVQPKbqYohvjYVKjwwlzDm+C1ISp49qsUJT8reI89msHVXubbQTt4'
  'wsP3M4UoHwpQPhSgfClA+FKB8KUD4UoHwpQPhSgfClA+FKB8KUD4UoHwpQPhSgfClA9yK3xT/JYgJiaDJgInKg+SzNjohGgt9l3A'
  'GLEZhLolNY69YPv/3lw+/G807DUJC+vV8jnXS1WsISG2L987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987H752P3'
  'zsTjVhWIVvgGcCDT+QalYAUDshrldXh2Z188rfkRzdkN5HdGUsZqB7VawhIbYv3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj'
  '987H752P3zsfvnY/fOx7lzfI1jLMzivM2KXMmvmOEQAR2m/QgUXCzjX94oedqtYQkNsX752P3zsfvnY/fOx++dj987H752P3zsfv'
  'nY/fOx++dj987H752P3zsfvnY/fOx+uuI7JNGPfJOsM2tGW8QyPLATp7J189pN8q1hCQ2xfvnY/fOx++dj987H752P3zsfvnY/fO'
  'x++dj987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987H752P3zsfvnY/fOx++dj987'
  'H752P3y0AAD+p2UKcMyboEMSgoxo7QGsD5amlFBdwW39fakfy6NX38kiBXsZtnWqETRt46GKBBSMzsky0M9F1KULQ5zbuFZaWUg4'
  'neCuQeVbDKTa8sp8yM0HLgkI4BOfk6trYGkWh/8tWR4wX54dX6zNf3IrL7YfFhO/8Ubfq8v8079Aj11eyZVUIvIhlZZ1fX8U+zZI'
  'IftQlgKnZ/oFV4D1tODiBfVM7vr5yd1FaYzE/emNRK/Z9ON+AKNF4FSz94eO4tpS3HN/Lfhy7k+XdLfibGDBkvRGHicTORJlnwzl'
  'WL40n8SZ0h6AZ302Vx5UT80FxmuJ/lIFMAKNmRWyv3xWX7y6DgNY5klFTbllF/e4jJZv6NAd2wPJlxTQAIy4r4gJaMjD+cq8/vb+'
  'FRPvaDNF37wp+gkeFc7YbtKfQIAAAAAANvwwrYVdYQZV0w2qgSQaZsT9/gGnrA+wlzx9ciuqsDNAAAUzqnrTcv3X1UbDTHLHAg1+'
  'oys5kfKl/GCIAnBDzxc/NMof4g1uM5nwT9QbvwGgMmP7TKJelxIc5Au5pc6x431AAfA5YWu70D/gutl8ICy+12sj45vzuUEcEOVu'
  '+W1vb2me+z6PlSAMrylRFXJVkyHCeoum4m1k810VhYq9z/FKudrYMKna/ZBt9P3GXXCtelbBofLoAAAAABkiG9kMm9nECDGh4MKN'
  'TO7L6AbzWaNBU2iPCWNkzwtBcJJNg0X6hSIVaw40A1I2wY657I7JxbG+z0uORtvlFYq2GmT/52n9coQgiBHrmq5RBgNwCch0IVG+'
  'BEYDFmj8NueZzt3+OSDnfJdyhjAud4AlG+uxyoAXcf4Pe9jt3MEFVYTQLLTSD0tQEawLwtXAemRc2uAdpF7a+R764F3dtDtVRvYu'
  'ydQc4VAAVDd6gB6zYX7SE/xqMSwGjOfqIkiRkeUngR4RDVTYHY0JFwKRf5lJI4lpFONv4r7yfVByxetnreqxtmrVKOj/Fx09G4SQ'
  'j41h3fcQg8GM9cpNMfcI6CSGD8/gYj1sa3B/H2gcHZaoiF9BRDq+pjGlZBQIvkDXE5fW4N9+2nel7uMoD4/SIHxgehTopc7wvq1o'
  'US65cfd211CHnOsoFs/ywan0fExe+MUknvmf2oHfiv5Jek4KwYt4NyczLT98Yt5KU04uUm4x1wk88SEyTUDfEvE86HbzGWrurqKo'
  'QSFvVn4NQU3ZZ2YI2V8GBN/Mfj99H/pM03YsZcyYpng/xrBAQ9rCTig03EmNJWKFs2Gmt+XueFcnP7bDMd/G0CCiwVAXg3gcgX7/'
  'TBKL1xQDldE5z13lBRb5vxwfnZL+1u79G7/FP8JcP3YYBWnoYAAAAAEkgSDxGhVO1d790JUOIXcO5UfYqCCdw2ByxwIdXCD1QfP0'
  'TtV5X1lfYKzK+Jok0ndppHyLqXevD/3lVGPNuamPowsCrrnigeyoEP1OjAQyr65b5j0lAwdD9VLY1xx0OUzCfQ1VNDIAGtUZNjrf'
  'lc+jyD3UQVzB1RvB+Yf8hoDMlWD0tI0UOzmHmqrt0CuS0kRurIfWkBy8MW2PEIqR6pEmwbtWfuVHGctUDeGw7BoB4R2CDesEtCzI'
  'PyFqApJvCRC1LAAAAWtInOxd/4kkYADixqx+/0Unhgl8rnfIDUpbHwnoOV5a8TC+9CW0zO0VYk2qKTtrEpD4MY6SU6aM8S4vpAAv'
  '+E7vdn71/MmgsGIhXqyA+QYKiWtCgFTS+4bN9Z763n2D4Ku6iyMJMWAHZRZwX0m9xfjciT0gmyxgPRLojLvtTZnOG1ofH3fQ4+8+'
  'wowypNjA9jHsXSPPUKH1XhRAuZr+HJWK+wAAAAAAsQnUwAEXR6HAC0Z30TjcN8ZjidwOt1rrQdTbtJa9gxyVAeYx8kRnI+7XETYY'
  'bsagScxEiEqEjQSMP3Gq7L0aUCcPsLS9D89WZOz6F3dIcIzSv7tQeKGS0nQR9Z9EHsBy9Yo7MkvmKffhMqQTGw32noLJGLSpeaN/'
  '7GA9+gCxFtb7UmFO39qMMEFoepb27FGXyCQeMLXQh1VaVb6SJEAgWdbqAxgAKuzSImXu5xJS6SqpqsdtI5j2H3ckgnhhiqVdnZg6'
  'FuM+TU6a0l/B65X7UmP2qhWU+wft/qDYl5GvIOp+OnNXQKArKYq6rf1BDvJ2EPEqowilx5feP3eGUnO96XWsxWHbaxP6/FWRTjs/'
  '9Fe4tO5/sN76N3KWSXWMDXaZB1AoqJXKqZVggL7/3XIJXAodUAAAAAB0YmqcjFlkTzAdp/kBYt4s991GG10WeEke5peClB044bap'
  'DnaXBw/0N2ZP48C3iA6VZO65qv0BgD1U7fgfE2FoQm1LJBquZpKhtRNQiw0EWvSkRws+3GcPpc75nW2gUf2zexyyQKFbIJMf46WB'
  'o+rZahkmlPalqxZolQ99QavLlZBsVv82ZA9FAtWpxQBQALHyobNaorhr7rLOcnb7IVgDmkpVWvbi8bsCLdV+7L9eEPjHOQ2hogAV'
  '4t5MRhL6o98YffN7N2LfA5jz1sknGxkEF9hp2m7imvRzQFY/S6zkjSVH+rA17zmWPfJpWBO7FCBMmreE7YqfBSHKhdzDLbmAftw9'
  'mzic1hhb0+uyYBAhwAAAAATRmfW4Ql/AzE/A+A0VkgNXNWqroopH7pSAFn+okJwctqF8zWac4SaRylc6cJDCONZTz2hvPg2P0pOi'
  'MHz4ZhcilgSJOlMwvj9+n1zjsVgH1iKcsADV1GN+62M1bPf+5rQkDpVYlK43YXp57xoV6aVb9XogpjP5Ab0sD4/jvx0CpbRoD+W/'
  'yXngG9/sT3X7wdNUPTFI247vs3uzwfkdqdhqXy//QH56sDCmH1KCKVGxQkwnUxzTydRaJnCdIVMS577/iEyBrNsL5LDjbcsJ+E39'
  'EmhRZNm3p+e8p/nvLl40lDuyoUaKg++SIu9ejXk0l1ewFiqqNPEuIMozlM4C3y92hovW02TK/K4qNSQRpYFYIfUILZbp2P/JbvNt'
  '6JtpEtxJaLxFt2kwGdsOW1zRV+p8tdoYXb+71qLxvcUBt1DkLDggySU+jo7WGPHmdhfrP5JgBYPQne4++RLmTidn8puO7TrvFASU'
  '/bh7NqY/3MJMFxsIqXIWygCTWGFvT67JgECHAAAAACFSu7FrUxw5qwE45T0MsLGVda11oOpt2kte+XSuHHk/awpQHTgSPu3ddJTH'
  'HibF17/rODgUiuWkAbO1SmlpMZXXY5h9G3AF5dcnz8gIxUqFETbUxFa+RomTd+uH1a6lT2O7MOtbmFhpGbY4cv7GhQc9eI7dQZmx'
  'RaRw/KEYt8Fih9R3m/nnKYFkk1eX5cYUTaKKH43yigctuEsHKs2GEkM+yU5gF++Sp+grHOzm7Ig0AwDfM6pXrDFRsd52G1yyttNB'
  '5eiyt/TiCCVsQCmCowif14zczddRVtx4CkcCwqSTVOO/PEbOriobBjEZHbtgAGdrDBN7AG/lqEVgu70hwttcFc7DFpdfXBB+WZ1g'
  'LOhcxTx6jQ7zPL7RTY3WTJ9Y7vse7Camc3Ju/AL/YtVogJUalQGNQYrdPI8hlUTCkdBDWqT4X1goOoZMyyUis+COfm5EiofTWFsH'
  'LtxVpTYrRLm/EMxbs72sgP9IARYjxasAc1G6IKl0nbECVNw5oRfadsglOeY+obYk5HCWpG+4cUU7XZL9WWl+t/Fy2K5xSvQ4s0bi'
  '6uoMXiqEPtrkX49XEe+G8GfQPWGmfjkMdCKQAQbY4K5bTWTjDW95D/lmHhYsJaqrkNBtegtNWLaiMx3x4w1RLxN5VXeLc/xS09/J'
  'yhs4RcxNaR54AAAAAF6sVircAFgjis/xkADPpd0GBTsYh4MI50q6UeLX+lVhYou8s6yALzENLDPpneQNJmlz0En08SVHOFk8HxsR'
  'lxR+bfHAHGuTTUVfx1q6c7fXjW7XYS1aOWBnoW5s2AaAm6hZulQuCSJZyqPAUStATHb6T9mr/pBJqKqtjn8a4gXNVo4gdQkRvkLP'
  'yP+pBfMvBPxCN8bEmdnOEZMXfFowJbqbLcegWagHFtDkK1KFAmWR0sCufP1Cp5DPOM+W11KLYd2//ZADZswjMi5PNtAme/FgPCht'
  'I2klGz1ivpnFyPqAO9JCHjRgNvNbTUFqUNnwYL8UsVrWx0QZ9APS2ivqBblBC+R7BAXTSTII6bq/BcU5t4Z4bFa0AdaxUt92djr4'
  'QyQSpCigZLofV4/AwQxA9r7z12Eh6SS5+JM48Sbn+sovS0J2y76s8Jeo+2CEDk5xJVVHZW5A58xy8DDh0hWh3q9Dz5g1k6dfqZgz'
  'CBkVK6GYR8GsTPbJX+rirRoBBvxjudWW4ZYAWuPY/NwKlPJ2brxxYJtw5Wm73AmmDuW/F9TyAVvXOn68yvYCF0mh77mr2kX37r5i'
  'PaqHKayz86y6JUqTD+BRASqAwI9TRwXNBy/iU4LVrhIQgypuIMewX+d78Of+LI/FpxRtR9M0xhI2dSW17NLkY9hhgAAAAAKk1PUQ'
  '+gDvKaBcCZphZQgzwvcmk013s/4KTMlhL0noMTDbtRwjHv415Xh5VRHNtgt4YgyMZYNDSQZCe/E5YpbbPR69KkSLsNBei89YrY7y'
  'XKXi3aHEUQzWFRN08L1rlBJ6V2e1FRBWpLMB2RmCdUcgeDhe6iqqGIeLPmzL4Z+2341nXXlaWGiwfVqJ3ZYAAAMRqs3MhHh/IWRE'
  'ELL/Y63owix9NjPED9sIwQvUx5PSseM7KMlFFbsRALMpi3cHgtipUEtdT5JtaGffso2FcFYOGhrnGidALoHI6gUsZijXTl8Uw+iY'
  'GEm8E9Ngx+gF7HyQlX1bkIHTTqKIIGu4wY5lYUbvWb+Ja6ECsgSoqiUUqfzy6JIvXNrg0ro26SzDrQa8AzXmErOHUigdTvSVY/6o'
  'LgAAAAArPMXSxGXujJf9AiEDEyl0w7oMBVd69xH1MV+WKNuOu1OwUdyNNhbX0A6yE60zeeu1RxWkRVGH7Z3KZbfppgE/uQk5Ls58'
  'SvOX7hFsQKDT/KCblbjRQPz3NIolPtwc+oUzGMIFzRXWB+uwk43J3wLFSagA4HkwGPGlyURocsTesRReCjsaNP3/YOlPfWRMw+zg'
  'HN3NBD0Ht8JErKtby9jC2jnZo1eV1QIL0giY/qUdWORVPpaVgGkfmprCBbiIWvaytRpjiPDL4y078KvZAw0KiZpq9N7ASb4AD4GN'
  'qIPD7fMrXsqp1Y1E4B5IL0m7LexU0SvnUZ1HHqF2AAAAAAwRWoTPw016+CkbbV62RMmXRgXjqGkREK7B+yFBPuGs0YwEZrVQ7sBv'
  'LobNSMSOoC3svIEsBbw3cWs5tSrSjFkn/E0HJWuOtJ7d0LYVy80PcPB9Xbim9ctsUC2Vn3MsC0NQJ52cZeR0apIqh0R7se6kNP/m'
  'Xh8g3+wQSZ3vb1H70aYxCdlaxfs+RyjJ6CkePTpU5KO/D1+VL5Thfg8lYFAetWA7TlAp7VUkrbAOpfEIVp3e0EJIrM0A826IYgur'
  'w1fpAEi1SH9Yvo3v+CyaRLH4AVQ4r4b3NB7dRz0jS47AHrwPnoC0BZ6gClFx1p99BSvDtxIGRCNLqxpM4rTNmKQRlddZlMVcA0El'
  'o6yoCTF9mNAxFGQyKh7JjmhY4cLGYQbmyMQn1+jixuUCRRaoAap1Vbno4Aeh450N5SauhfVfNpfkuWsXK1Gx+ppONtUkaPFifHP3'
  '9rMHz+NIEvm7jyv7JMpY48+n68me77mEETbBK61qBODwAAAAEM+LKtLuY0ayKYzpCrS0nXL5TUp1JqzAY+cyvFR7NPPvMFmcoIIb'
  'YHowisg+jGL3ahqD4395I3QuWlJbrCYraTgy8k+QBxiqFtKs5CDlwxbMslN1dO5cMhDNhjPLh+aVJsO5Jnr0DnTPuLnAUxwANUUJ'
  '/KsdwO54an90YNSYRBUyZx4hzPkcmncjagwFsTcECNhZ9G1FwZfaVUariUR/TlU8AY2juQWMDtdptjNtXTlkNfbZvyOXrQTCj92Q'
  'pMVZ6vH0LQZnZo1hYYcxPObdPOcg1fw7oQuNQAAAAAgIvaAMvTqB+8LbUJlqZnuaVeEaS9x2ADbAizT7WIKljHl9MfTK8+85GyXA'
  'cVGda7IEm5cLW+7aDZ52kJeBU8M9mPDACMi8VyRN7fwdnTLieqYDA/G1eVAer1xZmTG6utWNSpQWWxnCC0wkoxxmw6M54aDVRxG2'
  'ubv4loEUghWZJSKI+229w8KPNaZIC29ZHTIuaiOzVP7kJMFtDe1CJMObACMPm5ARh8fH9D5uQEYVS/JArEi8vbU6qRrIdRhoIe1Z'
  'QbKjhgsGhmyafdbvOokmXoW8Sp0XAG66WeezKgnJ5kiiwepKE9Mf7HMY7h9/4kihXiziVSNwepwKorZ/jw13dtEcDkRbGUwDgwCC'
  'pHIHNblgIOKFv7O5GQfBnTBhsgWBWUFWlZLYh1rw0mhiD91uoXc1iDlDJWcAAAABHu4p5cjgBQZL019h+AGFTMjI3akiBXCw61M/'
  'BbsyMkwZMuulT+ybbIklIdT0djLeHR20QWj1NmyYGNDo+/MMbJqAsYjM0fxD4LfKYwQ2nODB8Kg43HJo/61In6ufQPKHLEQd7821'
  'R80JA5gF5TTX5SWOgJHZOi47n9kFa4IAfr6AyeXefQ1JcQZlPRqp9Rv6kbGwTxzhXKqWFmupEcQFpN4Hyk99DU8s2YV+f78tr0bs'
  'EAbbjL2r3EEofvHC52ESX2HMmRI7HK9eSbMGuBA1CzASJGeAr+kwPJPC+hW7404Kszn30/2vNaXc5p5OQCKmbBqvytFC3zxsLPMO'
  '0j7lyrqpG8mzncocn6WpzlX0ubGIGurToBXexD1I+l+WTfTuHDgI+Z6MwFwAy2Ay9SX4TsV12jCA3yW9lwmdI/udRJ/0LCW4WrIS'
  'oYMQDYrp38GAFUXbe/GuQGzq80PdRHi3iAkjTvIwgeMAAAAAeGyXdnzMSJzjqm2//nzkB9sR6dhjdYYSimjnOkLjtq3nP7Iopnsw'
  'KzU11EAbe1YZMuj2iKtPld9hOhMJVG0p4pSWy1KLOjZvc0KfqURsOxE/dSY1bGUmirc6YwTONF2HJssZTuDane2lLnTb9EqXtUOG'
  '1o1JiMCzH871MfEHsBC7DIM9sH6gBDT8TfagD9+3NVfYYqz4Z22lkMwkyBSwG7M7wuWZHdHY4h1UbjFGTVqwPWop7vSb4mxgiBJn'
  'n4DA4zwLSq6PDiaft//U9X/7bwZzKF0nRax21z4o3eOxnMP7ou4n0NPTHB8yUECT+qIPDAoG94uwZezIhfK4vfaGVZMWrEnk+Qd5'
  'PN5bfpe/R5xd5osc5zkh66WfAH5gm2us8yYIWJOHjya0AfZSIAACFXxOHAzNY+FCpPHzjJxb1QYLX/aGvFWuuBTvhKVO9S4ulGXs'
  'yB5Og21h4Kmf2gzL6de2h5ow/9n5MjR+lKtswijUJHJMBegn1MVNZ1QhhIuhdSrTxzcuFZQaHJmW6eY+9RwTxrR0XFrYoTlyqWoL'
  'ThPTyj4KIbaISUhGXybAiMyNWepenVIuJpiVtlb0NwpAN4kZQMNXhPqOPBYe5+vb4a9inF4/yCgNF98GC2qSjBKKICXy+IjgPxAA'
  'L3pwyJ/MohyW/W5i0FPd4ye2bZjNVfPl7cDdxheqYCoEOlSOHiI9wBRSh9FBEI2zeiNuia9HL0SXSxyQUNDCa8Bcpsug/ykdNFQa'
  'cov6iUI0wsG414crNV6ruH8FBvGGdTtCoxeGDyPHATpbnT59I3GbaVqJ7mdhBX0fOZh+hFrUtsKvbI2ggobVETO55Ftp7EHymn8g'
  'R78kYLpAWMstgKHOPLc4ezrv9poXVh5PLHRgTs+YAQEvdv3peVO6mNIA5mb0zWqfS197X/7kOO3PBKHHdOb37AL2ttzv5n7F77oi'
  'q9hYsNiuo8f/zoIqZipZ9WC4QdpEaiKnDrME95vszMWN+9Px9m/A8GcOYkWTY2iW7z2M2RjdDHMjQGGkCxPVh2BqRrCrFyXF33LG'
  'BOl7o4EPziLBxtoR14rRCa7PB8RxpLQbMBqU2O9NGQLmBKaannaAkWzE5IgoRBKccL7mZHqqDiC24O/lr+8N+ENSzgzw4C38+VQo'
  'Z3OETYe5La2niKkDAGD5j2RJmoGAyH1U7mClhsDwMGwVJ/OIMxXhD12pNkmKc2ty9SwoB1PZguKCKfAV8g3EqcOWOJeHEpR2JUqK'
  'iuKSutce0hCF3wd/RAOiIszOEARldzrcLKsHPWlxA7ipMwSRlijpfBwwpR1Cr4pFeFmA4uekd/1F0ZRH1cAAlwRaVIIz3z58wCBE'
  'tu8jmJAwaaoA80qLMFpZ0py5N3mTuETB/ZA0Q3FCd16sJ40KnvtfybriGXhR5bFEj+IU83TSlR5PNT2B4C4A8wZXjCLdlkM4RrbY'
  'Yn0e8+clntqK3zJv1qX+28vlBn2WTTVfCMZc/sRwtxI2anjgWPyyVV7Ly783zc09GRRlOcUtgalknrhL5aN1gmveGvFuhDBWaiSf'
  '+gEBBr7WYaeVXNgx5ACjFzNIiIXEymongdI85mNXCPa5QyH5CUn6ZppvOJ3jbYGZ8jTodWCNPhBR9k0JToyzCSat8aSOZY9THhw8'
  'Z3y/idvdWs3nopuw2CYn3xquY/DUVGbXgzg/ENvekKGLPpdb9+MTRa78v0+DzMWJWRmpcumsI0xCBdl+hTbAcT6NgalG2Wapd2O9'
  'MY52H8uJpVo2ZtJiU8vSyv0UCaBNBocxwTwDqMWZXqlLQwenZC1Kx9Cp5/Tn/JUOEGnKHAqtddgdMJbf7X0cWfEu64EF/opRyyUn'
  'ScfjACKmdbR3NShHIav5XJrny4U2qivcbGHpoMxtB/zCvnNWFBXcotYRdj9af9NWN33jCWGKugSKto15NcBLgt3iSArxsPYdeMd/'
  'plWIrHpnIXQE/Rqzw8nFqWpdecmVeJcsm/lkNY+Pl2V+JPrlUJfM9oeJ3FeRoIgsFxdFHy0UiBua91N4hu6u2R4Z9Yw3i4MPkLvE'
  'SzEH7/aJwp4J/QpuvuHGpFiOtM3JAMhLTpl58HKG5SQfGzHNM1kqBueIJ/3hWIOzj4v0mFOrRy3+uWJj123VVOz9oxKWnPMcLnF2'
  'uhNI0XvGRbpJ8fovORthl905g+4FU5V/2aKqnK22okZXL1pLLBhrabqvVIiRIDAqDYHLvRjTw4BUA70Pcta5Sj69aoljjGqvxwJ1'
  'ABYhgxefTxQL0Fz+v8lCOU0PlApvWyGMni7aSBklv18CzjuHE/qx+Vebqs2l6b9R/6hnOLWKFRnYjkTX7bMCWq/SXQ/2Z8+y1Lfj'
  'xtNGJstd/E2XU2Cb+VTbEly35jPX19taryc/p6xFzktnP/Fbsl+ls6r7E6GK/w2MtLJHIWW4V502meJ+XEr/uCbMPs7tNSu7Nnn/'
  'STcf0TfGPwjxzj6S19SB3kc5b7XstjHrLfa8O8foyCYKhORegHIyZG1urytXv7TnqMl/7MANn0YSSb4F3dFtWhh7cvgIItH1gHC1'
  '7fcXoWkAR52cUxHsQH6DoFBLw1uMPZivAHT221X/7Kkx/iZK0nb/9njer/DKWJUO9RHAfClgnMZ0UGs6q07iC0tNSNZ7ALrXixGS'
  'ScilenuiI30FHIxj/1mBMIzzzdx1H8aLAkmOI8oGWvE29dLgIIJCfMzlIsbmUlOAOMv7VyJ5fTCr2G0zYk3BbgOCCA8HHADcmKO2'
  'gZKDmN7Ba0MRelPozR/gCgxCpwr4El848h7FvvFJBvGBJrOa9vCBkXr0UouZpFNQ/B6fgF7A/H8YK4qQV3SOiEiT8uswKQbHo42W'
  'yzyWqsPVLrM+Xuv9+7ctvk63z9/ac9Qb9CKUnUOV51u1qFsMHoTrjWaX3sceMVZnjlt7AX/lAWoWgmrxrFkNI7By9+5iVQYdsyao'
  'q9rgM5bOkeyVvxjjRSVDSN+t9AYhf9VEwG8KttoMpLAlz/F9jsfe9cPx1qGtZ0hxhGBWIZF+kRwpaJCT1g7ZhIcHZTTvp3xbjYxY'
  'DkfCJxE4icPUP6Hz0VMQyIsna5rrcSdmtLC+n6mKuCJCKrOoR1MfE7THWDmTpru/24dWLPBTqKQiKpNPP3sB0A6gg5LnojuSgzWx'
  '4htxkG4FfjkZ7XW0wW/bNr7NzSjxum/KIxlnOvdjd1LU4YFdS4lsYiJTVtKfjIO0Mx8MCSNHDMar6xY3KmYPoK4dW9rsL9S+yPEA'
  'lAREEwY3Zj5PUYDy1wgVi9A7ZYLv6QkeFWjMJsB/XnHIXohFFQMpyi7z15aSYeC7ieF0B/MA6ls+U5vSQddGeCXqTQgTjvwDnyj9'
  'jV0CpV+krO3r2nwVquS3yEgyGTriCltnGhUVKErPQLJYDxu6u9Ji+kaG/Il0mPH4AYojCNCH6ek+Gh6C0vQ482rtQvNd1chIvjcI'
  'CF2eRLeJMrExTCDr9+RYKOr2k7hYa8OhfYg08wvjrgGduvFfy+hga38NMJA3ssi9cp3dfFyqoWCQHLVdF3sbHCKpfXd5Umh2dyXe'
  'AHnzcUg7sxYMY3awetn2iTd1MiIdCB5Ce+kcMRVgr5zUxPra+m5n0TtOIrmGA2KEX70d/m3XmPGMR5fGMwzc9ttaWj+mSB86Fgei'
  'ROhN7Qu0PBFCa0x9DaenjS1PYh8Pl5YStuxzoAmn6VczsNFrKWRUJowGGrf9qze2j1Xedf8TYraF++LoXiIJju8nl4vnqms0ev/1'
  'Fag07HvunErSIGnEe5mOi2fH6irSNIB9Pxw55DDcsxybgu+uvGB6ylMl0D06QMtwV13/ob5HImDhLoRkQ9gFa197KL8dy9v5OpeM'
  'mo00BFIvuNkiV4gqCpCY9Hs3BmWY++4xjm4xH7QZyT6A3L62QOm8isvHaQfkARzCT01c84Y0b+gA7dga8akZ6t+jwnNm9rHhy1oh'
  'etGcs/aVU3sx2eBgB6KvN7lMXaSpVuSQzGD6MGnET8OMuYUwetWVh6JfRWuqJ2Hd9aAiN2lsoh3wgJWzMToQ2e+wvLBdQDuTdcmy'
  'r3W7jrfN8wmR3uIfEcNoFlAhnwMCn8ZClO4g7WLnO2rI1UUjMPo7T5wOjymKYGtsGGlqWIH9Z3dkBVarrAU88qIdAeUS/2hyMCcx'
  'P2SgILTZuRHiBy//tVJxBheYWhOfUZlIEVkHwzoeZdNR82D/Qq7uU3XnwHagrIc+SDwryAImXPIDy5tL+CAmsiJjkswyc6SXYqNj'
  'jJzB/vF1aKCBr7qNpaULHfTpeTKIK8JcA5+juvn0xO/RjkcpoNOC1R1BN/SVJk04wkQbHOt/IYMoqmblL6YD+gjLjqZQHT3M2Ym9'
  'hGWSLMYRo3XFTc2kG1JIRCy1AvsXP9fy9Wn5MySBra95rsWWSZaFXYmBHIG2mOjo77/lXuAouAWPag/wMT5ksdNn6vzZpi1tr6/j'
  'FIoTGgxER+1iNtvhl69u3ToDVsbfBMGrdwMuoYSSkW5pyHj663/L/DL4ZYfkgSmrcUCWWn+O0m4w/8d7WP436sQWwah0R9hOQxAi'
  'gkJ+7ViQxCQZKRwCh05pGPX97d44HqKKBDERONSq1qLWEA5ITuvWNX5BExVDFj0Gd/Kti3bJC1YQMrIvHM7EQXVoRTilumBGHq5a'
  'kNddVJhS+g5g7wBsC5p8PGjBCwbmYW5JWYhK+pDdzlGbY2JO+J5glz/cSU0e/aJbmF7/C+pS4nkX5+LUXNUpaJor1DnJ3weJ9pbJ'
  'PCUlykdMjNanFK9TJ24yKoexgQZqiKtuNPmgaEX+4jlVS4VbcnqKxJSAWiP2R9OtfLwQ2SsR4H4wgP9Z+S9cfz8JTF6prK+6IRai'
  '/6WeExXVshpeguFIYJk0GXSfOHN31DMXff7e+Jvdrpgk4DM+vmjQQdxfIvBKdfmxgv0w+InnArS4zM4pBMe/dx7usmrz0lj9Vfit'
  'qnTqfilD3kYHWuK0LbXgNXPVvbvTd/xYuUrM91Qv/ZX+oiT79Eabmv0AvrhuWWHB52skl/qVfwe5mdub6420Pkowx2rYHVUspnsR'
  '6JIdNxNL6wvLBr7KjuEp2DLgt2B1R6uMfYTR7We07WgIkDTH2ROIaRPHmYK5BYKx6UYtF4E/39ve03Pw8gCh1WGvDmj44W3sbFnm'
  '4iG4cQrRdRUq7qq7fd/Gkx+fmBlbLFDFmhNG2Fw67LMEA3ICf6L7sRXM7ODzy1MKcauAAV1dub//z1h//54o0m8Yn+zCR/qky9il'
  'bc5Juzd05YaU1upPeBBax6GVQBrjxIRBcToYCtC4ce0SSBsfk9ni5NpLZImNuOAkVScTTgXAmGIKroUO7jh8p3ilL6hu9o+/s2c1'
  'glVELS6Nzd+06bFcYLuPCJ+LZRbw78tmcKFO+asmmN3vvl6l3insl6rVVjvUGgKBpj6oF1ifzjgjw53XGUDYLRKl8IiTKhLrPTQf'
  'ZV+odzYfqgXdwieuKSEuhdPbX9Rjkck8CaUERfkgWM8j7RtvepRFgdSa2YH+NEsxXBoGkI4sWiRxx6x/3QFs5DjkAs/dIhWkTFy3'
  'A8spqrrJpl3Amh1Z/+euzb1D3hJsvcb1nvQ4HFb2MDsc4HqDLW9x7S8guhVzmtL5ABWjFsTn5Z6PKkKlkfiN+x08duj/l3+Bri/3'
  'jCjoyDUSM4elU/Dv4uAsUd3xYFOBssMeMG//W2OewNO2IwJojUAIFcCddbXQq5zqJ0pz4IYFlxe8SRIUX3EkSqF8q5jhOtsvxPsH'
  'RJRuaMsfR1Wp2etWmGim1biWTiSVAJQQaJdHisdYXC0PBVP8VbN4wcnjDbtRzLnpQUrZBSyVbAzgMytr3CVG4NbU5X75RxNsMF+F'
  'XeVItE8dWKkBs3rc10Fwi0F3I+hxijdpBCCbAX3s0rN3U7KS7rJi27sF8S/qc1HxCxSe3BgPU+GHsrCjjkxhBzedELAdSq1SVIR8'
  'rAfWtHDW3qowEsnE9V5gTS7vX699LjQwMaOVYMz//shcV4Frstxl/ioOTNWxx1kTJnpWUkEGNeRFxU3xpubSi/odknf0W3lreHYK'
  '5zRo2K0mE3096c2lXh0AbhT9Nwbs+V6O84VE+GoeLC6yWLGCiJbr+P+e2t6fRkNTOYBBf//xqikvvR4AA3QJgrJTok5YKhtCTeAv'
  '3CM1EpaBYwQ4NofQTR/XVxXkMJMrOYYenDZmtOMCQP0keJ29kpWZeVa7U6xVM3omMDcafVO02ad4PLbO8KqU98wuKFiq5Uk99vAr'
  'h2xCnIj3mflgJbZ97c80/IxLtgqreQg4xuA3/fUKf16dSoUehAZZAfzL7qeIOxTnd92EmDt7RDn08Ni5ZrTU3MQptNqXdY5Tq6Nx'
  'sVDnXkrhOme+LT6ntJtwZU6Y+htO0meZ4T4lI4TYw5ntlCLc0LRKFl2lWyBtjHmyM0vfO5LZlSm0Hk3Z0NlQLRxG3Gk4wRyVS6hc'
  'Kmmt4956YAbRhQNFe7UJplVB/IUFalzeq68JKUuENyjtY6X/aZia4/8/IlGTO1Fo//3ynBR8di7Cx7AxH6SmHLues1ZJCsyAjOom'
  '9OFtk7//aga+3iJ5ckZMHSwXGpQDld+ngDWeTuoE4dmsSXfBVa8XKkUk4LM0uwWi73d6jbRv0+w0/6qD4Qm0fknpPkGLZF+NkdoE'
  'gTWF65vg0eRkhaOuVIZCGp5uA2jAZCxfMC2DdEOg3pd3LDmFrYz75mGvGJZmllfA129rEhT7DLbQC90T3lEO/1oEVO/yTASG7sWG'
  'TMUTltYrNPFHhcizbgxDhxPJsLlmGVBpn0OYuNWk3oRQKNjtd0FtGpE30NdYQWpjTreOfnpOnkFZsQ2dySUmehYZDwz442V4WNOA'
  'jLdf1J2byxulX/Vj1Xnb9atAmmD6UXWI1lpm9X7INpJTLRM6pAqC+WoN4UsERxlyHovH8TDU5Xk9fuvJioY6hg7VPbVbDQJvgGHL'
  'nG29USqUUZYyjW0lBqWw8mzrKvgdAD7KIhQU6GHDJlUEXLqJu520O/bDhyK4BAIm75xqca72Pjie7dbK1CMJy3vFlT+cb2cGKOhf'
  '1Ifa/CxQu2z5LpQDqHyMz50tLWtVtWyGYoOkC6gYH0HTVuTzZ7oq2893KtH2DKsvR2RQjk+vmECuzdCPuWWCL2U6fP/fsRsgJKFF'
  'NNngRt1aODdpunuyxh5lgOVflup/Za20bpwWFC8FmnHVQYbvWL4HffQsBsCIVnn9o7jiSza74lFf5QsRzsqgFWv8RO3WlXgIstCD'
  'bD2oQVki+Oz+xmKdUlXv54imJCigmp7OJvTzdziS2RHr9s3ioDI2ewmcm32nrNgq+WuF1EQLZ2qo3MLytsAENe1oUZZVgELjZ99b'
  'S5uFT53gjH5Knx5kYSAkveoT0DGVOhLNae6IyfT+uc7xhhsT05YK3eTLfvzubc1qFFs/Hgk7hYBu7MKVZJlrO54wJY5JdFAIyHoc'
  'k4lm//Galhnt5fbt0rCOQY7nYefMHxL5n2iqEKQcPqYcyB1INpQ1Aw7t2CwxQ8xNLiWTX6H9DxUJP54HINbcJ00JK1gFxppQnnh0'
  'Za9VGU6O1E9yiClIqbunBhmclQW4NiBzffKlLOiEHCaTah62E3BRa0B/A3hsVQdXCL7gYVFlI3DRWUEH8+3emOeFx6zRuOaUqII4'
  'svX4XWx+aXK4gn2SRzK9pMfys0mBl3edkfsjWECyBzC7ezkcJt3YY4KjAKpeBlzzyuEJkn4HiRFU++TAXIQVc51V6QbMn8Kr5f73'
  'Jk5b4r3G6pJbZ8fCmRsD7AEIVgNXKcdvGEUr09rreNezLbyIEZoL7qrDvuySELErGXIbKQ6Eqc4b113bWNl1xlRw6+Jij8JYgwAN'
  'MvRn0gX1qZbIW3XKnLZrg4h8PfhBxralODYIgf2w9VpwzdJtcS6NmLfEEGnXGxpF404ndBVL2Iri5VbhRoq/NKQtK0hfeW40aRrk'
  '9CjzmubvvmR5ig9HG1hx0EKzP3LuGQ+EmYtZOVr1tJMRMMGjQ7U8ACNfvdb0O9IDKW4jrZ/9xK+ND9Ragm5bY9XbqazsgIceNC3N'
  'CpLjsuze/YisgZuEJGwDwhb6ap4MEjl3pgzDaIr3QDNv+WQmzZjAgtII+UD8FLM9fIYRejNGFtIiGiVZPe1uV2QLZCILF++tKPAR'
  'zjRYonuTEcWJNfnkqnWhsHZSh3e9nN7zJlg9S18vnWOPeK1BeIbKpRcrfrfPUzTKnZHuu+Y2kAkjujoYHE7xOW7edePERN5/n243'
  'ZleRac56WWDzaoRAz6VepOZuV5VPP9E4vhjf4wgrFamE0DeUAx5zZ2GzvhvgNbV1FMLuOL+Xj+MIQD6+9/wWoY4Yl9Fmk0Mu4+JZ'
  'PCeh+YQOhl6Qry7NnhB/7xEvtdOXnpxWo6Qi60UjGrIfbo/WcdPQFe19t+4CeyWnN81JZQiUzf+mJmOZKWFpFIxm2b3hmXZ5+JN9'
  'TaWRPb/RYwoJQIZJt6TwVjWjZ4th9/CzsztlSKGj8itES/4GEdp0FZdQ+I71m6/2gdPcNCFrqjovZ6GPX601EIb3xI7aJvxGCelL'
  'S4/OdSJMnHqNYkvWpis8xZqS1kc+mql75OgcEIY0lVjHHkW29hjqrnb0Y/qgqKL+4FIJyg61T6k+8rBZQCiRwn+sZoSHRjM/rZoQ'
  '72sPh5PXxIDS0AW6wC2J3byaUYEvJxuEWOEfKpSUwQZS3TmbIJiaGHgzr2hgTqrT3kYDyuJlYSXm7cXYF6crLcfBW8qypdmTGGdk'
  'XiMVXQXZaM+tomYa7JcB11NS8m8tHB7vO9xo/+V7ErZFMYmgkD1cdjXXeJimMEx2/Rai826krSfPQfHJ7nCnry3jHJg8Xz1oi25J'
  '7+Bziq+/Z84PQewE1COrFKlxk4MjLGBa+hUjzoZtHrwlPmbLZe/8h9uley0HGdaZ+JOiUFJ9Osk9a5Ghg+KNvQphvksP07PqY7Mq'
  '7TRXdIVacNmFp3gID6add7JU+20mhP3RilWWccO5CGlhn0zwK6mm1+XdqPP/qqxWsv5fafirGa4VH3ZoKOQcG8qZjlRyWbVfwH69'
  '1xCJGqQeZ5A5DnwHiZjQEWo2hjohqXML/EjyHxyjSxkXqyanfTFg7ZwUqaTORJwm63Z//S3SVk8J0vZ3Hg9ZsT/Eda59wVpYyFK0'
  '1S6KfjD3sDPyLTMax8HmUUPljH3aonoHutAarxM6oG6uwJFeAEdeebQT53kg4y+1Sj0IkkZTc8IWYD1PWmzZYOYkscFGoHABR+aI'
  'YDZlYCT3AVZHjbKMwCEMkHAMycGMjqW7U8berk2ZKXinT7wsM8TaZn++JPlQfxRCpNtIt9djAoH4lj1aixU38pBF4ZBXpQFOhDRF'
  '3CsjZ2UxM7+IBZ9d1/Z1PR1zP4KmGf5LMBcRkkuQrPgOEw817Iy1WqLxpMLQQMqOZ8hMEnbQUYufBgcPotugejiXU1RYvBQvkIIo'
  'wtByUt6a1u0h04g23Z1MpVXpSiQdZqoPivnt9/rT/13aTDLw6MpoY6IVHaDe5/eFwTxg4aIe8HELwV8owYh8NslHDK9OJ+O3IvmH'
  'bqPhBh4z9/U5TyMGp/6oZGwNc4Bxm4DMY4iKtffgI4+Y4eYlHcF4p2DX5L5PHltVLqGpzc8vWHvBAv0ZaE1f1SX6T+rlnMoWAlU1'
  'iWxOohQyrgBSrH063kj/jtZk0AsLUb5fwuYF6axMeu+9bAuYxGZvi020x+fXvkyVpuKy5MIvcOyPB8mgv7foAvBVZKHSHnFXGSAP'
  'L72GnsxXr2S946FxPPKkEGomgJ9xN9cYynxVzyIJB98e0Rb1btDL8mB5Z2pI1E8GAXRqJe8tf7OhNzdoGNd3Pm7WzcpUuFjh9kX4'
  't0RYxZqKJZnWQxKqzWBRzbDZ3JseCe3IK8+ABQvILR+BCyLFHdoTwJHtPBBTA9wiIdeSfFrHbLONDnvMSl+yYaTiHpfXuWapXwMT'
  'HZu0Y2+aYxw0RbhSGZz6YC7Jb1pTQnD9drNvVvsfQfIMAenR/Xg389ANd8347S8RKwKq/9+HSvHnvPr7g+KJDTbDNqD7yDJiH/Ii'
  'wW21P8kT16h5JkYdHp7KoJr2OyI+3Ami7JF0cjsmjGjhyamMiqeqlZCohc5olGmkw+ClnoSwfI5wgd3MHHN/EE+wbwW+0o05Lch7'
  'apLkf0LuwiFv1md8nOvnXJEMLkz0M8ILajgpZ+UxczgfGNHE8xmugIO6D8fnr/HvWOU2PIiNHtj352sVBNKKZ9DNVGrhXRgUI1cp'
  'b8Ix+JzO63aKEVpaNDxOv+p/3rNeB2z4PXG1C0N0qHIzY83oB/prz9xrYz1snJ4YnE4LnQT3L51E4Q3StaUiEHgpFMbaFQmKvue6'
  'PklF3QdFxO2ZFNPisgYVrcONjGjdOdpdUrQP4rx4V5EOKhzKRpstUNnQRS3ltGx4Idc2wHERBrzjf6UIlTm8+C6yvTGr7gi70Dji'
  '8CW2IxIFkW1rA9tkaNKysgoQASAK8r4VVXKCLPLyqdoV9nMzdV2WFt6roCwKO9KWjLqgscGEyEsagoRxZ4bAj8OIEI/56R8deqWB'
  'x5+BAReighfpDtfACnzoAr4+tT2RnHi1l3GDJjow2FvZAu0fhFK5n753bs1L2TAAmicLs0UmHWl+Xso7xfJbEn5UwTPawxBdFPEg'
  'lAPhmWbB9xKEgX1D/bE93JP5mDsBU2PSbWdqIyiOTze7iJf/793pC3T7S7vkPC8e9KZ5azONoi7j/oZqKF4qg949wBj3dugVbiva'
  'VN+N06xqXkltFOAHXNnT+3WlydjnU5qFOf5gBA31eSV4P0EAIEGCllUMqCg3Cg/DpcnoMKhD9FJukYbb54AdcthVeG0JpKSHRIIU'
  'ryb0CBGwzoUBWuyYO5CXnFQUlNaMeFbUbVMxd7ORMfppI6wXpW9ywx/1giIJbCF/ekozE0YmBWMetdqWMFzheWJy2vP+yi2Lkia6'
  '4jMjmPA50DAOW/ZjG3UcGmculejNUESGHCyKA0hvtFHUyP2qNdw1fGCYPeuUHSCDS/FjbSmZ2ejl6ECRnyZTJmGbv8CZ6xFT6PEe'
  'Bgjj8aulUgeC6P5qXmLjMOCOScA5H84/xSlLBMyBGy62M4qHr+f06PCq3kLhKC3Tf+b/KhikvC0g+xuYgFtc/InvJ5dBBDqoWF0s'
  'Y3X6ujZIe8weXV/XsF2wkrfjlXBu/POc8HuT8+hwqoAE7kxJoqrEh0Y/Z0qGdcwGFptw9/frijI6kRD/odlDWf7cd7Q9TIJ5Cr+B'
  'sXhT2BNtVdKOhbaf+bBT8yf01S8pDkYQX5AXWyhZvpvCk44ZC+0wArRQNGGuoz5ftpK/tfr9dYln7hmIdEf/o5XIRgjnjCYWb0v7'
  'pHBYBnJM+ILdgvR0Dx/s96E/87ojDW/GaGvSVyBgq5HKP8IXpVJ7TRd8cj34ixy0XgsvVkZKJoLtBlPtF8fursUGRR9X1IBtJ+9B'
  '2XRqFDW+gZgEwqSwqzfNI3EwmA8bbPbZy/mhDDLCFptnX/tVmp2nEa0I3ILJBQUnrInPdRCrSfxKS0rNk2Vd8NgEr8u9VXWg36OX'
  'rh4bd8QJMzm1WLCTABBMDHCnm9kBSMC2zOnFpmcH8CBaOMrMVg8P1PUGCOhdsVIT1xIUb9aInfRRnDMLlzre8fHMfowEw9rvtmln'
  '5TFGcn/Jt3VkXHE+1kBWPL3TVjI+o6NL2Xfqm7EvMv8DsHMXb5iHtcaU8XLGy8BdNbPR/tZgJcA794PJfUruBrRWGlh785WmeTLb'
  'ua1uWBFRJsDezdKzuc/vw4ljw96aG8UHntHCbNVDpohQf3slhxpoo17MY7TxQWW2vsaargP0pXrLk0AfHg4hR+V6u/QhiZpVY5IG'
  '7Hqo0ztqwRynSSfZFnQD5uHblR+EFGdRT73jyWWiAQSgk2hHlcKMIzJU9cs83iclarLi2PqmsTgW/Wx8Q34fg5hVw5pWmvfLV+r2'
  'I/rzB1DPiwdK9jXKNwcNM/Zrxx8pZbezc2CCkk7Z2ix70WFpwIUYyE8vIUTny5eHgwonGaZ7Nt12N7JQAbyUcezdZoyvE3ZthzaE'
  'opozLT7MnV9QoZphJ76RlJdhUwKGo+n7hDVWA76sR8RhQXeZ9K2WovQT0NoVtQwG2m2AJe6HyI/JIC+zqTfOuIbMJXxLJimcEwBf'
  'PUewWQaD6t6wNkEg/F4sua3XoqwTWi468KiG7wXPra+Ymi9lrILKXe6ub0wWloKMpcEOcm/L1F+lC2iAc7r+Ug/nF7ie4gPLAukB'
  'k+K0L+8IwW5tRfs5va9767eb4BHEl+2WUljsx9AcRRzwu62Ki72N5jv1vvRjTsgELgMGIetf+rzxEV331nQHWr5Wly4vLnGetpa+'
  'x5qBFQ14nPGsO9dj2rEnlP7Sw6bQYf0XRils9Va0Ua9qQ+peVfPwddIyMd+EsKDIEXmrvw62nQVVhIpmnyj0iXh6C0gRVvWagpED'
  '+B4R5FAM2aLl/6fNIOF9sD4banq3bwzL6xgurTRRU14mVkVNlXH5BRWrCCsRbYiHtLYLJbW0y+WMCGTFUjEsQIwfJ4RgJwNv92hn'
  'G1ud/quNyVPzmOgb7ZjhCLLha26xlQNukzHF8xQ1QYWzj83uGRzi9H60Q2xxDUvtGVYkaGH0KQkQKXhaMb0YZ+s+LiSgnLokk4RS'
  'mcMMw277pgGly4/uZuzeN6PKr39xW77J9Elck7XOIuYnPqgvdiuzcRoDxUbNiEiSB/fus98cTQ41UQDLNyG/YF6O1kCQ1cn/xkcn'
  'ux+Uok2vv1O8Ds0Lbr3sQf2j/vKy1da24Zqb+eeMuCPgr0ZngRFlFvC/+79A/mCxyK5nlVf9hqJMuRN9s4lvaCeARKXEDxIGey++'
  'tN5E2HJdVKubBKdSsA7jUkQQxwJAyyk71jcsOLjqyaIzJcraQKvbWPYt2/S4aOzn2Ar4xQ19WXdTmmBUF2j2CBdMo7VzMnOsg8KX'
  'wa3Sg+8C1/J6MxTuMdWzA4H27E/2YUa8D+xMWwHKmKHfssfMonzd2fv/n4nRO/WEYd3ByUPECc8PNpRE8f9ZGEUXRB8Qd6lKz+hb'
  'vdfcj+ib/izc56o1IZAWkQxBOPYRzot1Nd8E8Nj/Nqj0L2acmLbDPELGnFvJQ5dUI3ma59RQWmJH1Aw0IEtcLXpLr8di3Ir5fspW'
  'HjYxyrzd30LJG73LMtJ1Q5nM3EtQLc/xuigoqMtMbzz+36X7bugm1BnG2XdtxbyQOcsilhjFkU4p8g7lZWAtRRcps4M3pp2A8PcK'
  'InOSTmt9UxZekkFxk7kgPZxyRUPZUrYHVzsjQBNyopltTWoK8xcuvFVW9cEmSIdtWHCAxlV3XDGqT94F5CdgaKgodSqaGDjKKjZq'
  'V61tPtCiAmxb89qb3QMI35pvdK54/k6jfZ7T2Q2jFmL8f0CcLUIgYDjH3aE6qe/w/nyN1rH3xXHiDo13DTZgS1dDpbd2Chlqa+Sv'
  'Hi5PeJ0+hMatJVDk62We+tMbddMJmKM0jUd63OiGyUjGH446yJHRBI6IPBi+aTmeyucnEpG/8DR4Jkg8v7I0abBGo2HlXXsoNES9'
  'aT/R6pu0g6PdMulQ3ucxF/W2Rj5KJ83EPUqzySQ9Ww24jWLlskRE8dhgrpxU9w/WbImBPCYITWNfkJWGoLOgkEHWuMQyJ/GzpU/d'
  'rZ6vEeMTCPcRtD8BF+58CzUWsROJm09kv6ZdjO5PUZrfdTo9U265hJb6HdDUzzUKskIIxlABSxhHOAupgwLiPHBIGHSJRcTkbbvg'
  'fNX6XiNRhFCF8ZlCH++t/p6xwCLtHKkFufa8cbsOghVvuYf3Npr8xBRlzlKdxjzAUltjcauGFUavkP85V+dL7Sq7QiJ0n97JXwq1'
  'Hm8CgVJ0yMFBYrs16d1o9gzAS2folqmX/dmSV52B27qXOk1TCgHk0HjCBThuXpc8ZbtFCBwkIM4ivUUUeNHvu1D9rHv00JMmDl8n'
  'WvsX7XA6TU7IE3UcjsK8y1dTvJ4TmI084HbrDQRIeE4fPmPum/N56Z+FDrRDKH41kAAwYRzmRIruoAhZVxG54g0BG1/1rgYn3ygr'
  'vQfOQ00EqyCz7O946iNyqgwnXYvQnc2CMp2tKSvXfQfQOIpnfvHiVTD2SqyGqFUosL/W36ZEvnejGXKCu8wfYR83qGA6BDxjsV7Z'
  'yHJXwGL7psXo9DXB6GOE1a/GKGuyxAxzpmF9+53bxGA+f4k4Kk1B7sxGG2MTbxy7yVo+iLd7+9bf+eQISLhD4U8xT+6m81ekxXFm'
  'Xi0nM+lK+TGYw8cu8lYgP1v5/BgBw8UAuF7lFZj3aNXESeRRIvaR26vlhXFuExnoYBgW8e9Lbq/AEtil8rHEsn+rO7Hwyghb0cqA'
  'NksaBg5RQRmWSdsw7dgLZaIfsTgMAmdVWcTtUwSeGn/I+eSUnfxR//PnDCiL2m18ezmtxCgR1IEUovjTcQJXwGB6MMbAJwLQ2p/B'
  'gpPsiSGmPKjT5MOoHjl3krR+JWdyEitffz/Zn9tt5Rwq58u74ykmoYscFo6oqrExdHhEKNgfFqfzR27iIrmBMcbDh3Br7Dvib5aP'
  'ED/4HqHVcH22Qm5Hph76JAPB3pWkzSKH2fSCct/fbt/KJUZI8hfWooDtWydxJwncsDozyteaAhgJQMvt6O++//e0mVJHfB1j9AzI'
  'uSSzlbcwwnO2tTC1lT7KooCcjZ7vaHZt+/dz0bSH5a/SAyfsjhExCvBowZjK0luloKm4Ep/cvkI4gDl0Uo95GfRlMQ4a7ogutfQZ'
  'TJFJ6FzPGBGjTh/kr32+wLPMegYuZLYwHkSQ23aHVBjHosbUJAImj33VXySXRAKgbZha9MksbE9q+qJScK0Yoe3EJwx/bo4v9ggv'
  'C8FoEgpAxjiEyP1q6xNyhvrQUPw7fYUnESM3+1NcB2P/kbXAe1XslmghUPyv+oeo+X4wMBhnSSjjUV5X7Ny1ywhIPYDUHn+DD+yN'
  't3cjz1kJWCqUQ4lGcintlUzX+YPK7iSX6GTKAJsuG0E33QqxVYkY2oJa99hb4hGJujdrP2fy99gUrSVhHbi/8fAbO0awAAAAK/+A'
  'JOD8XHLdGs0KH6NZ5l5yd3NVIwpp56x/nF+bI0B+wIDEh2oHKQMvLx0YKOdqc1gG2Im/vtTp0jki18NPdnmNz9y7JSTsCdCNX2qi'
  'v+ReHAEhLljxSRrX93QRSd+6R/pRvWTLFQ+J2/tv4bHQmkJMWYFnmeh4VZ7s0yG1q739rXwONNLuE+P2NCMj2TA736c8uAwoYbya'
  'hMtprUZ/jPnFAATxiEpd4Nn+TNDWP/S56IpNaBoDziQEj2zZORh5XYa98w8lCtcTjl/yg+rnjM9L2FBslxr4ZmLvCSNNgG/VHzvd'
  'jWRWMWlYeDCOaqCDggQ8Krokr9KlDtJAuXHEA5ef8WLBBDNLTmG8zYKT2UPr0cxd0AcJe1dlg2hOxzLNA2ixIV3Zgbdq+Rkju640'
  'dCjuOFXKBP0P3cc57SzSAKQEbzZfH3+a0zaE5D35d4ocVCQYvHwe9+3WqY93TMbxjAAAAAAM0vZ4qx90/ZMCfW4eg5lQr+/BFN2O'
  'E72La5Bq44bjDX2CR4oAQ23EUEFPWylz7PkqIUgNrRSrsgwi9AZALoorP7ihs3n3THofUH9OJoB3QOxr+R8ffLCT/TcqkfqTjjty'
  '3ZdPeqZdKS8SDrZIkmPBF4WiAhq99TmwLGuLeLIQnOEz0TVxiV6ukFJicXZF+vRs3d0qhG8WIpFVMnie8JY7+pwd4OAtCXDaS8g3'
  'UHT/SksB5JnKR2o4gDBvzL3jkcOxPzcfAVZY2J7V/TuCmGQJD2afIKXe0CN5Y4I/kK+ibsh4oDmR0hMIJGQ8yVj5ayUxCVj+5sNG'
  'ZG5GGIzGP3agoGt356yBvoX9wG9s11slheGBY072+CkbTQHMXwFZ5bCbJl0WFtpTfQ3b5NUE8LF+aCwlnEsxLMY/DaIC9YwG0QgQ'
  '9ZjB6Vnw9uDk6SkCmNCVDoTqxh0BAAAAAAb0+WpHEtPUIhFqnlAYN5+zS26RC7hezOM42WxuZ1ervemWxO/0TmFtGsydRc4U1FqN'
  '5cHbT9nzNw3TBO1idZvlvGAq4VJdVwqvv0tSSqrgtp60XxbYoB57CIeNRq/5T9EuHTf0DrFy+9xGXm2qYIUTND1fdWU8655BN648'
  'hf5PzIoY2+iy5oo01iXoMksHPqiwY4bRcpG45b3dGhyQW19zsMApSwigUvBody6cZsrZ/9jN/c1v6aBexwqdAv+gGhyTAFTzzEQp'
  'oei/znik/R4euZwJAk6nCij6ZbprJmibjcJ+YaPf3yy4eYY0qcKcmXvji0o0qlFWsyqjCnsQmYlMLxpM1T/tuAL9Mhfqfj9zdJq2'
  'BOIKsknIJuVPcXQAAAABTyh5ofWRXcOkCEX/nTOd/ohFGWF7NYmjXQCpGZgKStS6xmq8ow1UNHEeQu4cqTxdA/YLj35bHPmc5TAw'
  'IsXWJr4Mrgp65mmtOTHBqQrAfjzRxuUMs/YsuIUqEMNqQuzUNsBtmkIcIazHDjpLuxWeMg+9d1ccLSboR3Z3Wi1BdRaAkjcfkml3'
  'loJKhhr5LlE5MJ4Lhd55xLkJSW7m3QL1tMqIVein8yOJr7pG2GfTO8gMr3VD34yNr3SBzJatzPplBt8++6YhgqfYWR1zqHod8O2L'
  'gdhxuWlMXggZDyORORCB31RwpzeL/hm7nsrC3PDuFBoRvbuUy30pQtCA7L1Bv4zYURWBohd0uXSZ+zGBmuJ0k/SRf19t7SOXIgW9'
  'Xf5+MAm+QAAAAACWNC8q83xBaLjj9oO8Z7HpZXj1QXASGuqz6V5uylCHSPIu7Tt0fGA97+Zg+g8QgxIokWu9q58MBNIjPS4GukzW'
  '9ERcgCgOvNavtuUtp+7NUQi4KpjgVAXoixvxjs3jDKl3EtkDMLBjjTFHOqiVH39eOlBidti/BTz9ICoQYDODK8EgAtLWJ8LZ0LPw'
  '4yYTbG4MyK6sqKTM2DI83kQj45tUM2cywZ3U1/YCT4Va7M22enhtzSlK4HxwD+CKR5F5RjIh5D33eiGEXx/DicZY7nVv0KYUZ8k1'
  '4TXTqIPEsUtqVhoHxigFINmrhfXcf9V0+49/em8E08I9MhLnkZNaNns06qMpxbHrMmZBC8omQvvZEeKp99PXrUXmSlSSKp1uarIC'
  'kAAAAAEiXwcdQBfj5DYf997IczSZZF3R/AyiV8NSv0toy2KlsSSCjO2cT6biG0dcghNc6mZOMPG/6PE/x4dS0ibTEHT1PJCrzgQu'
  'vpMYpcyMKhuqTa2S4tjM7Dv+7vAND5e5Lqi9dRPQDXpCHVN4hvQEDWgysABetxFsvCdJuIg1JvJaAc3u5wVk4AJIGCg7RdNvnBAz'
  'yduOjh+eYGMPo37Bp3d+Odi0a8Hf7DZqeUZDkZTYRJVNSdgRVIslJF9hTCdLTQaBh0bHaY3hBH1iw0EQ2h4MHZlunSnpCfNK4A+F'
  'en8eEL/vw/O/sajPE6gID6VWkBt/Ce8OzfPCV8uTrDQycbneLaitcIvuZjaRBmf5BWhxcpkDo6tTy+Qidft72LFfXSuiidIvjzq3'
  'twl3uoAAAABSQ8FauXS6J1uKf/A0VIfuCdJwWz95foy4VZ8f9t3pXsIeOsO31/26V0SkoFGhKi3ztfv73EC4QJqCgdSkoI91x4jY'
  'cGRGGyXIh+VWQ1IxjF9E4xUH205Pi4R/gOXHcShgSe6vi/y0zg1t+rnAKGhw6ojZx3I7SNAAL9Il3M+P5B9ODXZgSpDSv4vmCrBH'
  'jmvguxLTPCZDsdIOXTXJhwA8qWxqYyBbh1yCaxVbf5ixCox0v17rHUe/X0Y9A3agGxo78qMOzIQ1kjzoZseGRLp7H8IWCrcKXSBj'
  'HCuM9ElcKntwz/2BNYQk1BBIWk0P0Iyl+x5C76hZGCxuUpwuIDHnYaV6jvLpl415TSV7p9tu3fe/rOuesyB8/0e33GG//6nQ//6l'
  'U763VHmNgI0vS40M9mYWV6xip1YZydkcAAAAACrvyDs8HdcWTo3xHUfNy2134z7OAyEZvsBMl/VvS6w7o1HF+Su6jD2TJVCufGIp'
  'nXpcP2F6kgTLkqF+91UpD0jjXnq6oXoiJKZoABpDc+go6+eHFBeVOcniQW4qL8bNdxT0rOfR91JjgqxSIxsbNOgOFz5EeXVsu5HA'
  'eTvc7eoiPLDAcgCkHCLAnZjpidr+Yz3WuwS/H4Lt03S4J8ZC8fGTaCSBi9X+P4x+PLMeMUfdx8kTIBplFmlhBymwwTsu3YmIwKGT'
  'ENGSIdHiS2E6iksXGd7ANtKxfpxU3QBMCKiZadVYZnNkWneQyWsh/nbXhCfSM8pb4O2Lb3Z44AeXIYqYrc2wML+6naDubLskRxgg'
  'QLDJBAF1am2hNdqAXbbXt3i4s+gS9jifu9P9Ql2NTGhk0dtRbmrRz/MVg3kxsr7B2Iz4vpN9AoAAAAAKjq4YVy9b2dlkComq+sn4'
  'xuxrhu4OfNOaPM7fpdFtpnWi8inTSsgkti4V2l/+oWvFwZERqGoTZDESVIExAiy1nxMvUY+0lajZKa+jmkenGTSMgyyIg6bxlf2N'
  'rj8ZSUQhJ0BOFZpIYSPRJWdT+Z3RPTRMpXI86fUAVDT/W+/Y6zQw8JvWjfRHZoDOAXMwUoM6kAvz8BAW9O03IBVeGgUXtW+1y4hD'
  'RpIFUX0LjSB0P45D90dLtx1JczIrovDDznEuji+7geXayKl6x2EizO8LI5IfhKadskM33aZjZctUctsvdb9D3suut8rbVZBYvmZw'
  'dXw80w1+o9NO1zc9EJJr59Qy5wukX6LptqO6sG/uP6X7oVnGXm+OXl1RYT6UFVZbRgz+ra8BLHPvlAPGEEN+D+/Z6EWF/rDQYCA+'
  'dUZ/uxsB3oG+48hfur0uejMqIiFm+obgM/QHeGxy0T9oEyTmbTwbSRK37fDgWQO2g/9sYTX5+L2OX/Jx3gAAAAAAs0sv54N7btk7'
  'cxymGVD1V0cfTUCfgeqGd3LbuHvW4H4nOubZMKHC0CtNJmsQFkGFqyc6NYLgr7TLr+itHaRR8CSx9zny6d2NUASqAGRzWGxsqnsv'
  'gukPE6hjYnTCJ2HbqyN67SxMmjhYANmDDxPibxQch5OOb+pjtgCYrGwP4lAufsgBLTdAsOUhvRbkvfPsFMd6Oq0nYdXvECxjWj79'
  'iAcsizfdGgwn5NvxMFRI9xhxBnjs+uoJgHnLuxDzh7W4+rdbrgAwzNwWZ4K7D6aO6t2xNHw+LQYVlYq82VuaN73SI0btcelKj0Zz'
  '72c2ugZ9OJIn0NpudS5tWM0x79ZAKTbwcQ2hl9LL2UN9l1jxai13AEGFpdyOf+SxFcOph4gfPU7n6LDNq7aH2BgW3PDuDtveLKGT'
  'Gl4YomFaCWFaCBl7HYEhBh2X9MbgPiRHxVYgCVdjuJDaRXtm+9vmE+mKTWYiKf0fPLk+iODGZuifjMQa+X6UGI15/fFJTH1R2gAA'
  'AAAAF8HvJAdeP9U9g9bDb9/4nhY64iYh5tTiSmZW7cdJDVV2YnhQdDFZoWfvvwStn7Hi5ZzPixm5T7o7mfyE0wJTyjXp1I6ZTCZa'
  'gfnuoY4W9h0w0auK+pfc8ZNSnuac+CCAqchREmHLWMmiHcKJYAbkZbXZSktW6p0VTPs5WXV8/N9QY7fiVXmK4r4p31GRxcSIXymB'
  'bxWPdXCc9RonRQ4R3ThpSh79jJeSF4YeevptvDVdGy43zH/36wXJTxLOXUNNxhauc7LobTYZUC+Mg/VO1fLIjaxhex7IMLs9TQ6Q'
  'WR48a23fbKYcHCF3Mpn0/N83S2nPzjpwy6GMe5RbBWkE936VvhmUBF1IYHlRwLX17F2OxOsk4PUD2Ty9Zlx26HzhSqTCxz42LDFQ'
  '3066wceQp0knTgKlnae1KTylLmgKdb49r8aQ0fNjhx/JWvb2hTPP0UXtZVXzV/JEtb1Yw2CsOLQd816eKQ+DPkKQLOkON1SpPanp'
  '8575o41zboeSlYUfABRBkXH2CsrtioUlJVfh8WXFWHXKqNKKPfd7o9cKYTnwHtd+pt8BdTEYPjjiCYtJK7uF7ziiN/ysxmenbzMr'
  '/zYi0dIz7Ub8A1XSMp60tt90Yp6AOQAAAAAAACmz2MW03GdUFjmlXCsSfC3jILb4mSAQiPI292SYCrZObiYQRRNDShJ9Kx/DxZ4M'
  'QdoT7j14GjS/zf7cVWe8nvI5nwhWhWASvldGAYBOtE4sgE24YySHnGDVibSH5egQAtMRGbj/SeUVovB5xQC443eeROJfRBozvhFw'
  'mNKY+jRA4GNjCDjW6szgnjT6UI1CkxxBZ1y0slVTnGuDT0cZrR0/HGTMK4Nd8RYyMujFLfeMZTjodqjJ8aaQcnZbjW/Hw8D9eM7x'
  'wsZQ1PYQNiMBUsxHnJTuPCU+P8tC/sNqUVZFzGQ3LxXd79yB2hbb+B3c/z52OsK+Fyy2jzkMeA8/VysvqEyA//13LjVaScylpBgA'
  'AAAAAABcpPfFroFLfvvm5/RQnWdCOGE8rqAtshwkTfxfATwF00nlgRHtXF352Ou73bMbrES1DweJuegkP9wAZSmZsT3GCNRt0gax'
  'nHz26Ok5Efnzn86n6C5p0zWlg7qnGcyvYz/6tGjKJInl/eEj3z3KeaiIDd5I3KyACOsPOpkTsAYS6JsMxMN33zOAKURvBu0M4kmm'
  'TpJAtsrrzrvquVy6FZEGP0Pln1W9kB6TJGKeOwbu50n2Em5G6TEO7DFRa8EkjY1wQgYZ1xQsLICL6aV1qpZh7jvMyWDeaa2EilDR'
  'b6VKFGVM2DoHTKEItXIOLeWeU5q6CTkbJjH+qNCTkX82ybAAAAAAAAEjASOXM5bWOSUc02ePeMQZ/T3mnivrbGEvZgQOiJhLJMIk'
  'nf80C0N8+NtnX9vAkoe30BDVJtI2x8uka8UWP+PpLGT/xWdD+owOqmIoGdAfkZUQzjU5KntJuA4SVX0wLqz0t+vb93lvKi2BgywP'
  'qkdp4QAAAAAAAAAAAAAAAAAA',
);
