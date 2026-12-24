import 'package:checkmate/widgets/cm_sidebar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Rail logo reveals the control and toggles both ways', (t) async {
    var rail = true;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              StatefulBuilder(
                builder: (context, update) => CmSidebarFrame(
                  collapsed: rail,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: CmSidebarHeader(
                      portal: 'TEACHER PORTAL',
                      collapsed: rail,
                      onToggle: () => update(() => rail = !rail),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final frame = find.byType(CmSidebarFrame);
    final logo = find.byKey(const ValueKey('rail-logo'));
    final open = find.byTooltip('Open sidebar');
    expect(t.getSize(frame).width, 80);
    expect(logo, findsOneWidget);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 10));
    await mouse.moveTo(t.getCenter(open));
    await t.pumpAndSettle();
    expect(logo, findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(logo, findsOneWidget);
    await t.tap(open);
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(t.takeException(), isNull);
    await t.pumpAndSettle();
    expect(t.getSize(frame).width, 256);
    expect(find.text('TEACHER PORTAL'), findsOneWidget);
    await t.tap(find.byTooltip('Close sidebar'));
    await t.pumpAndSettle();
    expect(t.getSize(frame).width, 80);
    expect(t.takeException(), isNull);
  });

  testWidgets('Drawer calls close without entering rail mode', (t) async {
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            child: CmSidebarHeader(
              portal: 'ADMIN PORTAL',
              collapsed: false,
              drawer: true,
              onToggle: () {
                calls++;
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Close navigation menu'));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.byTooltip('Open sidebar'), findsNothing);
  });
}
