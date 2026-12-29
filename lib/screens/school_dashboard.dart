import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';

import '../services/school_calendar.dart';
import '../services/school_period.dart';
import '../theme/cm_theme.dart';

part 'calendar_dialogs.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _milestones = {
  'open': 'Enrollment opens',
  'close': 'Enrollment closes',
  'start': 'Classes start',
  'end': 'Classes end',
};
const _icons = [
  Icons.person_add_alt_outlined,
  Icons.assignment_turned_in_outlined,
  Icons.school_outlined,
  Icons.flag_outlined,
];

String _iso(DateTime d) => d.toIso8601String().split('T').first;
String _short(String iso) {
  final d = DateTime.parse(iso);
  return '${_months[d.month - 1].substring(0, 3)} ${d.day}, ${d.year}';
}

String _period(int t, bool shs) =>
    '${const ["1st", "2nd", "3rd"][t - 1]} ${shs ? "term" : "semester"}';
bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color _ink(BuildContext c) => _dark(c) ? CmTheme.textPrimaryDark : CmTheme.navy;
Color _muted(BuildContext c) =>
    _dark(c) ? CmTheme.textSecondaryDark : const Color(0xff526076);
Color _line(BuildContext c) =>
    _dark(c) ? CmTheme.hairlineDividerDark : CmTheme.lineBorder;
Color _surface(BuildContext c) => _dark(c) ? CmTheme.surfaceDark : Colors.white;

enum _Tone { green, blue, amber }

Color _color(BuildContext c, _Tone t) => _dark(c)
    ? [
        const Color(0xff68e2bb),
        const Color(0xffa3bcff),
        const Color(0xffffce7b),
      ][t.index]
    : [
        const Color(0xff04765e),
        const Color(0xff3153a2),
        const Color(0xff93500a),
      ][t.index];
Color _wash(BuildContext c, _Tone t) => _dark(c)
    ? _color(c, t).withValues(alpha: .12)
    : [
        const Color(0xffe3f7f0),
        const Color(0xffeaf0ff),
        const Color(0xfffff5dd),
      ][t.index];

TextStyle _style(BuildContext c, double size, {Color? color, int weight = 5}) =>
    TextStyle(
      color: color ?? _ink(c),
      fontSize: size,
      fontWeight: FontWeight.values[weight - 1],
      height: 1.35,
    );
Widget _card(BuildContext c, Widget body, {double pad = 18}) => Container(
  padding: EdgeInsets.all(pad),
  decoration: BoxDecoration(
    color: _surface(c),
    borderRadius: BorderRadius.circular(15),
    border: Border.all(color: _line(c)),
    boxShadow: const [
      BoxShadow(color: Color(0x050e1c34), offset: Offset(0, 2), blurRadius: 6),
    ],
  ),
  child: body,
);
Widget _pill(BuildContext c, String text, _Tone t) => Container(
  decoration: BoxDecoration(
    color: _wash(c, t),
    borderRadius: BorderRadius.circular(24),
  ),
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 7, color: _color(c, t)),
      const SizedBox(width: 6),
      Text(text, style: _style(c, 12, color: _color(c, t), weight: 6)),
    ],
  ),
);

class AppearanceButton extends StatelessWidget {
  const AppearanceButton({super.key, this.onDark = false});
  final bool onDark;
  @override
  Widget build(BuildContext context) {
    final dark = _dark(context);
    return IconButton(
      tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
      icon: Icon(
        dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        color: onDark ? Colors.white : _ink(context),
        size: 22,
      ),
      onPressed: () async {
        try {
          await CmTheme.setDark(!dark);
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not save the appearance setting.'),
              ),
            );
          }
        }
      },
    );
  }
}

class SchoolHeader extends StatelessWidget {
  const SchoolHeader(this.model, {super.key, this.bell});
  final CalendarController model;
  final Widget? bell;
  @override
  Widget build(BuildContext context) {
    final c = context;
    return Container(
      height: 58,
      padding: EdgeInsets.symmetric(horizontal: bell == null ? 14 : 24),
      decoration: BoxDecoration(
        color: _surface(c),
        border: Border(bottom: BorderSide(color: _line(c))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  Icons.account_balance_outlined,
                  size: 18,
                  color: _muted(c),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'STI College-Malolos',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _style(c, 13, weight: 6),
                  ),
                ),
                Container(
                  width: 1,
                  height: 20,
                  color: _line(c),
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Select school year',
                  enabled: !model.busy && model.data != null,
                  onSelected: (v) {
                    if (v == 'new') {
                      _editDates(c, model, create: true);
                    } else if (SchoolPeriod.unconfigured.contains(v)) {
                      _editDates(c, model, create: true, initial: v);
                    } else {
                      model.refresh(selectYear: v);
                    }
                  },
                  itemBuilder: (_) => [
                    for (final y in SchoolPeriod.years.reversed)
                      PopupMenuItem(
                        value: y['school_year'] as String,
                        child: Text("SY ${y['school_year']}"),
                      ),
                    for (final y in SchoolPeriod.unconfigured)
                      PopupMenuItem(value: y, child: Text('Set dates for $y')),
                    const PopupMenuItem(
                      value: 'new',
                      child: Text('+ Add school year'),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          model.year == null
                              ? 'School year'
                              : 'SY ${model.year!.replaceAll("-", "–")}',
                          style: _style(c, 13, weight: 6),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 18,
                          color: _muted(c),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (bell != null) ...[const AppearanceButton(), bell!],
        ],
      ),
    );
  }
}

enum CalendarDestination { teachers, sections, academic }

class SchoolDashboard extends StatelessWidget {
  const SchoolDashboard(this.model, {super.key, this.onOpen});
  final ValueChanged<CalendarDestination>? onOpen;
  final CalendarController model;
  @override
  Widget build(BuildContext context) {
    final c = context, m = model;
    final mobile = MediaQuery.sizeOf(c).width < 900;
    return Column(
      children: [
        if (mobile) SchoolHeader(m),
        if (m.busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: LayoutBuilder(
            builder: (c, b) {
              final pad = b.maxWidth < 600
                  ? 14.0
                  : b.maxWidth < 950
                  ? 22.0
                  : 42.0;
              final w = b.maxWidth - 2 * pad;
              return RefreshIndicator(
                onRefresh: () => m.refresh(),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(pad, 17, pad, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 14,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Dashboard',
                            style: _style(
                              c,
                              29,
                              weight: 8,
                            ).copyWith(letterSpacing: -.8),
                          ),
                          if (m.year != null)
                            _pill(c, m.phase, switch (m.phase) {
                              'In session' => _Tone.blue,
                              'Completed' => _Tone.amber,
                              _ => _Tone.green,
                            }),
                        ],
                      ),
                      if (m.error != null) ...[
                        const SizedBox(height: 16),
                        _card(
                          c,
                          Row(
                            children: [
                              Expanded(child: Text(m.error!)),
                              TextButton(
                                onPressed: () => m.refresh(),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (m.data != null && m.year == null) ...[
                        const SizedBox(height: 22),
                        _card(
                          c,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Academic Calendar',
                                style: _style(c, 20, weight: 7),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Start with the 1st semester of College and the 1st term of SHS. You can schedule the remaining periods later.',
                              ),
                              const SizedBox(height: 18),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final year in SchoolPeriod.unconfigured)
                                    OutlinedButton(
                                      onPressed: () => _editDates(
                                        c,
                                        m,
                                        create: true,
                                        initial: year,
                                      ),
                                      child: Text('Set dates for $year'),
                                    ),
                                  FilledButton.icon(
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add school year'),
                                    onPressed: () =>
                                        _editDates(c, m, create: true),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (m.year != null) ..._contents(c, w),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  List<Widget> _contents(BuildContext c, double w) {
    final m = model, rows = m.items('loads');
    final count = rows.where((r) => r['teacher_id'] != null).length;
    final needed = rows.length - count;
    final teachers = rows
        .map((r) => r['teacher_id'])
        .whereType<int>()
        .toSet()
        .length;
    final pending = rows.where((r) => r['pending'] == true).length;
    final summary = rows.isEmpty
        ? 'Set up the curriculum and sections to build the class list.'
        : needed == 0
        ? 'All classes have a teacher.'
        : needed == 1
        ? '1 class needs a teacher.'
        : '$needed classes need a teacher.';
    Widget metric(IconData icon, String name, int value, String detail) =>
        _card(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: _ink(c)),
                  const SizedBox(width: 9),
                  Text(name, style: _style(c, 14, weight: 6)),
                ],
              ),
              const SizedBox(height: 8),
              Text('$value', style: _style(c, 25, weight: 8)),
              const SizedBox(height: 5),
              Text(detail, style: _style(c, 12, color: _muted(c))),
            ],
          ),
          pad: 15,
        );
    final metrics = [
      metric(
        Icons.menu_book_outlined,
        'Curricula',
        m.data!['curricula'],
        'Program and year level',
      ),
      metric(
        Icons.layers_outlined,
        'Sections',
        m.data!['sections'],
        _period(m.term, m.shs),
      ),
      metric(
        Icons.people_outline,
        'Teachers',
        teachers,
        'With assigned classes',
      ),
    ];
    final view = OutlinedButton.icon(
      onPressed: () => _assignments(c, m, onOpen),
      icon: const Icon(Icons.people_outline, size: 17),
      label: const Text('View assignments'),
      style: OutlinedButton.styleFrom(
        foregroundColor: _ink(c),
        side: BorderSide(color: _line(c)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );
    final meter = _pill(c, '$count / ${rows.length}', _Tone.blue);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Teacher assignments', style: _style(c, 16, weight: 7)),
        const SizedBox(height: 10),
        Text(summary, style: _style(c, 13)),
        if (pending > 0)
          Text(
            '$pending awaiting elective selection',
            style: _style(c, 12, color: _muted(c)),
          ),
      ],
    );
    final month = _Month(
      m,
      key: ValueKey(
        '${m.level}-${m.year}-${m.term}-${m.dates!["revision"]}-${m.today}',
      ),
    );
    final dates = _Dates(m);
    return [
      const SizedBox(height: 12),
      _PeriodSelector(m),
      const SizedBox(height: 16),
      if (w >= 550)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final tile in metrics) ...[
                if (tile != metrics.first) const SizedBox(width: 14),
                Expanded(child: tile),
              ],
            ],
          ),
        )
      else
        _compactMetrics(c, [
          m.data!['curricula'],
          m.data!['sections'],
          teachers,
        ]),
      const SizedBox(height: 14),
      _card(
        c,
        w > 480
            ? Row(
                children: [
                  Expanded(child: details),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [meter, const SizedBox(height: 5), view],
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  details,
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [meter, view],
                  ),
                ],
              ),
        pad: 12,
      ),
      const SizedBox(height: 16),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        spacing: 8,
        children: [
          Text('Academic Calendar', style: _style(c, 19, weight: 8)),
          FilledButton.icon(
            onPressed: () => _editDates(c, m),
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit dates'),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              backgroundColor: _dark(c)
                  ? const Color(0xffc1d2ff)
                  : const Color(0xff1a2c4d),
              foregroundColor: _dark(c) ? CmTheme.navy : Colors.white,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (w >= 720)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: w > 930 ? 59 : 53, child: month),
              const SizedBox(width: 16),
              Expanded(flex: w > 930 ? 41 : 47, child: dates),
            ],
          ),
        )
      else ...[
        month,
        const SizedBox(height: 14),
        dates,
      ],
    ];
  }

  Widget _compactMetrics(BuildContext c, List<int> values) => _card(
    c,
    Row(
      children: [
        for (int i = 0; i < 3; i++)
          Expanded(
            child: Column(
              children: [
                Text(
                  ['Curricula', 'Sections', 'Teachers'][i],
                  style: _style(c, 13),
                ),
                Text('${values[i]}', style: _style(c, 23, weight: 8)),
              ],
            ),
          ),
      ],
    ),
    pad: 12,
  );
}

class _Month extends StatefulWidget {
  const _Month(this.m, {super.key});
  final CalendarController m;
  @override
  State<_Month> createState() => _MonthState();
}

class _MonthState extends State<_Month> {
  late DateTime month;
  @override
  void initState() {
    super.initState();
    final m = widget.m;
    final iso = m.phase == 'Planning'
        ? m.date('open')
        : m.phase == 'Completed'
        ? m.date('end')
        : m.today;
    final d = DateTime.parse(iso);
    month = DateTime(d.year, d.month);
  }

  void move(int by) =>
      setState(() => month = DateTime(month.year, month.month + by));

  @override
  Widget build(BuildContext context) {
    final c = context, m = widget.m;
    final offset = month.weekday % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = ((offset + days) / 7).ceil();
    final lock = m.lockDate;
    String iso(int i) =>
        _iso(DateTime(month.year, month.month, i + 1 - offset));
    _Tone? tone(int i) {
      if (i < offset || i >= offset + days) return null;
      final d = iso(i);
      if (d.compareTo(m.date('open')) >= 0 &&
          d.compareTo(m.date('close')) <= 0) {
        return _Tone.green;
      }
      if (d.compareTo(m.date('start')) >= 0 &&
          d.compareTo(m.date('end')) <= 0) {
        return _Tone.blue;
      }
      return null;
    }

    Widget day(int i) {
      final d = iso(i), t = tone(i);
      final today = d == m.today;
      final milestone = _milestones.entries
          .where((x) => m.date(x.key) == d)
          .map((x) => x.value)
          .join(', ');
      final fg = today
          ? (_dark(c) ? CmTheme.navy : Colors.white)
          : t != null
          ? _color(c, t)
          : (i < offset || i >= days + offset)
          ? _muted(c).withValues(alpha: .6)
          : _ink(c);
      const round = Radius.circular(10);
      final label = [
        _short(d),
        if (today) 'Today',
        if (milestone.isNotEmpty) milestone,
        if (d == lock) 'Curriculum lock',
      ].join(' · ');
      return Expanded(
        child: Tooltip(
          message: label,
          child: Semantics(
            label: label,
            excludeSemantics: true,
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: t == null ? null : _wash(c, t),
                borderRadius: BorderRadius.horizontal(
                  left: i % 7 == 0 || t != tone(i - 1) ? round : Radius.zero,
                  right: i % 7 == 6 || t != tone(i + 1) ? round : Radius.zero,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (today)
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: _ink(c),
                        shape: BoxShape.circle,
                      ),
                    ),
                  Text(
                    '${int.parse(d.substring(8))}',
                    style: _style(
                      c,
                      13,
                      color: fg,
                      weight: (today || milestone.isNotEmpty) ? 8 : 5,
                    ),
                  ),
                  if (milestone.isNotEmpty)
                    Positioned(
                      bottom: 3,
                      child: Icon(Icons.circle, size: 4, color: fg),
                    ),
                  if (d == lock)
                    Align(
                      alignment: const Alignment(.75, -1),
                      child: Container(
                        padding: const EdgeInsets.all(1),
                        decoration: BoxDecoration(
                          color: _wash(c, _Tone.amber),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lock_outline,
                          size: 12,
                          color: _color(c, _Tone.amber),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget arrow(int step) => IconButton(
      tooltip: step < 0 ? 'Previous month' : 'Next month',
      onPressed: () => move(step),
      style: IconButton.styleFrom(
        side: BorderSide(color: _line(c)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        minimumSize: const Size.square(32),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(
        step < 0 ? Icons.chevron_left : Icons.chevron_right,
        size: 19,
        color: _ink(c),
      ),
    );
    Widget legend(String name, _Tone t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          t == _Tone.amber ? Icons.lock_outline : Icons.square_rounded,
          size: 12,
          color: _color(c, t),
        ),
        const SizedBox(width: 4),
        Text(name, style: _style(c, 11, color: _muted(c))),
      ],
    );
    return _card(
      c,
      Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_months[month.month - 1]} ${month.year}',
                  style: _style(c, 17, weight: 7),
                ),
              ),
              arrow(-1),
              const SizedBox(width: 8),
              arrow(1),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                for (final d in [
                  'Sun',
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                ])
                  Expanded(
                    child: Center(
                      child: Text(d, style: _style(c, 11, color: _muted(c))),
                    ),
                  ),
              ],
            ),
          ),
          for (int w = 0; w < weeks; w++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [for (int i = 0; i < 7; i++) day(7 * w + i)],
              ),
            ),
          Divider(color: _line(c), height: 20),
          Wrap(
            spacing: 15,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              legend('Enrollment', _Tone.green),
              legend('Classes', _Tone.blue),
              legend('Curriculum lock', _Tone.amber),
            ],
          ),
        ],
      ),
      pad: 16,
    );
  }
}

class _Dates extends StatelessWidget {
  const _Dates(this.m);
  final CalendarController m;
  @override
  Widget build(BuildContext context) {
    final c = context, locked = SchoolPeriod.locked;
    final date = _short(m.lockDate);
    final tone = locked ? _Tone.amber : _Tone.green;
    Widget milestone(int i) {
      final entry = _milestones.entries.elementAt(i),
          t = i < 2 ? _Tone.green : _Tone.blue;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: _wash(c, t),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(_icons[i], size: 17, color: _color(c, t)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(entry.value, style: _style(c, 13, weight: 6))),
            const SizedBox(width: 4),
            Text(_short(m.date(entry.key)), style: _style(c, 13, weight: 6)),
          ],
        ),
      );
    }

    return _card(
      c,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            m.shs ? 'Term dates' : 'Semester dates',
            style: _style(c, 17, weight: 7),
          ),
          const SizedBox(height: 5),
          for (int i = 0; i < 4; i++) ...[
            if (i > 0) Divider(height: 1, indent: 41, color: _line(c)),
            milestone(i),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _wash(c, tone),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  locked ? Icons.lock_outline : Icons.lock_open_outlined,
                  size: 17,
                  color: _color(c, tone),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        locked ? 'Curriculum locked' : 'Curriculum setup open',
                        style: _style(c, 13, weight: 7, color: _color(c, tone)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        locked
                            ? '${m.shs ? "All three SHS terms" : "Both College semesters"} locked on $date.'
                            : '${m.shs ? "All three SHS terms" : "Both College semesters"} lock on $date.',
                        style: _style(c, 12, color: _color(c, tone)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector(this.m);
  final CalendarController m;

  @override
  Widget build(BuildContext context) {
    final c = context;
    Widget level(bool shs) {
      final selected = shs == m.shs;
      final label = shs ? 'SHS' : 'College';
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: selected || m.busy
              ? null
              : () => m.refresh(
                  selectYear: m.year,
                  selectLevel: shs ? 'shs' : 'college',
                ),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15),
            decoration: BoxDecoration(
              color: selected ? _ink(c) : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: _style(
                c,
                13,
                weight: 7,
                color: selected ? _surface(c) : _muted(c),
              ),
            ),
          ),
        ),
      );
    }

    Widget period(int n) {
      final scheduled = m.scheduled(n);
      final ready = n == 1 || m.scheduled(n - 1);
      final label = _period(n, m.shs);
      final selected = n == m.term;
      final help = scheduled
          ? 'View $label'
          : ready
          ? 'Set dates for $label'
          : 'Set dates for the ${_period(n - 1, m.shs)} first';
      return Tooltip(
        message: help,
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            onTap: m.busy || selected
                ? null
                : () {
                    if (scheduled) {
                      m.refresh(selectYear: m.year, selectTerm: n);
                    } else if (ready) {
                      _editDates(c, m, period: n);
                    } else {
                      ScaffoldMessenger.of(c)
                          .showSnackBar(SnackBar(content: Text(help)));
                    }
                  },
            child: Container(
              padding: const EdgeInsets.fromLTRB(5, 12, 5, 11),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 3,
                    color: selected ? _ink(c) : Colors.transparent,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!scheduled) ...[
                    Icon(
                      ready ? Icons.add : Icons.lock_outline,
                      size: 15,
                      color: _muted(c),
                    ),
                    const SizedBox(width: 3),
                  ],
                  Text(
                    label,
                    style: _style(
                      c,
                      14,
                      weight: selected ? 7 : 5,
                      color: selected ? _ink(c) : _muted(c),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _line(c))),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 20,
        runSpacing: 4,
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: _surface(c),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: _line(c)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [level(false), level(true)],
            ),
          ),
          Wrap(
            spacing: 12,
            children: [for (int n = 1; n <= m.count; n++) period(n)],
          ),
        ],
      ),
    );
  }
}
