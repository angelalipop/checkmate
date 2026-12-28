import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:checkmate/services/school_calendar.dart';
import 'package:checkmate/services/school_period.dart';
import 'package:checkmate/screens/school_dashboard.dart';
import 'package:checkmate/theme/cm_theme.dart';

const sy = '2027-2028';
const dates = {
  'school_year': sy,
  'revision': 1,
  'shs_open1': '2027-06-15',
  'shs_close1': '2027-07-20',
  'shs_start1': '2027-07-22',
  'shs_end1': '2027-10-15',
  'shs_open2': '2027-10-01',
  'shs_close2': '2027-10-23',
  'shs_start2': '2027-10-25',
  'shs_end2': '2028-01-26',
  'open1': '2027-06-07',
  'close1': '2027-08-06',
  'start1': '2027-08-09',
  'end1': '2027-12-17',
  'open2': '2027-12-04',
  'close2': '2028-01-05',
  'start2': '2028-01-08',
  'end2': '2028-05-25',
};

void main() {
  late CalendarController model;
  String? today;
  CalendarData? change;
  setUp(() {
    today = '2027-08-02';
    change = null;
    SchoolPeriod.clear();
    model = CalendarController(
      request: (method, params) async {
        if (method != 'GET') {
          change = params;
          return {'saved': true};
        }
        return {
          'today': today ?? '2027-05-12',
          'year': params['year'] ?? (today == null ? null : sy),
          'level': params['level'] ?? 'college',
          'term': params['term'] ?? 1,
          'years': [
            if (today != null)
              <String, dynamic>{...dates, ...?change}
            else if (change != null)
              <String, dynamic>{...change!, 'revision': 1},
          ],
          'unconfigured': <String>[],
          'sections': 4,
          'curricula': 3,
          'loads': [
            for (int i = 0; i < 31; i++)
              <String, dynamic>{
                'class_id': i + 10,
                'section': 'BSIT11A',
                'teacher_id': i < 22 ? i % 9 + 1 : null,
                'name': 'Subject $i',
                'teacher_name': i < 22 ? 'Teacher ${i % 9 + 1}' : null,
                'level': params['level'] ?? 'college',
                'term': params['term'] ?? 1,
                'school_year': sy,
                'academic_id': i + 80,
              },
          ],
          'teachers': [
            <String, dynamic>{'id': 20, 'name': 'New faculty'},
          ],
          'history': <CalendarData>[],
        };
      },
    );
  });
  tearDown(() {
    model.dispose();
    SchoolPeriod.clear();
  });
  Future<void> render(WidgetTester t, Size size, {bool dark = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await model.refresh();
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? CmTheme.dark : CmTheme.light,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (c, _) => Column(
              children: [
                if (size.width >= 900)
                  SchoolHeader(
                    model,
                    bell: const Icon(Icons.notifications_outlined),
                  ),
                Expanded(child: SchoolDashboard(model)),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'Enrollment, semester selection, date editing and month navigation',
    (t) async {
      await render(t, const Size(1317, 920));
      expect(find.text('Enrollment open'), findsOneWidget);
      expect(find.text('22 / 31'), findsOneWidget);
      expect(find.text('9 classes need a teacher.'), findsOneWidget);
      expect(find.text('August 2027'), findsOneWidget);
      expect(find.text('Curriculum setup open'), findsOneWidget);
      expect(
        t.getCenter(find.byTooltip('Switch to dark mode')).dx,
        lessThan(t.getCenter(find.byIcon(Icons.notifications_outlined)).dx),
      );
      await t.tap(find.byTooltip('Next month'));
      await t.pumpAndSettle();
      expect(find.text('September 2027'), findsOneWidget);
      await t.tap(find.text('2nd semester').first);
      await t.pumpAndSettle();
      expect(SchoolPeriod.term, 2);
      expect(find.text('December 2027'), findsOneWidget);
      await t.tap(find.text('Edit dates'));
      await t.pumpAndSettle();
      expect(find.text('Save dates'), findsOneWidget);
      await t.tap(find.text('Save dates'));
      await t.pumpAndSettle();
      expect(change!['revision'], 1);
    },
  );
  testWidgets('Dark mobile and overlapping enrollment', (t) async {
    today = '2027-12-08';
    await render(t, const Size(360, 760), dark: true);
    expect(find.text('Curriculum locked'), findsOneWidget);
    await t.tap(find.text('2nd semester').first);
    await t.pumpAndSettle();
    expect(find.text('Enrollment open'), findsOneWidget);
    expect(SchoolPeriod.active(sy, 1), true);
    expect(SchoolPeriod.active(sy, 2), false);
    expect(SchoolPeriod.locked, true);
    await t.ensureVisible(find.text('Edit dates'));
    await t.tap(find.text('Edit dates'));
    await t.pumpAndSettle();
    expect(find.text('Save dates'), findsOneWidget);
  });
  testWidgets(
    'Changing an active class requires a reason and sends its original owner and class',
    (t) async {
      today = '2027-08-09';
      await render(t, const Size(1024, 850));
      await t.tap(find.text('View assignments'));
      await t.pumpAndSettle();
      await t.tap(find.text('Replace').first);
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('New faculty · #20').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Transfer class records'));
      await t.pumpAndSettle();
      expect(find.textContaining('Enter the reason'), findsOneWidget);
      expect(change, isNull);
      await t.enterText(find.byType(TextField).last, 'Leave');
      await t.tap(find.text('Transfer class records'));
      await t.pumpAndSettle();
      expect(change!['previous_id'], 1);
      expect(change!['class_id'], 10);
      expect(change!['teacher_id'], 20);
      expect(change!['level'], 'college');
      expect(change!['reason'], 'Leave');
    },
  );
  testWidgets('First setup has no sample year or fake counts', (t) async {
    today = null;
    await render(t, const Size(375, 740));
    expect(find.text('Add school year'), findsOneWidget);
    expect(find.text('22 / 31'), findsNothing);
    await t.tap(find.text('Add school year'));
    await t.pumpAndSettle();
    expect(find.text('New school year'), findsOneWidget);
    expect(find.text('College · 1st semester'), findsOneWidget);
    expect(find.text('SHS · 1st term'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsOneWidget);
    expect(find.text('Select date'), findsNWidgets(8));
    await t.tap(find.text('Create school year'));
    await t.pumpAndSettle();
    expect(change, isNull);
    expect(find.textContaining('Choose all four'), findsOneWidget);
  });

  testWidgets('First period creation sends only College 1 and SHS 1', (
    t,
  ) async {
    today = null;
    await render(t, const Size(1180, 900));
    await t.tap(find.text('Add school year'));
    await t.pumpAndSettle();
    final chosen = <String, String>{};
    for (final prefix in ['', 'shs_']) {
      for (final k in ['open', 'close', 'start', 'end']) {
        final key = '$prefix${k}1';
        final field = find.byKey(ValueKey('date-$key'));
        await t.ensureVisible(field);
        await t.pumpAndSettle();
        await t.tap(field);
        await t.pumpAndSettle();
        final iso = dates[key] as String;
        chosen[key] = iso;
        final ctx = t.element(find.byType(DatePickerDialog));
        Navigator.pop(ctx, DateTime.parse(iso));
        await t.pumpAndSettle();
      }
    }
    await t.tap(find.text('Create school year'));
    await t.pumpAndSettle();
    expect(change, {'school_year': sy, ...chosen});
  });

  testWidgets('SHS has its own dates and an optional third term', (t) async {
    await render(t, const Size(1120, 900));
    expect(find.text('3rd term'), findsNothing);
    expect(SchoolPeriod.locked, false);
    await t.tap(find.text('SHS'));
    await t.pumpAndSettle();
    expect(SchoolPeriod.locked, true);
    expect(find.text('Jul 22, 2027'), findsOneWidget);
    await t.tap(find.text('3rd term'));
    await t.pumpAndSettle();
    expect(find.text('Set dates'), findsOneWidget);
    expect(find.text('Select date'), findsNWidgets(4));
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    await t.tap(find.text('2nd term'));
    await t.pumpAndSettle();
    expect(model.term, 2);
    expect(find.text('Oct 25, 2027'), findsOneWidget);
    await t.tap(find.text('College'));
    await t.pumpAndSettle();
    expect(model.term, 1);
    expect(find.text('3rd term'), findsNothing);
  });

  Future<DatePickerDialog> openPicker(WidgetTester t, String key) async {
    final field = find.byKey(ValueKey('date-$key'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    await t.pumpAndSettle();
    return t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
  }

  Future<void> select(WidgetTester t, String iso) async {
    final dialog = find.byType(DatePickerDialog);
    final picker = t.widget<DatePickerDialog>(dialog);
    final date = DateTime.parse(iso);
    expect(date.isBefore(picker.firstDate), isFalse);
    expect(date.isAfter(picker.lastDate), isFalse);
    Navigator.pop(t.element(dialog), date);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Same-year option, independent enrollment gaps and past-date confirmation',
    (t) async {
      today = null;
      await render(t, const Size(1080, 760));
      await t.tap(find.text('Add school year'));
      await t.pumpAndSettle();
      final create = find.text('Create school year');
      final buttonY = t.getCenter(create).dy;
      await t.tap(find.byType(DropdownButton<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('2026–2026').last);
      await t.pumpAndSettle();
      expect(
        t
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        '2026-2026',
      );
      const values = {
        'start1': '2026-02-10',
        'close1': '2026-01-31',
        'open1': '2026-01-03',
        'end1': '2026-07-07',
        'shs_open1': '2025-12-01',
        'shs_close1': '2025-12-19',
        'shs_start1': '2026-01-12',
        'shs_end1': '2026-04-10',
      };
      for (final row in values.entries) {
        final picker = await openPicker(t, row.key);
        if (row.key == 'close1') {
          expect(picker.lastDate, DateTime(2026, 2, 9));
        } else if (row.key == 'shs_start1') {
          expect(picker.firstDate, DateTime(2026, 1, 1));
        } else if (row.key == 'end1') {
          expect(picker.lastDate, DateTime(2026, 12, 31));
        }
        await select(t, row.value);
      }
      expect(t.getCenter(create).dy, buttonY);
      await t.tap(create);
      await t.pumpAndSettle();
      expect(find.text('Save and lock'), findsOneWidget);
      expect(change, isNull);
      await t.tap(find.text('Save and lock'));
      await t.pumpAndSettle();
      expect(change, {'school_year': '2026-2026', ...values});
    },
  );

  testWidgets('Add only the SHS third term and keep both earlier terms', (
    t,
  ) async {
    await render(t, const Size(1120, 820));
    await t.tap(find.text('SHS'));
    await t.pumpAndSettle();
    await t.tap(find.text('3rd term'));
    await t.pumpAndSettle();
    const dates3 = {
      'shs_open3': '2028-01-03',
      'shs_close3': '2028-01-10',
      'shs_start3': '2028-02-01',
      'shs_end3': '2028-05-14',
    };
    for (final row in dates3.entries) {
      final picker = await openPicker(t, row.key);
      if (row.key == 'shs_start3') {
        expect(picker.firstDate, DateTime(2028, 1, 27));
      }
      await select(t, row.value);
    }
    await t.tap(find.text('Save dates'));
    await t.pumpAndSettle();
    expect(change, {
      'school_year': sy,
      'level': 'shs',
      'term': 3,
      'revision': 1,
      ...dates3,
    });
    expect(model.term, 3);
    expect(model.shs, isTrue);
  });

  testWidgets(
    'Final setup runs from the day after closing to the day before classes',
    (t) async {
      today = '2027-08-07';
      await render(t, const Size(1080, 820));
      expect(find.text('Final setup'), findsOneWidget);
      expect(SchoolPeriod.locked, isFalse);
      await t.tap(find.text('Edit dates'));
      await t.pumpAndSettle();
      for (final key in ['open1', 'close1']) {
        expect(
          t.widget<InkWell>(find.byKey(ValueKey('date-$key'))).onTap,
          isNull,
        );
      }
      final picker = await openPicker(t, 'start1');
      expect(picker.firstDate, DateTime(2027, 8, 7));
      await select(t, '2027-08-29');
      await t.tap(find.text('Save dates'));
      await t.pumpAndSettle();
      expect(change!['start1'], '2027-08-29');
      expect(change!['close1'], '2027-08-06');
      expect(change!.keys.where((k) => k.startsWith('shs_')), isEmpty);
    },
  );
}
