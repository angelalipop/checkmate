import '../services/teacher_settings_api.dart';
import 'my_subjects_screen.dart' show GradingPreferencesPanel;

import 'package:checkmate/theme/cm_theme.dart';
import 'package:checkmate/widgets/cm_sidebar.dart';
import 'package:flutter/material.dart';

enum TeacherMenuAction { profile, settings, appearance, help, logout }

Future<TeacherMenuAction?> showTeacherMenu(
  BuildContext context,
  String name,
  String? email,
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
      final width = (size.width - safe.horizontal - 24)
          .clamp(0.0, 316.0)
          .toDouble();
      final bottom = point.dy - safe.top >= 330
          ? size.height - point.dy + 6
          : safe.bottom + 8;
      final left = point.dx
          .clamp(safe.left + 8, size.width - width - safe.right - 8)
          .toDouble();
      void choose(TeacherMenuAction action) => Navigator.pop(c, action);
      Widget item(IconData icon, String label, TeacherMenuAction action) =>
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(CmTheme.radiusTile),
            ),
            leading: Icon(icon, color: CmTheme.primaryInk(c), size: 21),
            title: Text(
              label,
              style: TextStyle(fontSize: 15, color: CmTheme.primaryInk(c)),
            ),
            trailing: action == TeacherMenuAction.help
                ? Icon(Icons.chevron_right, color: CmTheme.mutedInk(c))
                : null,
            onTap: () => choose(action),
          );
      final divider = Divider(
        height: 14,
        thickness: 1,
        indent: 12,
        endIndent: 12,
        color: CmTheme.hairline(c),
      );
      return Stack(
        children: [
          Positioned(
            left: left,
            bottom: bottom,
            width: width,
            child: Container(
              constraints: BoxConstraints(
                maxHeight: size.height - bottom - safe.top - 8,
              ),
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: CircleAvatar(
                          radius: 17,
                          backgroundColor: CmTheme.navy,
                          child: Text(
                            name.trim().isEmpty
                                ? 'T'
                                : name
                                      .trim()
                                      .split(RegExp(r'\s+'))
                                      .take(2)
                                      .map((word) => word.characters.first)
                                      .join()
                                      .toUpperCase(),
                            style: const TextStyle(
                              fontSize: 13,
                              color: CmTheme.surfaceWhite,
                            ),
                          ),
                        ),
                        title: Text(
                          name,
                          style: _title(c, 15.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          email?.isNotEmpty == true ? email! : 'Teacher',
                          style: _muted(c),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => choose(TeacherMenuAction.profile),
                      ),
                      divider,
                      item(
                        Icons.tune,
                        'Personalization',
                        TeacherMenuAction.appearance,
                      ),
                      item(
                        Icons.person_outline,
                        'Profile',
                        TeacherMenuAction.profile,
                      ),
                      item(
                        Icons.settings_outlined,
                        'Settings',
                        TeacherMenuAction.settings,
                      ),
                      divider,
                      item(Icons.help_outline, 'Help', TeacherMenuAction.help),
                      item(Icons.logout, 'Log out', TeacherMenuAction.logout),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

enum SettingsTarget { scans, review, subjects }

enum _Page {
  account('Account', 'Account settings', Icons.person_outline),
  security('Account', 'Security and login', Icons.lock_outline),
  general('App', 'General', Icons.settings_outlined),
  appearance('App', 'Appearance', Icons.palette_outlined),
  grading('App', 'Grading preferences', Icons.menu_book_outlined),
  support('Help', 'Support', Icons.support),
  tutorials('Help', 'Help & tutorials', Icons.help_outline),
  about('Help', 'About CheckMate', Icons.info_outline);

  const _Page(this.group, this.title, this.icon);
  final String group, title;
  final IconData icon;
}

class SettingsSession {
  final displayName = ValueNotifier<String?>(null);
}

TextStyle _title(BuildContext c, double size) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: CmTheme.primaryInk(c),
);
TextStyle _muted(BuildContext c) =>
    TextStyle(fontSize: 13, height: 1.5, color: CmTheme.mutedInk(c));

class TeacherProfileHub extends StatefulWidget {
  const TeacherProfileHub({
    super.key,
    required this.name,
    this.email,
    this.start = TeacherMenuAction.settings,
    this.session,
    this.api = const TeacherSettingsApi(),
  });
  final TeacherSettingsApi api;
  final String name;
  final String? email;
  final TeacherMenuAction start;
  final SettingsSession? session;

  @override
  State<TeacherProfileHub> createState() => _SettingsState();
}

class _SettingsState extends State<TeacherProfileHub> {
  late final session = widget.session ?? SettingsSession();
  late _Page page = switch (widget.start) {
    TeacherMenuAction.appearance => _Page.appearance,
    TeacherMenuAction.help => _Page.tutorials,
    _ => _Page.account,
  };
  String get name => session.displayName.value ?? widget.name;
  final search = TextEditingController();
  final searchKey = GlobalKey();
  final shell = GlobalKey<ScaffoldState>();
  bool rail = false, saving = false;
  ThemeMode? pending;
  static const keys = ['first', 'middle', 'last'];
  final profile = List.generate(3, (_) => TextEditingController());
  Map<String, String> account = {};
  bool editing = false;
  final passwords = List.generate(3, (_) => TextEditingController());
  bool fetching = false, loaded = false, busy = false;
  String? failure;
  String years = '';
  bool get locked => saving || busy;

  @override
  void initState() {
    super.initState();
    if (page == _Page.account) loadProfile();
  }

  void choosePage(_Page next) {
    if (locked || page == next) return;
    for (final c in passwords) {
      c.clear();
    }
    setState(() => page = next);
    if ((next == _Page.account || next == _Page.general) &&
        !loaded &&
        !fetching) {
      loadProfile();
    }
  }

  void applyProfile(Map<String, String> data) {
    account = data;
    years = data['years'] ?? '';
    session.displayName.value = data['name'];
    editing = false;
    for (var i = 0; i < keys.length; i++) {
      profile[i].text = data[keys[i]] ?? '';
    }
  }

  Future<void> loadProfile() async {
    setState(() {
      fetching = true;
      failure = null;
    });
    try {
      final data = await widget.api.profile();
      if (!mounted) return;
      applyProfile(data);
      loaded = true;
    } catch (_) {
      failure =
          'Could not load your account. Check your connection and sign-in.';
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  static String titleCase(String input) {
    final out = StringBuffer();
    var startOfWord = true;

    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);

      if (" -'’.".contains(ch)) {
        out.write(ch);
        startOfWord = true;
      } else {
        out.write(startOfWord ? ch.toUpperCase() : ch.toLowerCase());
        startOfWord = false;
      }
    }

    return out.toString();
  }

  Future<void> saveProfile() async {
    if (locked || !editing || account['can_edit'] != 'true') return;
    final parts = profile
        .map((c) => titleCase(c.text.trim().replaceAll(RegExp(r'\s+'), ' ')))
        .toList();
    final corrected = parts.where((v) => v.isNotEmpty).join(' ');
    final original = account['name']!;
    if (parts.first.isEmpty || parts.last.isEmpty || corrected.length > 150) {
      feedback(
        'Enter first and last names. The full name must fit in 150 characters.',
      );
      return;
    }
    if (corrected == original.trim().replaceAll(RegExp(r'\s+'), ' ')) {
      feedback('Your registered name is unchanged.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Confirm your one-time correction'),
        scrollable: true,
        content: Text(
          'Current name\n$original\n\nCorrected name\n$corrected\n\nThis changes the admin record. Further corrections require an administrator. Your login email will stay the same.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            style: CmTheme.primaryButtonStyle,
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm correction'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy = true);
    try {
      final data = await widget.api.profile({
        'previous': original,
        'first': parts[0],
        'middle': parts[1],
        'last': parts[2],
      });
      if (!mounted) return;
      applyProfile(data);
      feedback('Registered name updated.');
    } on InvalidTeacherName {
      if (mounted) {
        feedback(
          'Check spelling and punctuation. Use at least two letters each for first and last names.',
        );
      }
    } catch (_) {
      if (!mounted) return;
      await loadProfile();
      if (mounted) {
        feedback('Check your current registered name before trying again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> updatePassword() async {
    if (locked) return;
    final current = passwords[0].text;
    final next = passwords[1].text;
    if (current.isEmpty ||
        next.length < 8 ||
        current == next ||
        passwords[2].text != next) {
      feedback(
        current.isEmpty
            ? 'Enter your current password.'
            : next.length < 8
            ? 'Use at least 8 characters.'
            : current == next
            ? 'Choose a different password.'
            : 'New passwords do not match.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    try {
      await widget.api.changePassword(current, next);
      if (!mounted) return;
      for (final c in passwords) {
        c.clear();
      }
      feedback('Password changed.');
    } catch (_) {
      if (mounted) {
        feedback(
          'Could not confirm the change. Check your current password and connection.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final c in [search, ...profile, ...passwords]) {
      c.dispose();
    }
    if (widget.session == null) session.displayName.dispose();
    super.dispose();
  }

  Color get ink => CmTheme.primaryInk(context);
  Color get line => CmTheme.hairline(context);
  Color get surface => CmTheme.cardSurface(context);
  Color get fill => CmTheme.fieldFill(context);
  static const white = CmTheme.surfaceWhite;
  static const gap = SizedBox(height: 20);
  static const space = SizedBox(width: 12);
  BorderRadius radius(double r) => BorderRadius.circular(r);
  Widget stack(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );
  Widget note(String s) => Text(s, style: _muted(context));
  Widget heading(String s) => Text(s, style: _title(context, 16));
  Widget pair(Widget a, Widget b, {double min = 600}) => LayoutBuilder(
    builder: (_, box) => box.maxWidth < min
        ? stack([a, gap, b])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              space,
              Expanded(child: b),
            ],
          ),
  );
  Widget panel(Widget child, {bool selected = false}) => Container(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 15 : 24),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: radius(CmTheme.radiusCard),
      border: Border.all(
        color: selected ? CmTheme.brandStroke(context) : line,
        width: selected ? 2 : 1,
      ),
      boxShadow: CmTheme.cardShadowFor(context),
    ),
    child: child,
  );
  Widget tile(Widget child, {Color? accent}) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: accent?.withValues(alpha: .12) ?? fill,
      border: Border.all(color: accent ?? line),
      borderRadius: radius(CmTheme.radiusTile),
    ),
    child: child,
  );
  void feedback(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(CmTheme.feedbackSnackBar(text));
  }

  Widget sidebar(bool small, bool narrow) {
    final query = narrow ? '' : search.text.toLowerCase().trim();
    final matches = _Page.values.where(
      (p) =>
          p.title.toLowerCase().contains(query) ||
          p.group.toLowerCase().contains(query),
    );
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first)
        .join()
        .toUpperCase();
    final divider = Divider(color: CmTheme.sidebarDivider, height: 22);
    Widget nav(
      IconData icon,
      String label,
      VoidCallback action, {
      bool active = false,
    }) {
      final item = Material(
        color: active ? CmTheme.sidebarSelectionOverlay : CmTheme.transparent,
        borderRadius: radius(CmTheme.radiusTile),
        child: InkWell(
          onTap: action,
          borderRadius: radius(CmTheme.radiusTile),
          hoverColor: CmTheme.sidebarActiveSurface,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: narrow
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (!narrow) space,
                Icon(icon, size: 21, color: white),
                if (!narrow) ...[
                  space,
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        color: white,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (active)
                    const Icon(Icons.chevron_right, color: white, size: 18),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          excludeSemantics: true,
          child: narrow ? Tooltip(message: label, child: item) : item,
        ),
      );
    }

    final outline = OutlineInputBorder(
      borderRadius: radius(CmTheme.radiusField),
      borderSide: BorderSide(color: CmTheme.sidebarDivider),
    );
    final footer = [
      divider,
      Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: CmTheme.sidebarSelectionOverlay,
            child: Text(
              initials,
              style: const TextStyle(color: white, fontSize: 13),
            ),
          ),
          if (!narrow) ...[
            space,
            Expanded(
              child: stack([
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Instructor',
                  style: TextStyle(
                    color: CmTheme.sidebarSecondaryText,
                    fontSize: 12,
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
      nav(Icons.arrow_back, 'Back to app', () {
        if (locked) return;
        if (small) shell.currentState?.closeDrawer();
        Navigator.of(context).pop();
      }),
    ];
    return Material(
      color: CmTheme.navy,
      child: Container(
        foregroundDecoration: BoxDecoration(
          border: Border(right: BorderSide(color: CmTheme.sidebarDivider)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: LayoutBuilder(
          builder: (_, bounds) {
            final compact =
                bounds.maxHeight < 500 ||
                MediaQuery.textScalerOf(context).scale(14) > 20;
            final header = [
              CmSidebarHeader(
                portal: 'TEACHER PORTAL · SETTINGS',
                collapsed: !small && rail,
                drawer: small,
                onToggle: () {
                  if (small) {
                    shell.currentState?.closeDrawer();
                  } else {
                    setState(() => rail = !rail);
                  }
                },
              ),
              Divider(color: CmTheme.sidebarDivider, height: 24),
              if (!narrow)
                TextField(
                  key: searchKey,
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  cursorColor: white,
                  style: const TextStyle(color: white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search settings',
                    hintStyle: TextStyle(color: CmTheme.sidebarSecondaryText),
                    prefixIcon: const Icon(
                      Icons.search,
                      color: white,
                      size: 19,
                    ),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, color: white),
                            tooltip: 'Clear search',
                            onPressed: () => setState(search.clear),
                          ),
                    filled: true,
                    fillColor: CmTheme.sidebarSelectionOverlay,
                    enabledBorder: outline,
                    focusedBorder: outline.copyWith(
                      borderSide: const BorderSide(color: white),
                    ),
                  ),
                ),
            ];
            return Column(
              children: [
                if (!compact) ...header,
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      if (compact) ...header,
                      if (matches.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'No matching settings',
                            style: TextStyle(color: white),
                          ),
                        ),
                      for (final group in ['Account', 'App', 'Help'])
                        if (matches.any((p) => p.group == group)) ...[
                          if (!narrow)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 22, 0, 6),
                              child: Text(
                                group.toUpperCase(),
                                style: TextStyle(
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  color: CmTheme.sidebarSecondaryText,
                                ),
                              ),
                            ),
                          for (final p in matches.where(
                            (p) => p.group == group,
                          ))
                            nav(p.icon, p.title, () {
                              FocusScope.of(context).unfocus();
                              choosePage(p);
                              if (small) shell.currentState?.closeDrawer();
                            }, active: page == p),
                        ],
                      if (compact) ...footer,
                    ],
                  ),
                ),
                if (!compact) ...footer,
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 900;
    return PopScope(
      canPop: !locked,
      child: Scaffold(
        key: shell,
        backgroundColor: CmTheme.pageBackground(context),
        drawerScrimColor: CmTheme.dialogBackdrop,
        drawer: small
            ? Drawer(
                width: (MediaQuery.sizeOf(context).width * .85)
                    .clamp(0.0, 300.0)
                    .toDouble(),
                backgroundColor: CmTheme.navy,
                child: SafeArea(child: sidebar(true, false)),
              )
            : null,
        body: SafeArea(
          child: Row(
            children: [
              if (!small)
                CmSidebarFrame(
                  collapsed: rail,
                  child: LayoutBuilder(
                    builder: (_, box) => sidebar(false, box.maxWidth <= 180),
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          if (small)
                            IconButton(
                              tooltip: 'Toggle settings menu',
                              color: ink,
                              icon: const Icon(Icons.menu),
                              onPressed: () => shell.currentState?.openDrawer(),
                            ),
                          Expanded(
                            child: stack([
                              heading(page.title),
                              note('Settings'),
                            ]),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: line),
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey(page),
                        padding: EdgeInsets.all(small ? 16 : 32),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1120),
                            child: stack([
                              Text(
                                'CHECKMATE SETTINGS',
                                style: _muted(context).copyWith(
                                  fontSize: 11,
                                  letterSpacing: 1.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(page.title, style: _title(context, 28)),
                              Divider(height: 46, color: line),
                              content(),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration input(String hint, {String? suffix}) {
    final border = OutlineInputBorder(
      borderRadius: radius(CmTheme.radiusField),
      borderSide: BorderSide(color: CmTheme.brandStroke(context)),
    );
    return InputDecoration(
      hintText: hint,
      hintStyle: _muted(context),
      suffixText: suffix,
      suffixStyle: _muted(context),
      filled: true,
      fillColor: fill,
      enabledBorder: border,
      disabledBorder: border,
      isDense: true,
      contentPadding: const EdgeInsets.all(13),
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: ink, width: 1.5),
      ),
    );
  }

  Widget actions(String label, VoidCallback? save, {VoidCallback? cancel}) =>
      stack([
        Divider(height: 40, color: line),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 12,
          runSpacing: 8,
          children: [
            if (cancel != null)
              OutlinedButton(
                onPressed: cancel,
                style: OutlinedButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: const Size(100, 44),
                  side: BorderSide(color: CmTheme.brandStroke(context)),
                  shape: RoundedRectangleBorder(
                    borderRadius: radius(CmTheme.radiusButton),
                  ),
                ),
                child: const Text('Cancel'),
              ),
            FilledButton(
              onPressed: save,
              style: CmTheme.primaryButtonStyle.copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(120, 44)),
              ),
              child: Text(label),
            ),
          ],
        ),
      ]);

  Widget field(String label, int index, String hint, {bool password = false}) =>
      stack([
        Text(label, style: _title(context, 14)),
        const SizedBox(height: 5),
        TextField(
          key: ValueKey(label),
          controller: password ? passwords[index] : profile[index],
          enabled: !locked,
          obscureText: password,
          autocorrect: false,
          enableSuggestions: !password,
          maxLength: password ? null : 50,
          keyboardType: password
              ? TextInputType.visiblePassword
              : TextInputType.name,
          style: TextStyle(color: ink),
          decoration: input(hint).copyWith(counterText: ''),
        ),
      ]);

  Widget notice(String message, IconData icon, {Color? accent}) => tile(
    Row(
      children: [
        Icon(icon, color: accent ?? CmTheme.mutedInk(context)),
        space,
        Expanded(
          child: accent == null
              ? note(message)
              : Text(message, style: TextStyle(color: ink)),
        ),
      ],
    ),
    accent: accent,
  );

  Widget info(IconData icon, String title, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: CmTheme.amberWarning.withValues(alpha: .16),
          borderRadius: radius(CmTheme.radiusTile),
        ),
        child: Icon(icon, color: ink),
      ),
      space,
      Expanded(
        child: stack([heading(title), const SizedBox(height: 8), note(text)]),
      ),
    ],
  );

  Widget detail(String label, String key) {
    final value = account[key]?.trim() ?? '';
    return stack([
      Text(label, style: _title(context, 14)),
      const SizedBox(height: 6),
      tile(
        SelectableText(
          value.isEmpty ? 'Not provided by admin' : value,
          style: TextStyle(
            color: value.isEmpty ? CmTheme.mutedInk(context) : ink,
          ),
        ),
      ),
    ]);
  }

  Widget accountPanel() {
    if (fetching) return panel(const LinearProgressIndicator());
    if (failure != null || !loaded) {
      return panel(
        stack([
          note(failure ?? 'Could not load account.'),
          TextButton(onPressed: loadProfile, child: const Text('Retry')),
        ]),
      );
    }
    final allowed = account['can_edit'] == 'true';
    return panel(
      stack([
        notice(
          allowed
              ? 'Your administrator supplied these details. You can correct a misspelling in your registered name once. The correction will also appear in the admin record.'
              : 'Your one-time correction has been used. Contact your administrator for further changes.',
          allowed ? Icons.info_outline : Icons.lock_outline,
        ),
        gap,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: detail('Registered Name', 'name')),
            if (allowed && !editing) ...[
              space,
              TextButton.icon(
                onPressed: locked ? null : () => setState(() => editing = true),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('Edit once'),
              ),
            ],
          ],
        ),
        if (editing) ...[
          gap,
          pair(
            field('First name', 0, 'First name'),
            field('Middle name', 1, 'Optional'),
          ),
          gap,
          field('Last name', 2, 'Last name'),
          actions(
            busy ? 'Saving…' : 'Save changes',
            locked ? null : saveProfile,
            cancel: locked ? null : () => setState(() => applyProfile(account)),
          ),
        ],
        gap,
        if (account['is_test_account'] == 'true') ...[
          detail('Test account login', 'email'),
          note(
            'Email recovery is disabled for this test account. You can change your password under Security and login.',
          ),
        ] else
          detail('STI Email', 'sti_email'),
        gap,
        pair(
          detail('STI Branch', 'sti_branch'),
          detail('Department', 'department'),
        ),
      ]),
    );
  }

  Widget content() => switch (page) {
    _Page.account => accountPanel(),
    _Page.security => panel(
      stack([
        notice(
          'Enter your current CheckMate password and choose a different password of at least 8 characters.',
          Icons.lock_outline,
        ),
        gap,
        field('Current password', 0, 'Enter current password', password: true),
        gap,
        field('New password', 1, 'Enter new password', password: true),
        gap,
        field('Confirm new password', 2, 'Repeat new password', password: true),
        actions(
          busy ? 'Please wait…' : 'Change password',
          locked ? null : updatePassword,
        ),
      ]),
    ),
    _Page.general => panel(
      stack([
        info(
          Icons.settings_outlined,
          'Academic defaults',
          'School years come from your assigned classes. The term follows the subject selected for an assessment.',
        ),
        if (failure != null) ...[
          gap,
          note(failure!),
          TextButton(onPressed: loadProfile, child: const Text('Retry')),
        ] else ...[
          gap,
          pair(
            tile(
              stack([
                note('Assigned school years'),
                heading(
                  fetching
                      ? 'Loading…'
                      : years.isEmpty
                      ? 'No school year assigned'
                      : years,
                ),
              ]),
            ),
            tile(
              stack([
                note('School term'),
                heading('Set by the selected subject'),
              ]),
            ),
          ),
        ],
      ]),
    ),
    _Page.appearance => ValueListenableBuilder<ThemeMode>(
      valueListenable: CmTheme.appearance,
      builder: (_, mode, child) {
        final selectedMode = pending ?? mode;
        return panel(
          stack([
            note('Choose a theme for CheckMate on this device.'),
            gap,
            pair(
              choice(
                ThemeMode.light,
                selectedMode,
                Icons.light_mode_outlined,
                'Light',
                'Clean navy on slate white',
              ),
              choice(
                ThemeMode.dark,
                selectedMode,
                Icons.dark_mode_outlined,
                'Dark',
                'Deep midnight navy with soft contrast',
              ),
            ),
            actions(
              'Save',
              saving
                  ? null
                  : () async {
                      setState(() => saving = true);
                      try {
                        await CmTheme.setDark(selectedMode == ThemeMode.dark);
                        if (mounted) {
                          pending = null;
                          feedback('Appearance saved.');
                        }
                      } catch (_) {
                        if (mounted) {
                          feedback('Could not save appearance. Try again.');
                        }
                      } finally {
                        if (mounted) setState(() => saving = false);
                      }
                    },
            ),
          ]),
        );
      },
    ),
    _Page.grading => GradingPreferencesPanel(
      onBusy: (value) {
        if (mounted) setState(() => busy = value);
      },
    ),
    _Page.support => panel(
      info(
        Icons.support,
        'Need a hand?',
        'For sign-in or class assignment issues, contact your school administrator. Include your class code and the steps that caused the issue. Leave out passwords and student records.',
      ),
    ),
    _Page.tutorials => panel(
      stack([
        tutorial(
          'Scan answer sheets',
          'Open Scans and select a published exam. Keep the whole sheet in frame and use even lighting.',
          'Open Scans',
          SettingsTarget.scans,
        ),
        tutorial(
          'Review results',
          'Open the dashboard review queue. Check flagged answers and student IDs before finalizing.',
          'Open review queue',
          SettingsTarget.review,
        ),
        tutorial(
          'Find a scorebook',
          'Open My Subjects, choose a subject, then open the section scorebook.',
          'Open My Subjects',
          SettingsTarget.subjects,
        ),
      ]),
    ),
    _Page.about => panel(
      stack([
        info(
          Icons.menu_book_outlined,
          'CheckMate Teacher Portal',
          'CheckMate helps teachers manage assessments, process answer sheets, review flagged responses, and track results in section scorebooks.',
        ),
      ]),
    ),
  };

  Widget choice(
    ThemeMode mode,
    ThemeMode selectedMode,
    IconData icon,
    String title,
    String text,
  ) {
    final active = mode == selectedMode;
    return Semantics(
      checked: active,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        borderRadius: radius(CmTheme.radiusCard),
        onTap: saving ? null : () => setState(() => pending = mode),
        child: panel(
          Row(
            children: [
              Icon(icon, color: ink),
              space,
              Expanded(child: stack([heading(title), note(text)])),
              if (active)
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: CmTheme.successColor(context),
                    borderRadius: radius(CmTheme.radiusPill),
                  ),
                  child: const Icon(Icons.check, color: CmTheme.navy, size: 16),
                )
              else
                Icon(Icons.circle_outlined, color: CmTheme.mutedInk(context)),
            ],
          ),
          selected: active,
        ),
      ),
    );
  }

  Widget tutorial(
    String title,
    String copy,
    String label,
    SettingsTarget target,
  ) {
    final shape = RoundedRectangleBorder(
      borderRadius: radius(CmTheme.radiusTile),
    );
    return stack([
      ExpansionTile(
        title: heading(title),
        shape: shape,
        collapsedShape: shape,
        backgroundColor: surface,
        collapsedBackgroundColor: surface,
        iconColor: ink,
        collapsedIconColor: ink,
        childrenPadding: const EdgeInsets.all(16),
        children: [
          stack([
            note(copy),
            gap,
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                style: CmTheme.primaryButtonStyle,
                onPressed: () => Navigator.of(context).pop(target),
                child: Text(label),
              ),
            ),
          ]),
        ],
      ),
      Divider(height: 1, color: line),
    ]);
  }
}
