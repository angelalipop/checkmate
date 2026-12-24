import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';

/// Used only in the desktop row. Mobile drawers keep their own width.
class CmSidebarFrame extends StatelessWidget {
  const CmSidebarFrame({
    super.key,
    required this.collapsed,
    required this.child,
  });

  final bool collapsed;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    width: collapsed ? 80 : 256,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    child: child,
  );
}

class CmSidebarHeader extends StatefulWidget {
  const CmSidebarHeader({
    super.key,
    required this.portal,
    required this.collapsed,
    required this.onToggle,
    this.drawer = false,
  });

  final String portal;
  final bool collapsed;
  final VoidCallback onToggle;
  final bool drawer;

  @override
  State<CmSidebarHeader> createState() => _CmSidebarHeaderState();
}

class _CmSidebarHeaderState extends State<CmSidebarHeader> {
  bool hovered = false;
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    const white = CmTheme.surfaceWhite;
    final opening = widget.collapsed;
    final reveal = hovered || focused;
    final label = widget.drawer
        ? 'Close navigation menu'
        : opening
        ? 'Open sidebar'
        : 'Close sidebar';
    final radius = BorderRadius.circular(CmTheme.radiusTile);
    final speed = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 110);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 60,
          child: Row(
            children: [
              Expanded(
                child: AnimatedOpacity(
                  opacity: opening ? 0 : 1,
                  duration: speed,
                  // Reveal the wordmark at a fixed scale as the panel widens.
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minWidth: 176,
                      maxWidth: 176,
                      minHeight: 60,
                      maxHeight: 60,
                      child: Image.asset(
                        'assets/dashboard_logo.png',
                        height: 60,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        cacheWidth: 600,
                        excludeFromSemantics: opening,
                        semanticLabel: opening ? null : 'CheckMate',
                        errorBuilder: (_, _, _) => const FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'CheckMate',
                            style: TextStyle(
                              color: white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: label,
                excludeFromSemantics: true,
                waitDuration: const Duration(milliseconds: 300),
                child: Semantics(
                  label: label,
                  button: true,
                  child: Material(
                    color: reveal
                        ? CmTheme.sidebarSelectionOverlay
                        : CmTheme.transparent,
                    borderRadius: radius,
                    child: InkWell(
                      borderRadius: radius,
                      onTap: widget.onToggle,
                      onHover: (value) => setState(() => hovered = value),
                      onFocusChange: (value) => setState(() => focused = value),
                      mouseCursor: SystemMouseCursors.click,
                      child: SizedBox.square(
                        dimension: 56,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: speed,
                            child: opening && !reveal
                                ? Image.asset(
                                    'assets/logo_circle.png',
                                    key: const ValueKey('rail-logo'),
                                    width: 48,
                                    height: 48,
                                    excludeFromSemantics: true,
                                    errorBuilder: (_, _, _) => const _PanelIcon(
                                      opening: true,
                                      active: false,
                                    ),
                                  )
                                : _PanelIcon(opening: opening, active: reveal),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!opening) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: CmTheme.sidebarActiveSurface,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.portal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: white,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PanelIcon extends StatelessWidget {
  const _PanelIcon({required this.opening, required this.active});
  final bool opening;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? CmTheme.surfaceWhite : CmTheme.sidebarSecondaryText;
    return Container(
      width: 22,
      height: 20,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.8),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        children: [
          const SizedBox(width: 4),
          Container(width: 1.6, height: 12, color: color),
          if (active)
            Expanded(
              child: Icon(
                opening ? Icons.chevron_right : Icons.chevron_left,
                size: 13,
                color: color,
              ),
            ),
        ],
      ),
    );
  }
}
