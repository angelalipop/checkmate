import 'dart:convert';

import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/auth_storage.dart';
import 'my_subjects_screen.dart' show GradingPreferencesPanel;

enum TeacherMenuAction { profile, settings, appearance, help, logout }

Future<TeacherMenuAction?> showTeacherMenu(
  BuildContext context, String name, String? email,
) {
  final anchor = context.findRenderObject() as RenderBox;
  final point = anchor.localToGlobal(Offset.zero);
  return showDialog<TeacherMenuAction>(
    context: context,
    useSafeArea: false,
    barrierColor: CmTheme.transparent,
    builder: (c) {
      final size = MediaQuery.sizeOf(c);
      final safe = MediaQuery.paddingOf(c);
      final width = (size.width - safe.horizontal - 24).clamp(0.0, 316.0).toDouble();
      final bottom = point.dy - safe.top >= 330
          ? size.height - point.dy + 6
          : safe.bottom + 8;
      final left = point.dx.clamp(safe.left + 8,
          size.width - width - safe.right - 8).toDouble();
      void choose(TeacherMenuAction action) => Navigator.pop(c, action);
      Widget item(IconData icon, String label, TeacherMenuAction action) =>
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CmTheme.radiusTile)),
            leading: Icon(icon, color: CmTheme.primaryInk(c), size: 21),
            title: Text(label, style: TextStyle(fontSize: 15, color: CmTheme.primaryInk(c))),
            trailing: action == TeacherMenuAction.help
                ? Icon(Icons.chevron_right, color: CmTheme.mutedInk(c)) : null,
            onTap: () => choose(action),
          );
      final divider = Divider(height: 14, thickness: 1, indent: 12,
          endIndent: 12, color: CmTheme.hairline(c));
      return Stack(children: [
        Positioned(
          left: left, bottom: bottom, width: width,
          child: Container(
            constraints: BoxConstraints(maxHeight: size.height - bottom - safe.top - 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(CmTheme.radiusCard),
              border: Border.all(color: CmTheme.hairline(c)),
              boxShadow: CmTheme.cardShadowFor(c),
              color: CmTheme.cardSurface(c),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: CircleAvatar(radius: 17, backgroundColor: CmTheme.navy,
                      child: Text(name.trim().isEmpty ? 'T' : name.trim().split(RegExp(r'\s+'))
                          .take(2).map((word) => word.characters.first).join().toUpperCase(),
                          style: const TextStyle(fontSize: 13, color: CmTheme.surfaceWhite))),
                    title: Text(name, style: _title(c, 15.5), maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    subtitle: Text(email?.isNotEmpty == true ? email! : 'Teacher',
                        style: _muted(c), maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => choose(TeacherMenuAction.profile),
                  ),
                  divider,
                  item(Icons.tune, 'Personalization', TeacherMenuAction.appearance),
                  item(Icons.person_outline, 'Profile', TeacherMenuAction.profile),
                  item(Icons.settings_outlined, 'Settings', TeacherMenuAction.settings),
                  divider,
                  item(Icons.help_outline, 'Help', TeacherMenuAction.help),
                  item(Icons.logout, 'Log out', TeacherMenuAction.logout),
                ]),
              ),
            ),
          ),
        ),
      ]);
    },
  );
}

/// Opens the selected settings section directly.
class TeacherProfileHub extends StatefulWidget {
  const TeacherProfileHub({super.key, required this.name, this.email,
    this.start = TeacherMenuAction.profile});

  final TeacherMenuAction start;

  final String name;
  final String? email;
  
  @override
  State<TeacherProfileHub> createState() => _TeacherProfileHubState();
}

class _TeacherProfileHubState extends State<TeacherProfileHub> {
  final _store = SharedPreferencesAsync();
  Map<String, dynamic> _prefs = {};
  bool _loading = true;
  String? _warning;

  String get _email => widget.email?.trim() ?? '';
  String get _key => 'checkmate.teacher.profile.v1.${_email.toLowerCase()}';
  String get _name => _prefs['name'] as String? ?? widget.name;
  String get _initials {
    final letters = _name.trim().split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2).map((word) => word.characters.first).join();
    return letters.isEmpty ? 'T' : letters.toUpperCase();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_email.isEmpty) {
        _warning = 'No account email available. Changes last until you leave this page.';
      } else {
        final raw = await _store.getString(_key);
        if (raw != null) {
          final data = jsonDecode(raw) as Map<String, dynamic>;
          for (final key in ['name', 'school', 'classes', 'contact']) {
            if (data[key] is String) _prefs[key] = data[key];
          }

        }
      }
    } catch (_) {
      _warning = 'Could not read preferences. Saving will replace local profile settings.';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save(Map<String, dynamic> changes) async {
    final next = {..._prefs, ...changes};
    if (_email.isNotEmpty) await _store.setString(_key, jsonEncode(next));
    if (!mounted) return;
    setState(() {
      _prefs = next;
      if (_email.isNotEmpty) _warning = null;
    });
  }

  static const _labels = [
    'Account settings', 'Grading preferences', 'Security and login',
    'Appearance', 'Support', 'Help & tutorials', 'About CheckMate', 'General',
  ];
  static const _icons = [
    Icons.person_outline, Icons.menu_book_outlined, Icons.lock_outline,
    Icons.palette_outlined, Icons.headset_mic_outlined, Icons.help_outline,
    Icons.info_outline, Icons.settings_outlined,
  ];
  static const _keywords = [
    'name contact classes school profile', 'weights grading periods category percentages quizzes exams',
    'password account', 'dark light mode theme personalization', 'administrator',
    'scan scorebook review', 'app', 'preferences',
  ];
  late int _section = switch (widget.start) {
    TeacherMenuAction.appearance => 3,
    TeacherMenuAction.help => 5,
    _ => 0,
  };
  String _query = '';
  bool _indexOnly = false;
  bool _busy = false;

  void _select(int index) {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _section = index;
      _indexOnly = false;
    });
  }

  Widget _settings(BuildContext c, int section, bool dark) {
    final wide = MediaQuery.sizeOf(c).width >= 800;
    final indexOnly = !wide && _indexOnly;
    void back() {
      if (_busy) return;
      if (!wide && !indexOnly) {
        setState(() => _indexOnly = true);
      } else {
        Navigator.pop(c);
      }
    }

    Widget navigation() {
      bool matches(int i) => '${_labels[i]} ${_keywords[i]}'
          .toLowerCase().contains(_query);
      final groups = {
        'Account': [0, 2],
        'App': [7, 3, 1],
        'Help': [4, 5, 6],
      };
      return Material(
        color: CmTheme.cardSurface(c),
        child: Column(children: [
          ListTile(leading: const Icon(Icons.arrow_back),
              title: const Text('Back to app'), onTap: _busy ? null : () => Navigator.pop(c)),
          Padding(padding: const EdgeInsets.all(12), child: TextField(
            controller: _search,
            style: TextStyle(color: CmTheme.primaryInk(c)),
            decoration: InputDecoration(
              hintStyle: _muted(c),
              hintText: 'Search settings', prefixIcon: const Icon(Icons.search),
              isDense: true, filled: true, fillColor: CmTheme.fieldFill(c),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(CmTheme.radiusPill),
                  borderSide: BorderSide.none),
            ),
            onChanged: (v) => setState(() => _query = v.toLowerCase().trim()),
          )),
          Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            if (_query.isEmpty)
              ListTile(
                leading: CircleAvatar(radius: 16, backgroundColor: CmTheme.navy,
                  child: Text(_initials, style: const TextStyle(fontSize: 12, color: CmTheme.surfaceWhite))),
                title: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.north_east, size: 17),
                onTap: () => _select(0),
              ),
            if (!groups.values.expand((v) => v).any(matches))
              const Padding(padding: EdgeInsets.all(16), child: Text('No matching settings')),
            for (final group in groups.entries)
              if (group.value.any(matches)) ...[
                Padding(padding: const EdgeInsets.fromLTRB(14, 18, 8, 6),
                    child: Text(group.key, style: _muted(c))),
                for (final i in group.value.where(matches))
                  ListTile(
                    dense: true, selected: section == i,
                    selectedColor: CmTheme.primaryInk(c),
                    selectedTileColor: CmTheme.brandSoftFill(c),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CmTheme.radiusTile)),
                    leading: Icon(_icons[i], size: 20, color: CmTheme.primaryInk(c)),
                    title: Text(_labels[i], style: TextStyle(color: CmTheme.primaryInk(c), fontSize: 14)),
                    onTap: () => _select(i),
                  ),
              ],
          ])),
        ]),
      );
    }

    Widget detail() => ListView(
      key: ValueKey(section),
      padding: EdgeInsets.all(wide ? 40 : 18),
      children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 740),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_labels[section], style: _title(c, 24)),
            const SizedBox(height: 16),
            Divider(color: CmTheme.hairline(c)),
            const SizedBox(height: 12),
            if (section != 1 && _warning != null) Text(_warning!, style: _muted(c)),
            if (section == 7) ...[
              Text('Manage your teaching and display preferences.', style: _muted(c)),
              const SizedBox(height: 16),
              _card(c, [
                _row(c, _icons[3], _labels[3], 3, dark: dark),
                _row(c, _icons[1], _labels[1], 1,
                    subtitle: 'Category and grading-period weights'),
                _row(c, _icons[0], _labels[0], 0, subtitle: _name),
              ]),
            ] else if (section == 1)
              GradingPreferencesPanel(
                key: _gradingKey,
                onBusy: (value) { if (mounted) setState(() => _busy = value); },
              )
            else
              _SettingsForm(
                key: ValueKey(section), index: section, email: _email,
                values: {..._prefs, 'name': _name, 'dark': dark},
                save: _save,
                onBusy: (value) { if (mounted) setState(() => _busy = value); },
              ),
          ]),
        )),
      ],
    );

    return PopScope(
      canPop: !_busy && (wide || indexOnly),
      onPopInvokedWithResult: (didPop, _) { if (!didPop && !_busy) back(); },
      child: Scaffold(
        backgroundColor: CmTheme.pageBackground(c),
        appBar: wide || indexOnly ? null : AppBar(
          leading: IconButton(onPressed: _busy ? null : back,
            tooltip: 'All settings', icon: const Icon(Icons.arrow_back)),
          title: const Text('Settings'),
          actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(c),
              child: const Text('Back to app'))],
        ),
        body: SafeArea(child: wide
            ? Row(children: [
                SizedBox(width: 286, child: navigation()),
                VerticalDivider(width: 1, color: CmTheme.hairline(c)),
                Expanded(child: detail()),
              ])
            : indexOnly ? navigation() : detail()),
      ),
    );
  }

  final _gradingKey = GlobalKey();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: CmTheme.pageBackground(context),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _settings(context, _section, dark);
  }

  Widget _card(BuildContext c, List<Widget> rows) => Container(
    decoration: BoxDecoration(
      color: CmTheme.cardSurface(c),
      borderRadius: BorderRadius.circular(CmTheme.radiusCard),
      border: Border.all(color: CmTheme.hairline(c)),
      boxShadow: CmTheme.cardShadowFor(c),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Padding(padding: const EdgeInsets.all(8), child: Column(children: rows)),
    ),
  );

  Widget _row(BuildContext c, IconData icon, String title, int index,
      {String? subtitle, bool? dark}) {
    final compact = MediaQuery.sizeOf(c).width < 390;
    return InkWell(
      borderRadius: BorderRadius.circular(CmTheme.radiusTile),
      onTap: () => _select(index),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 12,
            vertical: 10),
        child: Row(children: [
            Container(width: 40, height: 40,
              decoration: BoxDecoration(color: CmTheme.fieldFill(c),
                borderRadius: BorderRadius.circular(CmTheme.radiusTile)),
              child: Icon(icon, size: 22, color: CmTheme.primaryInk(c))),
          SizedBox(width: compact ? 9 : 15),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: _title(c, 15.5)),
            if (subtitle != null) ...[
              const SizedBox(height: 3),
              Text(subtitle, style: _muted(c)),
            ],
          ])),
          if (dark != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: CmTheme.fieldFill(c),
                  borderRadius: BorderRadius.circular(CmTheme.radiusPill)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                    color: CmTheme.mutedInk(c), size: 17),
                if (!compact) Text(dark ? '  Dark' : '  Light', style: _muted(c)),
              ]),
            ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, color: CmTheme.mutedInk(c)),
        ]),
      ),
    );
  }
}


TextStyle _title(BuildContext c, double size) => TextStyle(
  fontFamily: CmTheme.fontFamily, fontSize: size,
  color: CmTheme.primaryInk(c), fontWeight: FontWeight.w700,
);

TextStyle _muted(BuildContext c) => TextStyle(
  fontFamily: CmTheme.fontFamily, fontSize: 13,
  color: CmTheme.mutedInk(c), fontWeight: FontWeight.w400,
);

class _SettingsForm extends StatefulWidget {
  const _SettingsForm({required this.index, super.key, required this.onBusy,
    required this.email, required this.values, required this.save});

  final int index;
  final ValueChanged<bool> onBusy;
  final String email;
  final Map<String, dynamic> values;
  final Future<void> Function(Map<String, dynamic>) save;

  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  final _form = GlobalKey<FormState>();
  final _edited = <String, String>{};
  late bool _dark = widget.values['dark'] == true;
  bool _busy = false;
  String? _error;

  Widget _field(String key, String label, {bool password = false}) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: TextFormField(
        enabled: !_busy,
        style: TextStyle(color: CmTheme.primaryInk(context)),
        initialValue: widget.values[key]?.toString() ?? '',
        obscureText: password, autocorrect: false, enableSuggestions: !password,
        decoration: InputDecoration(labelText: label, filled: true,
          fillColor: CmTheme.fieldFill(context),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(CmTheme.radiusField))),
        validator: (raw) {
          final value = raw?.trim() ?? '';
          if ((password || key == 'name') && value.isEmpty) return 'Required';
          return null;
        },
        onSaved: (raw) => _edited[key] = password ? raw! : raw!.trim(),
      ),
    );
  }

  List<Widget> _content() {
    switch (widget.index) {
      case 0:
        return [
          if (widget.email.isNotEmpty) Text(widget.email),
          Text('These details are local to this profile. School records and class assignments stay unchanged.',
              style: _muted(context)),
          _field('name', 'Display name'),
          _field('contact', 'Contact'),
          _field('school', 'School'),
          _field('classes', 'Classes'),
        ];
      case 2:
        return [
          Text('Profile preferences are stored on this device. Password changes go to your CheckMate account.',
              style: _muted(context)),
          _field('current', 'Current password', password: true),
          _field('next', 'New password', password: true),
          _field('confirm', 'Confirm new password', password: true),
        ];
      case 3:
        return [
          Text('Choose a theme for all CheckMate screens on this device.', style: _muted(context)),
          for (final dark in [false, true])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
              title: Text(dark ? 'Dark' : 'Light'),
              trailing: _dark == dark ? const Icon(Icons.check_circle, color: CmTheme.emeraldSuccess)
                  : const Icon(Icons.circle_outlined),
              onTap: _busy ? null : () => setState(() => _dark = dark),
            ),
        ];
      case 4:
        return [const Text('For sign-in or class assignment issues, contact your school administrator. Include your class code and the steps that caused the issue. Leave out passwords and student records.')];
      case 5:
        return [
          for (final guide in const {
            'Scan answer sheets': 'Open Scans and select a published exam. Keep the whole sheet in frame and use even lighting.',
            'Review results': 'Open the dashboard review queue. Check flagged answers and student IDs before finalizing.',
            'Find a scorebook': 'Open My Subjects, choose a subject, then open the section scorebook.',
          }.entries)
            ExpansionTile(title: Text(guide.key), children: [
              Padding(padding: const EdgeInsets.all(12), child: Text(guide.value)),
            ]),
        ];
      default:
        return [const Text('CheckMate helps teachers manage exams, scan answer sheets, review flagged responses and track results in section scorebooks.')];
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    final password = widget.index == 2;
    if (password) {
      String? issue;
      if (_edited['next']!.length < 8) {
        issue = 'Use at least 8 characters.';
      } else if (_edited['next'] != _edited['confirm']) {
        issue = 'Passwords do not match.';
      } else if (_edited['current'] == _edited['next']) {
        issue = 'Choose a different password.';
      }
      if (issue != null) {
        setState(() => _error = issue);
        return;
      }
    }
    widget.onBusy(true);
    setState(() { _busy = true; _error = null; });
    try {
      if (password) {
        final token = await AuthStorage.getToken();
        if (token == null || token.isEmpty) {
          if (mounted) setState(() => _error = 'Please sign in again.');
          return;
        }
        await ApiService.changePassword(token: token,
            currentPassword: _edited['current']!, newPassword: _edited['next']!);
      } else if (widget.index == 3) {
        await CmTheme.setDark(_dark);
      } else {
        await widget.save(Map<String, dynamic>.from(_edited));
      }
      if (mounted) {
        if (password) _form.currentState?.reset();
        FocusScope.of(context).unfocus();
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(password ? 'Password changed.' :
              widget.index != 3 && widget.email.isEmpty
                ? 'Updated for this visit.' : 'Saved on this device.')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = password
          ? 'Could not change password. Check your current password and connection.'
          : 'Could not save preferences on this device.');
    } finally {
      _edited.clear();
      if (mounted) {
        widget.onBusy(false);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.index < 4;
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ..._content(),
        if (_error != null) Text(_error!, style: TextStyle(color: CmTheme.dangerColor(context))),
        if (edit) ...[
          const SizedBox(height: 20),
          Align(alignment: Alignment.centerRight, child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? CmTheme.textPrimaryDark : CmTheme.navy,
              foregroundColor: Theme.of(context).brightness == Brightness.dark
                  ? CmTheme.backgroundDark : CmTheme.surfaceWhite,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CmTheme.radiusButton))),
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Saving…' : widget.index == 2 ? 'Change password' : 'Save'),
          )),
        ],
      ]),
    );
  }
}
