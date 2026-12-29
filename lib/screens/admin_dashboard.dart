import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:checkmate/theme/cm_theme.dart';
import 'package:checkmate/widgets/cm_sidebar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/school_calendar.dart';
import '../services/school_period.dart';
import 'school_dashboard.dart';
import '../services/auth_storage.dart';
import 'academic_management_screen.dart';
import 'sections_screen.dart';
import 'login_screen.dart' show LoginScreen;
import 'teachers_admin_screen.dart';

// =============================================================
// CheckMate — Admin app shell + Dashboard home
//
// AdminShell wraps every admin screen:
//   Desktop  (>= 900):  navy sidebar (256px) that collapses to an
//                       80px icon rail. Collapse state persists while
//                       navigating (kept in a shared notifier).
//   Tablet / phone:     navy top bar (hamburger + logo) and a
//                       full-height overlay drawer. Closes via the close
//                       button, backdrop tap, Escape, or after navigating.
//
// Module screens (Teachers, Classes, ...) are NOT modified. They are
// simply wrapped by AdminShell when pushed.
const double _kDesktop = 900;

/// Persists the sidebar collapse state across admin screens.
final ValueNotifier<bool> _sidebarCollapsed = ValueNotifier<bool>(false);

/// without popping past it (which previously landed on the login screen).
Route<dynamic>? _adminDashboardRoute;

/// Lets the shell ask the dashboard to refresh its counts.
VoidCallback? _refreshDashboard;

// =============================================================
// SIGNED-IN USER (shown at the bottom of the navigation panel)
// =============================================================

class _AdminIdentity {
  static String? name;
  static String? email;
  static bool _loaded = false;

  /// Reads name/email from the stored JWT payload (no network call).
  static Future<void> load() async {
    if (_loaded) return;
    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) return;

      final parts = token.split('.');
      if (parts.length != 3) return;

      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );

      final decoded = jsonDecode(payload);

      if (decoded is Map) {
        final source = decoded['user'] is Map
            ? decoded['user'] as Map
            : decoded;

        final n = (source['name'] ?? source['full_name'] ?? source['username'])
            ?.toString();
        final e = source['email']?.toString();
        if (n != null && n.isNotEmpty) name = n;
        if (e != null && e.isNotEmpty) email = e;
      }
      _loaded = true;
    } catch (_) {
      // Fall back to defaults.
    }
  }

  static void reset() {
    name = null;
    email = null;
    _loaded = false;
  }

  static String initials(String n) {
    final parts = n
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();

    if (parts.isEmpty) return 'AD';
    if (parts.length == 1) {
      return parts[0].substring(0, math.min(2, parts[0].length)).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
}

// =============================================================
// THEME TOKENS (light + dark). All colors in this file come from here.
// =============================================================

class _Tk {
  const _Tk._(this.dark);
  final bool dark;

  factory _Tk.of(BuildContext context) =>
      _Tk._(Theme.of(context).brightness == Brightness.dark);

  Color get bg => dark ? CmTheme.backgroundDark : CmTheme.background;
  Color get surface => dark ? CmTheme.surfaceDark : CmTheme.surfaceWhite;
  Color get border => dark ? CmTheme.hairlineDividerDark : CmTheme.lineBorder;
  Color get text => dark ? CmTheme.background : CmTheme.navy;

  /// Deep navy for the sidebar / top bar.
  Color get navy => CmTheme.navy;
  Color get amber => CmTheme.amberWarning;
}

// =============================================================
// DESTINATIONS
// =============================================================

enum AdminPage {
  dashboard('Dashboard', Icons.space_dashboard_outlined),
  teachers('Teachers', Icons.people_outline),
  classes('Sections', Icons.menu_book_outlined),
  academic('Academic Management', Icons.account_balance_outlined);

  const AdminPage(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Items shown in the navigation panel.
const List<AdminPage> _navPages = [
  AdminPage.dashboard,
  AdminPage.teachers,
  AdminPage.classes,
  AdminPage.academic,
];

Widget? _screenFor(AdminPage page) {
  switch (page) {
    case AdminPage.classes:
      return const SectionsScreen();
    case AdminPage.teachers:
      return const TeachersScreen();
    case AdminPage.academic:
      return const AcademicManagementScreen();
    default:
      return null; // dashboard
  }
}

Route<void> _shellRoute(AdminPage page, Widget screen) {
  return MaterialPageRoute<void>(
    builder: (_) => _ModuleShell(page: page, child: screen),
  );
}

Future<void> _performLogout(BuildContext context) async {
  await AuthStorage.deleteToken();
  _AdminIdentity.reset();
  if (!context.mounted) return;
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (route) => false,
  );
}

void _soon(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$what is coming soon.')));
}

/// Wraps an existing, unmodified module screen with the shared shell.
class _ModuleShell extends StatelessWidget {
  const _ModuleShell({required this.page, required this.child});

  final AdminPage page;
  final Widget child;

  void _select(BuildContext context, AdminPage target) {
    if (target == page) return;

    if (target == AdminPage.dashboard) {
      // Return to the dashboard route itself — never pop past it.
      final dashboard = _adminDashboardRoute;
      if (dashboard != null) {
        Navigator.of(context).popUntil((route) => route == dashboard);
      } else {
        Navigator.of(context).pop();
      }
      _refreshDashboard?.call();
      return;
    }

    final screen = _screenFor(target);
    if (screen == null) {
      _soon(context, target.label);
      return;
    }

    Navigator.of(context).pushReplacement(_shellRoute(target, screen));
  }

  @override
  Widget build(BuildContext context) {
    return AdminShell(
      current: page,
      onSelect: (p) => _select(context, p),
      onLogout: () => _performLogout(context),
      child: child,
    );
  }
}

// =============================================================
// APP SHELL
// =============================================================

class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.current,
    required this.onSelect,
    required this.onLogout,
    required this.child,
    this.desktopHeader,
    this.mobileActions = const [],
  });

  final AdminPage current;
  final ValueChanged<AdminPage> onSelect;
  final VoidCallback onLogout;
  final Widget child;

  /// Optional bar shown above the content on desktop (dashboard only).
  final Widget? desktopHeader;

  /// Optional actions on the right of the mobile top bar.
  final List<Widget> mobileActions;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  bool _drawerOpen = false;

  @override
  void initState() {
    super.initState();
    _AdminIdentity.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openDrawer() => setState(() => _drawerOpen = true);

  void _closeDrawer() {
    if (_drawerOpen) setState(() => _drawerOpen = false);
  }

  void _select(AdminPage page) {
    _closeDrawer(); // always close after navigating
    widget.onSelect(page);
  }

  @override
  Widget build(BuildContext context) {
    final tk = _Tk.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;

        // ---------- Desktop ----------
        if (w >= _kDesktop) {
          return Scaffold(
            backgroundColor: tk.bg,
            body: Row(
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: _sidebarCollapsed,
                  builder: (context, collapsed, _) {
                    return CmSidebarFrame(
                      collapsed: collapsed,
                      child: _Sidebar(
                        current: widget.current,
                        onSelect: _select,
                        onLogout: widget.onLogout,
                        userName: _AdminIdentity.name ?? 'Administrator',
                        userEmail: _AdminIdentity.email,
                        collapsed: collapsed,
                        onToggle: () => _sidebarCollapsed.value = !collapsed,
                      ),
                    );
                  },
                ),
                Expanded(
                  child: Column(
                    children: [
                      if (widget.desktopHeader != null) widget.desktopHeader!,
                      Expanded(child: widget.child),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // ---------- Tablet / phone ----------
        return Scaffold(
          backgroundColor: tk.bg,
          body: Stack(
            children: [
              Column(
                children: [
                  _MobileTopBar(
                    onMenu: _openDrawer,
                    actions: widget.mobileActions,
                  ),
                  Expanded(child: widget.child),
                ],
              ),
              if (_drawerOpen) _buildDrawer(w),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDrawer(double screenWidth) {
    final tk = _Tk.of(context);
    final drawerWidth = math.min(300.0, screenWidth * 0.85);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _closeDrawer,
      },
      child: Focus(
        autofocus: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) {
            return Stack(
              children: [
                // Dimmed backdrop — tap to close.
                Positioned.fill(
                  child: Semantics(
                    button: true,
                    label: 'Close navigation menu',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _closeDrawer,
                      child: ColoredBox(color: CmTheme.navigationBackdrop(t)),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: -drawerWidth * (1 - t),
                  width: drawerWidth,
                  child: child!,
                ),
              ],
            );
          },
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            namesRoute: true,
            label: 'Navigation drawer',
            child: Material(
              color: tk.navy,
              elevation: 16,
              child: SafeArea(
                child: _Sidebar(
                  current: widget.current,
                  onSelect: _select,
                  onLogout: () {
                    _closeDrawer();
                    widget.onLogout();
                  },
                  userName: _AdminIdentity.name ?? 'Administrator',
                  userEmail: _AdminIdentity.email,
                  onClose: _closeDrawer,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================
// MOBILE TOP BAR
// =============================================================

class _MobileTopBar extends StatelessWidget {
  const _MobileTopBar({required this.onMenu, required this.actions});

  final VoidCallback onMenu;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tk = _Tk.of(context);

    return Material(
      color: tk.navy,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Open navigation menu',
                icon: const Icon(Icons.menu, color: CmTheme.surfaceWhite),
                onPressed: onMenu,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Image.asset(
                    'assets/transparent_logo1.png',
                    height: 44,
                    fit: BoxFit.contain,
                    alignment: Alignment.centerLeft,
                    cacheHeight: 132,
                    errorBuilder: (context, error, stackTrace) => const Text(
                      'CheckMate',
                      style: TextStyle(
                        color: CmTheme.surfaceWhite,
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ),
              ),
              ...actions,
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================
// SIDEBAR
// =============================================================

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.current,
    required this.onSelect,
    required this.onLogout,
    required this.userName,
    this.userEmail,
    this.collapsed = false,
    this.onToggle,
    this.onClose,
  });

  final AdminPage current;
  final ValueChanged<AdminPage> onSelect;
  final VoidCallback onLogout;
  final String userName;
  final String? userEmail;
  final bool collapsed;
  final VoidCallback? onToggle;
  final VoidCallback? onClose; // non-null => drawer mode

  @override
  Widget build(BuildContext context) {
    final tk = _Tk.of(context);

    return Container(
      color: tk.navy,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Hide labels while the width animation is still narrow.
          final showLabels = constraints.maxWidth > 180;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              showLabels ? 12 : 12,
              16,
              showLabels ? 12 : 12,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CmSidebarHeader(
                  portal: 'ADMIN PORTAL',
                  collapsed: collapsed,
                  drawer: onClose != null,
                  onToggle: onClose ?? onToggle!,
                ),
                Divider(color: CmTheme.sidebarDivider, height: 24),
                Expanded(
                  child: ListView(
                    children: [
                      for (final p in _navPages)
                        _SidebarItem(
                          icon: p.icon,
                          label: p.label,
                          active: p == current,
                          showLabel: showLabels,
                          onTap: () => onSelect(p),
                        ),
                    ],
                  ),
                ),
                Divider(color: CmTheme.sidebarDivider, height: 20),
                _userCard(context, tk, showLabels),
                const SizedBox(height: 4),
                _SidebarItem(
                  icon: Icons.logout,
                  label: 'Log out',
                  active: false,
                  showLabel: showLabels,
                  onTap: onLogout,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _userCard(BuildContext context, _Tk tk, bool showLabels) {
    final avatar = CircleAvatar(
      radius: 16,
      backgroundColor: CmTheme.lineBorder,
      child: Text(
        _AdminIdentity.initials(userName),
        style: const TextStyle(
          color: CmTheme.navy,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    final email = userEmail;

    final content = InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _soon(context, 'Profile'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          mainAxisAlignment: showLabels
              ? MainAxisAlignment.start
              : MainAxisAlignment.center,
          children: [
            avatar,
            if (showLabels) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CmTheme.surfaceWhite,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (email != null && email.isNotEmpty)
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: CmTheme.sidebarSecondaryText,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Material(
      color: CmTheme.transparent,
      child: showLabels ? content : Tooltip(message: userName, child: content),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.showLabel,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? CmTheme.surfaceWhite : CmTheme.mutedOnNavy;

    final item = Material(
      color: active ? CmTheme.sidebarSelectionOverlay : CmTheme.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: showLabel
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              if (showLabel) const SizedBox(width: 12),
              Icon(icon, color: fg, size: 21),
              if (showLabel) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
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
        child: showLabel ? item : Tooltip(message: label, child: item),
      ),
    );
  }
}

// =============================================================
// DASHBOARD (home) — same data loading and navigation as before
// =============================================================

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key, this.adminName = 'Admin', this.adminEmail});

  final String adminName;

  /// Optional. Shown under the name in the navigation panel. If omitted,
  /// it is read from the stored login token when available.
  final String? adminEmail;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> with WidgetsBindingObserver {
  final _calendar = CalendarController();
  Timer? _timer;
  Route<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    if (widget.adminEmail != null && widget.adminEmail!.isNotEmpty) {
      _AdminIdentity.email = widget.adminEmail;
    }
    SchoolPeriod.clear();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_route?.isCurrent == true && !_calendar.busy) {
        _calendar.refresh(silent: true);
      }
    });
    _refreshDashboard = _loadData;
    _loadData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _adminDashboardRoute = _route;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _calendar.dispose();
    if (_adminDashboardRoute == _route) _adminDashboardRoute = null;
    if (_refreshDashboard == _loadData) _refreshDashboard = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _route?.isCurrent == true) {
      _calendar.refresh(silent: true);
    }
  }

  Future<void> _loadData() => _calendar.refresh();

  Future<void> _logout() => _performLogout(context);

  Future<void> _open(AdminPage page) async {
    if (page == AdminPage.dashboard) return;
    final screen = _screenFor(page);
    if (screen == null) {
      _soon(context, page.label);
      return;
    }

    await Navigator.push(context, _shellRoute(page, screen));

    // Refresh counts after returning (something may have been added).
    if (mounted) _loadData();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _calendar,
      builder: (context, _) => AdminShell(
        current: AdminPage.dashboard,
        onSelect: _open,
        onLogout: _logout,
        desktopHeader: SchoolHeader(_calendar, bell: const _NotificationBell()),
        mobileActions: const [
          AppearanceButton(onDark: true),
          _NotificationBell(onDark: true),
        ],
        child: SchoolDashboard(
          _calendar,
          onOpen: (target) => _open(switch (target) {
            CalendarDestination.teachers => AdminPage.teachers,
            CalendarDestination.sections => AdminPage.classes,
            CalendarDestination.academic => AdminPage.academic,
          }),
        ),
      ),
    );
  }
}

class _NotificationBell extends StatelessWidget {
  const _NotificationBell({this.onDark = false});
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final tk = _Tk.of(context);

    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => _soon(context, 'Notifications'),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(
            Icons.notifications_none,
            color: onDark ? CmTheme.surfaceWhite : tk.text,
          ),
          Positioned(
            right: -1,
            top: -1,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: tk.amber,
                shape: BoxShape.circle,
                border: Border.all(
                  color: onDark ? tk.navy : tk.surface,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
