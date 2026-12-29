part of 'school_dashboard.dart';

Future<void> _editDates(
  BuildContext c,
  CalendarController m, {
  bool create = false,
  String? initial,
  int? period,
}) async {
  final t = create ? 1 : period ?? m.term;
  final shs = !create && m.shs;
  final result = await showDialog<String>(
    context: c,
    barrierDismissible: false,
    builder: (_) => _DateEditor(m, create, initial, t, shs),
  );
  if (result != null && c.mounted) {
    await m.refresh(
      selectYear: result,
      selectLevel: shs ? 'shs' : 'college',
      selectTerm: t,
    );
  }
}

class _DateEditor extends StatefulWidget {
  const _DateEditor(this.model, this.create, this.initial, this.n, this.shs);
  final CalendarController model;
  final bool create;
  final String? initial;
  final int n;
  final bool shs;
  @override
  State<_DateEditor> createState() => _DateEditorState();
}

class _DateEditorState extends State<_DateEditor> {
  late final CalendarData original = widget.create
      ? {}
      : {...widget.model.dates!};
  late final CalendarData draft = {...original};
  late final String today = widget.model.today;
  late final int current = DateTime.parse(today).year;
  // Keep the original starting-year range and include older unscheduled records.
  late final List<String> available = <String>{
    for (int y = 1900; y <= 2198; y++)
      for (final end in [y, y + 1])
        if (SchoolPeriod.dates('$y-$end') == null) '$y-$end',
    ...SchoolPeriod.unconfigured.where(SchoolPeriod.validYear),
  }.toList()..sort();

  String initialYear() {
    if (!create) return original['school_year'];
    if (available.contains(widget.initial)) return widget.initial!;
    // Suggest a standard two-year label, keeping same-year spans selectable.
    for (int y = current; y <= 2198; y++) {
      if (available.contains('$y-${y + 1}') && available.contains('$y-$y')) {
        return '$y-${y + 1}';
      }
    }
    return available.last;
  }

  late String sy = initialYear();
  final scroll = ScrollController();
  final fieldKeys = <String, GlobalKey>{};
  bool busy = false;
  String? error;
  bool get create => widget.create;
  int get n => widget.n;
  bool get shs => widget.shs;
  int get year => int.parse(sy.substring(0, 4));
  int get lastYear => int.parse(sy.substring(5));
  String keyOf(bool isShs, String key) => SchoolPeriod.field(isShs, key, n);
  bool get adding => !create && original[keyOf(shs, 'start')] == null;
  String titleFor(bool isShs) =>
      '${isShs ? "SHS" : "College"} · ${_period(n, isShs)}';
  bool fixed(String key) =>
      original[key] != null && today.compareTo(original[key]) >= 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> choose(bool isShs, String milestone) async {
    final key = keyOf(isShs, milestone);
    // These are minimum separations, in civil days. Enrollment can last
    // one day. There is no upper limit on the gap between closing and class.
    const offsets = {'open': 0, 'close': 0, 'start': 1, 'end': 2};
    final pos = offsets[milestone]!;
    final fields = _milestones.keys.toList();
    final index = fields.indexOf(milestone);
    DateTime? date(String name, int number) {
      final iso = draft[SchoolPeriod.field(isShs, name, number)];
      return iso == null ? null : DateTime.parse(iso);
    }

    DateTime shift(DateTime d, int by) => DateTime(d.year, d.month, d.day + by);
    var low = (create || adding) ? DateTime(year - 1) : DateTime.parse(today);
    var high = DateTime(lastYear, 12, 31 - (2 - pos));
    void from(DateTime d) {
      if (low.isBefore(d)) low = d;
    }

    void through(DateTime d) {
      if (high.isAfter(d)) high = d;
    }

    if (n == 1) {
      // Enrollment for January classes may be in the previous year.
      if (pos >= 1) from(DateTime(year, 1, pos));
      if (pos <= 1) through(DateTime(year, 12, 30 + pos));
    } else {
      // Later enrollment may happen during the preceding period.
      from(shift(date('start', n - 1)!, pos + 1));
      if (pos >= 1) from(shift(date('end', n - 1)!, pos));
    }
    final nextOpen = date('open', n + 1);
    final nextStart = date('start', n + 1);
    if (nextOpen != null && pos <= 1) through(shift(nextOpen, pos - 2));
    if (nextStart != null) through(shift(nextStart, pos - 3));

    DateTime? previous;
    for (final (i, other) in fields.indexed) {
      if (i == index) continue;
      final chosen = date(other, n);
      if (chosen == null) continue;
      final bound = shift(chosen, pos - offsets[other]!);
      if (i < index) {
        from(bound);
        previous = bound;
      } else {
        through(bound);
      }
    }
    if (high.isBefore(low)) {
      setState(
        () => error =
            'No dates fit. Check the school year and the dates for ${titleFor(isShs)}.',
      );
      return;
    }

    final start =
        date(milestone, n) ??
        previous ??
        (n > 1
            ? date('end', n - 1)!
            : year == current
            ? DateTime.parse(today)
            : DateTime(year));
    final picked = await showDatePicker(
      context: context,
      firstDate: low,
      lastDate: high,
      currentDate: DateTime.parse(today),
      initialDate: start.isBefore(low)
          ? low
          : start.isAfter(high)
          ? high
          : start,
      helpText: '${titleFor(isShs)} · ${_milestones[milestone]}',
    );
    if (mounted && picked != null) {
      setState(() {
        draft[key] = _iso(picked);
        error = null;
      });
    }
  }

  String? validate(bool isShs) {
    String? value(String name) => draft[keyOf(isShs, name)];
    final label = titleFor(isShs);
    if (_milestones.keys.any((k) => value(k) == null)) {
      return 'Choose all four dates for $label.';
    }
    final open = value('open')!,
        close = value('close')!,
        start = value('start')!,
        end = value('end')!;
    if (open.compareTo(close) > 0) {
      return 'Enrollment closes before it opens for $label.';
    }
    if (close.compareTo(start) >= 0) {
      return 'Enrollment must close before classes start for $label.';
    }
    if (start.compareTo(end) >= 0) {
      return 'Classes must end after they start for $label.';
    }
    if (n == 1 && !start.startsWith('$year-')) {
      return 'Classes for $label must begin in $year.';
    }
    if (DateTime.parse(end).year > lastYear ||
        DateTime.parse(open).year < year - 1) {
      return 'Check the dates for $label. The selected school year ends in $lastYear.';
    }
    if (n > 1) {
      final prevStart = original[SchoolPeriod.field(isShs, 'start', n - 1)];
      final prevEnd = original[SchoolPeriod.field(isShs, 'end', n - 1)];
      if (prevStart == null ||
          open.compareTo(prevStart) <= 0 ||
          start.compareTo(prevEnd) <= 0) {
        return 'Check $label. Enrollment can overlap earlier classes, but the class dates cannot overlap.';
      }
    }
    return null;
  }

  Future<void> save() async {
    final levels = create ? [false, true] : [shs];
    for (final level in levels) {
      final message = validate(level);
      if (message != null) {
        setState(() => error = message);
        for (final name in _milestones.keys) {
          final key = keyOf(level, name);
          final target = fieldKeys[key]?.currentContext;
          if (draft[key] == null && target != null) {
            await Scrollable.ensureVisible(
              target,
              alignment: .35,
              duration: const Duration(milliseconds: 180),
            );
            break;
          }
        }
        return;
      }
    }
    final immediate = [
      for (final level in levels)
        if (!fixed(keyOf(level, 'start')) &&
            today.compareTo(draft[keyOf(level, 'start')]) >= 0)
          level ? 'SHS' : 'College',
    ];
    if (immediate.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm dates'),
          content: Text(
            '${immediate.join(" and ")} ${n == 1 ? "curriculum setup for the entire year" : "section setup for this period"} will lock immediately. Dates reached in Philippine time cannot be moved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Review dates'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save and lock'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.model.request(create ? 'POST' : 'PUT', {
        'school_year': sy,
        if (!create) ...{
          'level': shs ? 'shs' : 'college',
          'term': n,
          'revision': original['revision'],
        },
        for (final level in levels)
          for (final key in _milestones.keys)
            keyOf(level, key): draft[keyOf(level, key)],
      });
      if (mounted) Navigator.pop(context, sy);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = calendarMessage(e);
        });
      }
    }
  }

  String display(String iso) {
    final parts = iso.split('-');
    return '${parts[1]}/${parts[2]}/${parts[0]}';
  }

  Widget field(bool isShs, String name) {
    final c = context, key = keyOf(isShs, name);
    final immutable = fixed(key);
    final value = draft[key];
    return Column(
      key: fieldKeys.putIfAbsent(key, () => GlobalKey()),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_milestones[name]!, style: _style(c, 15, weight: 7)),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          enabled: !immutable && !busy,
          label: '${titleFor(isShs)} · ${_milestones[name]}',
          child: Material(
            color: immutable ? _line(c).withValues(alpha: .3) : _surface(c),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: ValueKey('date-$key'),
              borderRadius: BorderRadius.circular(10),
              onTap: immutable || busy ? null : () => choose(isShs, name),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: _line(c)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        value == null ? 'Select date' : display(value),
                        style: _style(
                          c,
                          16,
                          color: value == null ? _muted(c) : _ink(c),
                          weight: 4,
                        ),
                      ),
                    ),
                    Icon(
                      immutable
                          ? Icons.lock_outline
                          : Icons.calendar_today_outlined,
                      size: 18,
                      color: immutable ? _muted(c) : _ink(c),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget group(bool isShs) {
    final c = context;
    return Container(
      padding: EdgeInsets.all(MediaQuery.sizeOf(c).width < 480 ? 14 : 18),
      decoration: BoxDecoration(
        border: Border.all(color: _line(c)),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titleFor(isShs), style: _style(c, 17, weight: 8)),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, b) {
              final width = b.maxWidth < 408
                  ? b.maxWidth
                  : (b.maxWidth - 16) / 2;
              return Wrap(
                spacing: 16,
                runSpacing: 15,
                children: [
                  for (final key in _milestones.keys)
                    SizedBox(width: width, child: field(isShs, key)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget yearChoice() {
    final c = context;
    final years = available;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('School year', style: _style(c, 15, weight: 7)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _line(c)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              menuMaxHeight: 340,
              value: sy,
              // Paint a single label when the menu is closed.
              selectedItemBuilder: (context) => [
                for (final y in years)
                  if (y == sy)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        y.replaceAll('-', '–'),
                        style: _style(c, 16, weight: 4),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
              ],
              dropdownColor: _surface(c),
              icon: Icon(Icons.keyboard_arrow_down, color: _muted(c)),
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final y in years)
                  DropdownMenuItem(
                    value: y,
                    child: Text(
                      y.replaceAll('-', '–'),
                      style: _style(c, 16, weight: 5),
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v == null || v == sy) return;
                      setState(() {
                        if (!v.startsWith('$year-')) draft.clear();
                        sy = v;
                        // Changing only the ending year keeps all usable dates.
                        draft.removeWhere(
                          (_, iso) => DateTime.parse(iso).year > lastYear,
                        );
                        error = null;
                      });
                    },
            ),
          ),
        ),
      ],
    );
  }

  Widget notice() {
    final c = context;
    final color = _color(c, _Tone.amber);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _wash(c, _Tone.amber),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 19, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Annual curriculum lock',
                  style: _style(c, 15, weight: 7, color: color),
                ),
                const SizedBox(height: 5),
                Text(
                  'College locks both semesters on its first day of classes. SHS locks all three terms on its own first day. You can only edit future dates, based on Philippine time.',
                  style: _style(c, 14, color: color, weight: 4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    if (create && available.isEmpty) {
      return AlertDialog(
        title: const Text('All school years are configured'),
        content: const Text(
          'Select an existing school year to review its calendar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      );
    }
    final narrow = MediaQuery.sizeOf(c).width < 590;
    final pad = narrow ? 16.0 : 26.0;
    final done = !create && fixed(keyOf(shs, 'end'));
    final close = busy ? null : () => Navigator.pop(c);
    final title = create
        ? 'New school year'
        : adding
        ? 'Set dates'
        : 'Edit dates';
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: _surface(c),
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: narrow ? 10 : 16,
          vertical: narrow ? 10 : 12,
        ),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 824, maxHeight: 1000),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  narrow ? 14 : 20,
                  pad - 6,
                  narrow ? 12 : 18,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: _style(c, narrow ? 20 : 23, weight: 8),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            create
                                ? 'Set the first semester and term now. Add the rest from the Dashboard.'
                                : 'SY ${sy.replaceAll("-", "–")} · ${titleFor(shs)}',
                            style: _style(
                              c,
                              narrow ? 13 : 15,
                              color: _muted(c),
                              weight: 4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: close,
                      icon: Icon(Icons.close, color: _muted(c)),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: _line(c)),
              Flexible(
                child: Scrollbar(
                  controller: scroll,
                  thumbVisibility: !narrow,
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: EdgeInsets.symmetric(
                      horizontal: pad,
                      vertical: 20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (create) ...[
                          yearChoice(),
                          const SizedBox(height: 18),
                        ],
                        if (create || !shs) group(false),
                        if (create) const SizedBox(height: 16),
                        if (create || shs) group(true),
                        const SizedBox(height: 16),
                        notice(),
                      ],
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: _line(c)),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: pad,
                  vertical: narrow ? 10 : 18,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: _style(
                              c,
                              13,
                              color: Theme.of(c).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: close,
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.standard,
                            textStyle: _style(
                              c,
                              narrow ? 14 : 16,
                              weight: 7,
                            ).copyWith(fontFamily: CmTheme.fontFamily),
                            foregroundColor: _ink(c),
                            side: BorderSide(color: _line(c)),
                            minimumSize: Size(narrow ? 72 : 88, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(done ? 'Close' : 'Cancel'),
                        ),
                        if (!done)
                          FilledButton(
                            onPressed: busy ? null : save,
                            style: FilledButton.styleFrom(
                              textStyle: _style(
                                c,
                                narrow ? 14 : 16,
                                weight: 7,
                              ).copyWith(fontFamily: CmTheme.fontFamily),
                              visualDensity: VisualDensity.standard,
                              backgroundColor: _dark(c)
                                  ? const Color(0xffbed2ff)
                                  : const Color(0xff192b49),
                              foregroundColor: _dark(c)
                                  ? CmTheme.navy
                                  : Colors.white,
                              padding: EdgeInsets.symmetric(
                                horizontal: narrow ? 12 : 20,
                              ),
                              minimumSize: const Size(0, 46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              busy
                                  ? 'Saving…'
                                  : create
                                  ? 'Create school year'
                                  : 'Save dates',
                            ),
                          ),
                      ],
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
}

Widget _warning(BuildContext c, String text) => Padding(
  padding: const EdgeInsets.only(top: 12),
  child: Text(text, style: _style(c, 13, color: Theme.of(c).colorScheme.error)),
);

// Teacher assignment browser. The calendar owns the selected level and period.
Future<void> _assignments(
  BuildContext context,
  CalendarController model,
  ValueChanged<CalendarDestination>? onOpen,
) async {
  final target = await showDialog<CalendarDestination>(
    context: context,
    builder: (_) => _AssignmentList(model, onOpen != null),
  );
  if (target != null && context.mounted) onOpen?.call(target);
}

class _AssignmentList extends StatefulWidget {
  const _AssignmentList(this.m, this.canNavigate);
  final CalendarController m;
  final bool canNavigate;
  @override
  State<_AssignmentList> createState() => _AssignmentListState();
}

ButtonStyle _outlineAction(BuildContext c, {bool small = false}) =>
    OutlinedButton.styleFrom(
      foregroundColor: _ink(c),
      side: BorderSide(color: _dark(c) ? _line(c) : const Color(0xffd7dcdf)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size(small ? 70 : 68, small ? 34 : 41),
      padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16),
      textStyle: _style(
        c,
        small ? 13 : 14,
        weight: 7,
      ).copyWith(fontFamily: CmTheme.fontFamily),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
ButtonStyle _primaryAction(BuildContext c) => FilledButton.styleFrom(
  backgroundColor: _dark(c) ? CmTheme.navyTint : const Color(0xff192b4c),
  foregroundColor: _dark(c) ? CmTheme.navy : Colors.white,
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const Size(0, 41),
  padding: const EdgeInsets.symmetric(horizontal: 16),
  textStyle: _style(c, 14, weight: 7).copyWith(fontFamily: CmTheme.fontFamily),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
);

Widget _assignmentMenu(
  BuildContext c,
  String label,
  String value,
  Map<String, String> choices,
  ValueChanged<String>? change,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: _style(c, 14, weight: 7)),
      const SizedBox(height: 7),
      DropdownButtonFormField<String>(
        key: ValueKey('assignment-$label-$value'),
        initialValue: value,
        isExpanded: true,
        menuMaxHeight: 320,
        icon: Icon(
          Icons.keyboard_arrow_down_rounded,
          color: _muted(c),
          size: 18,
        ),
        dropdownColor: _surface(c),
        style: _style(
          c,
          14,
          weight: 4,
        ).copyWith(fontFamily: CmTheme.fontFamily),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 13,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: _dark(c) ? _line(c) : const Color(0xffd7dcdf),
            ),
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        items: [
          for (final e in choices.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: change == null
            ? null
            : (v) {
                if (v != null) change(v);
              },
      ),
    ],
  );
}

class _AssignmentListState extends State<_AssignmentList> {
  CalendarController get m => widget.m;
  final scroll = ScrollController();
  final query = TextEditingController();
  String section = '', teacher = '';
  bool searching = false, history = false;
  @override
  void dispose() {
    scroll.dispose();
    query.dispose();
    super.dispose();
  }

  void update(VoidCallback fn) {
    setState(fn);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void reset() {
    section = '';
    teacher = '';
    query.clear();
    searching = false;
  }

  Future<void> edit(CalendarData row, {List<CalendarData>? choices}) async {
    if (m.busy || m.phase == 'Completed' || row['pending'] == true) return;
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeacherChange(m, row, choices: choices),
    );
    if (!mounted || success != true) return;
    await m.refresh(
      selectYear: m.year,
      selectTerm: m.term,
      selectLevel: m.level,
    );
  }

  Widget notice(BuildContext c) {
    final done = m.phase == 'Completed', active = m.phase == 'In session';
    final unit = m.shs ? 'Term' : 'Semester';
    final title = done
        ? '$unit completed'
        : active
        ? 'Classes are in session'
        : '$unit setup is open';
    final msg = done
        ? 'Sections and teacher assignments are available for review.'
        : active
        ? 'Fill a vacant class or record a teacher replacement with a reason.'
        : 'Create sections and assign their subjects before ${_short(m.date("start"))}.${m.today.compareTo(m.lockDate) >= 0 ? " The annual curriculum remains locked." : ""}';
    final tone = active || done ? _Tone.blue : _Tone.green;
    final color = _color(c, tone);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: _wash(c, tone),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            done
                ? Icons.lock_outline
                : active
                ? Icons.info_outline
                : Icons.calendar_month_outlined,
            color: color,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _style(c, 14, color: color, weight: 7)),
                const SizedBox(height: 4),
                Text(msg, style: _style(c, 14, color: color, weight: 4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget person(BuildContext c, CalendarData r) {
    if (r['pending'] == true)
      return Text('Pending elective', style: _style(c, 13, color: _muted(c)));
    if (r['teacher_id'] == null)
      return Align(
        alignment: Alignment.centerLeft,
        child: _pill(c, 'Unassigned', _Tone.amber),
      );
    final name = (r['teacher_name'] ?? '').toString().trim();
    final parts = name.split(RegExp(r'\s+'));
    final initials = name.isEmpty
        ? '?'
        : (parts.first.characters.first +
                  (parts.length > 1 ? parts.last.characters.first : ''))
              .toUpperCase();
    final tone = _Tone.values[(r['teacher_id'] as int) % 3];
    return Row(
      children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: _wash(c, tone),
          child: Text(
            initials,
            style: _style(c, 12, color: _color(c, tone), weight: 7),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            name.isEmpty ? 'Teacher #${r["teacher_id"]}' : name,
            style: _style(c, 14, weight: 4),
          ),
        ),
      ],
    );
  }

  Widget item(BuildContext c, CalendarData row, bool wide, double tagWidth) {
    final pending = row['pending'] == true,
        assigned = row['teacher_id'] != null;
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: _dark(c) ? CmTheme.backgroundDark : CmTheme.background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '${row["section"]}',
        style: _style(c, 12, color: _muted(c), weight: 4),
      ),
    );
    final subject = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${row["name"]}', style: _style(c, 15, weight: 7)),
        if ((row['code'] ?? '').toString().trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '${row["code"]}',
            style: _style(c, 13, color: _muted(c), weight: 4),
          ),
        ],
      ],
    );
    final action = m.phase == 'Completed' || (pending && !widget.canNavigate)
        ? Icon(
            Icons.lock_outline,
            color: _muted(c),
            size: 18,
            semanticLabel: pending ? 'Finalize elective first' : 'Completed',
          )
        : OutlinedButton(
            style: _outlineAction(c, small: true),
            onPressed: m.busy
                ? null
                : () {
                    if (pending) {
                      Navigator.pop(c, CalendarDestination.academic);
                    } else {
                      edit(row);
                    }
                  },
            child: Text(
              pending
                  ? 'Elective'
                  : !assigned
                  ? 'Assign'
                  : m.phase == 'In session'
                  ? 'Replace'
                  : 'Change',
            ),
          );
    if (wide)
      return Row(
        children: [
          SizedBox(
            width: tagWidth,
            child: Align(alignment: Alignment.centerLeft, child: tag),
          ),
          Expanded(flex: 5, child: subject),
          const SizedBox(width: 14),
          Expanded(flex: 3, child: person(c, row)),
          const SizedBox(width: 10),
          action,
        ],
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(child: tag),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: subject),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(child: person(c, row)),
            const SizedBox(width: 6),
            action,
          ],
        ),
      ],
    );
  }

  Widget record(BuildContext c, CalendarData r) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${r["section"]} · ${r["subject_name"]}',
        style: _style(c, 14, weight: 7),
      ),
      const SizedBox(height: 4),
      Text('${r["previous_name"]} → ${r["next_name"]}', style: _style(c, 14)),
      if ((r['reason'] ?? '').toString().isNotEmpty)
        Text(r['reason'], style: _style(c, 13)),
      Text(
        '${r["admin"]} · ${r["changed"]} PHT',
        style: _style(c, 12, color: _muted(c)),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (c, _) {
      final all = m.items('loads');
      final sections = all.map((r) => r['section'].toString()).toSet().toList()
        ..sort();
      final people = <String, String>{
        for (final r in all)
          if (r['teacher_id'] != null)
            '${r["teacher_id"]}':
                r['teacher_name'] ?? 'Teacher #${r["teacher_id"]}',
        for (final t in m.items('teachers')) '${t["id"]}': t['name'],
      };
      final ids = people.keys.toList()
        ..sort((a, b) => people[a]!.compareTo(people[b]!));
      final seen = <String>{},
          duplicates = <String>{
            for (final name in people.values)
              if (!seen.add(name)) name,
          };
      final secOpts = {'': 'All sections', for (final s in sections) s: s};
      final staffOpts = {
        '': 'All teachers',
        'vacant': 'Unassigned',
        for (final id in ids)
          id: duplicates.contains(people[id])
              ? '${people[id]} · #$id'
              : people[id]!,
      };
      final sec = secOpts.containsKey(section) ? section : '';
      final staff = staffOpts.containsKey(teacher) ? teacher : '';
      final q = query.text.trim().toLowerCase();
      final rows = (history ? m.items('history') : all).where((r) {
        if (!history && sec.isNotEmpty && r['section'] != sec) return false;
        if (!history &&
            staff.isNotEmpty &&
            (staff == 'vacant'
                ? r['teacher_id'] != null || r['pending'] == true
                : '${r["teacher_id"]}' != staff))
          return false;
        return q.isEmpty ||
            [
              r['section'],
              r['code'],
              r['name'],
              r['teacher_name'],
              r['subject_name'],
              r['previous_name'],
              r['next_name'],
              r['reason'],
            ].whereType<String>().join(' ').toLowerCase().contains(q);
      }).toList();
      final eligible = rows.where((r) => r['pending'] != true).toList();
      final empty = all.isEmpty;
      final canEdit = !history && m.phase != 'Completed';
      final small = MediaQuery.sizeOf(c).width < 570;
      final pad = small ? 14.0 : 23.0;
      final tagWidth = sections.any((s) => s.length > 7) ? 112.0 : 80.0;
      final tiny =
          MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom < 390;
      final divider = Divider(height: 1, thickness: 1, color: _line(c));
      final teachers = TextButton.icon(
        onPressed: () => Navigator.pop(c, CalendarDestination.teachers),
        style: TextButton.styleFrom(
          foregroundColor: _color(c, _Tone.blue),
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        icon: const Icon(Icons.people_outline, size: 18),
        label: Text(
          'Teachers',
          style: _style(c, 14, weight: 7, color: _color(c, _Tone.blue)),
        ),
      );
      final close = OutlinedButton(
        onPressed: () => Navigator.pop(c),
        style: _outlineAction(c),
        child: const Text('Close'),
      );
      final add = FilledButton.icon(
        style: _primaryAction(c),
        onPressed: m.busy || eligible.isEmpty
            ? null
            : () {
                final first = eligible.firstWhere(
                  (r) => r['teacher_id'] == null,
                  orElse: () => eligible.first,
                );
                edit(first, choices: eligible);
              },
        icon: const Icon(Icons.person_add_alt_outlined, size: 18),
        label: const Text('Assign teacher'),
      );
      final footer = Wrap(
        spacing: 9,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [close, if (canEdit && !empty) add],
      );
      final bottom = Padding(
        padding: EdgeInsets.symmetric(
          horizontal: pad,
          vertical: small ? 9 : 18,
        ),
        child: Row(
          children: [
            if (widget.canNavigate)
              small
                  ? IconButton(
                      tooltip: 'Teachers',
                      onPressed: () =>
                          Navigator.pop(c, CalendarDestination.teachers),
                      icon: Icon(
                        Icons.people_outline,
                        color: _color(c, _Tone.blue),
                      ),
                    )
                  : teachers,
            Expanded(child: footer),
          ],
        ),
      );
      Widget tools() => Wrap(
        children: [
          IconButton(
            tooltip: searching ? 'Hide search' : 'Search assignments',
            onPressed: () => update(() {
              searching = !searching;
              query.clear();
            }),
            icon: Icon(
              searching ? Icons.search_off : Icons.search,
              color: _muted(c),
              size: 21,
            ),
          ),
          IconButton(
            tooltip: history ? 'Show assignments' : 'Replacement history',
            onPressed: () => update(() {
              history = !history;
              query.clear();
              searching = false;
            }),
            icon: Icon(
              history ? Icons.list_alt_outlined : Icons.history,
              color: _muted(c),
              size: 21,
            ),
          ),
        ],
      );
      Widget top(BuildContext c, double w) {
        final a = _assignmentMenu(
          c,
          'Section',
          sec,
          secOpts,
          (v) => update(() => section = v),
        );
        final b = _assignmentMenu(
          c,
          'Teacher',
          staff,
          staffOpts,
          (v) => update(() => teacher = v),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            notice(c),
            const SizedBox(height: 14),
            if (history)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Replacement history',
                      style: _style(c, 15, weight: 7),
                    ),
                  ),
                  tools(),
                ],
              )
            else if (w >= 490)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(width: 176, child: a),
                  const SizedBox(width: 14),
                  SizedBox(width: 176, child: b),
                  const Spacer(),
                  tools(),
                ],
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Filter assignments',
                      style: _style(c, 14, weight: 7),
                    ),
                  ),
                  tools(),
                ],
              ),
              if (w >= 290)
                Row(
                  children: [
                    Expanded(child: a),
                    const SizedBox(width: 10),
                    Expanded(child: b),
                  ],
                )
              else ...[
                a,
                const SizedBox(height: 8),
                b,
              ],
            ],
            if (searching) ...[
              const SizedBox(height: 12),
              TextField(
                controller: query,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Subject, section or teacher',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (m.busy) const LinearProgressIndicator(),
            if (m.error != null) ...[
              _warning(c, m.error!),
              TextButton(
                onPressed: m.busy
                    ? null
                    : () => m.refresh(selectYear: m.year, selectTerm: m.term),
                child: const Text('Retry'),
              ),
            ],
            const SizedBox(height: 14),
            if (rows.isEmpty)
              _card(
                c,
                Column(
                  children: [
                    Text(
                      history && q.isEmpty
                          ? 'No recorded replacements.'
                          : !history && empty
                          ? 'No classes yet'
                          : 'No matching classes',
                      style: _style(c, 15, weight: 7),
                    ),
                    if (!history && empty) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Create sections and publish a curriculum to see assignments.',
                        textAlign: TextAlign.center,
                        style: _style(c, 13, color: _muted(c)),
                      ),
                      if (widget.canNavigate)
                        TextButton(
                          onPressed: () =>
                              Navigator.pop(c, CalendarDestination.sections),
                          child: const Text('View sections'),
                        ),
                    ] else if (!history || q.isNotEmpty)
                      TextButton(
                        onPressed: () => update(reset),
                        child: const Text('Clear filters'),
                      ),
                  ],
                ),
              ),
          ],
        );
      }

      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
        child: Dialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: small ? 8 : 20,
            vertical: small ? 10 : 20,
          ),
          backgroundColor: _surface(c),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          constraints: BoxConstraints(
            maxWidth: 748,
            maxHeight: small ? 820 : 580,
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final w = bounds.maxWidth - 2 * pad;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      tiny ? 4 : 17,
                      pad - 6,
                      tiny ? 4 : 18,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Teacher assignments',
                                style: _style(
                                  c,
                                  small ? 18 : 20,
                                  weight: 7,
                                ).copyWith(letterSpacing: -.6),
                              ),
                              if (!tiny) ...[
                                const SizedBox(height: 5),
                                Text(
                                  'SY ${(m.year ?? "").replaceAll("-", "–")} · ${_period(m.term, m.shs)}',
                                  style: _style(
                                    c,
                                    13,
                                    color: _muted(c),
                                    weight: 4,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close dialog',
                          onPressed: () => Navigator.pop(c),
                          icon: Icon(Icons.close, color: _muted(c), size: 21),
                        ),
                      ],
                    ),
                  ),
                  divider,
                  Expanded(
                    child: Scrollbar(
                      controller: scroll,
                      thumbVisibility: !small,
                      child: ListView.builder(
                        controller: scroll,
                        padding: EdgeInsets.symmetric(
                          horizontal: pad,
                          vertical: small ? 12 : 20,
                        ),
                        itemCount: rows.length + 1 + (tiny ? 1 : 0),
                        itemBuilder: (c, i) {
                          if (i == 0) return top(c, w);
                          if (i > rows.length) return bottom;
                          final row = rows[i - 1];
                          final edge = BorderSide(color: _line(c));
                          return Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: small ? 11 : 15,
                              vertical: 15,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                top: edge,
                                left: edge,
                                right: edge,
                                bottom: i == rows.length
                                    ? edge
                                    : BorderSide.none,
                              ),
                              borderRadius: BorderRadius.vertical(
                                top: i == 1
                                    ? const Radius.circular(15)
                                    : Radius.zero,
                                bottom: i == rows.length
                                    ? const Radius.circular(15)
                                    : Radius.zero,
                              ),
                            ),
                            child: history
                                ? record(c, row)
                                : item(c, row, w >= 560, tagWidth),
                          );
                        },
                      ),
                    ),
                  ),
                  if (!tiny) ...[divider, bottom],
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

class _TeacherChange extends StatefulWidget {
  const _TeacherChange(this.m, this.row, {this.choices});
  final CalendarController m;
  final CalendarData row;
  final List<CalendarData>? choices;
  @override
  State<_TeacherChange> createState() => _TeacherChangeState();
}

class _TeacherChangeState extends State<_TeacherChange> {
  final reasonInput = TextEditingController();
  @override
  void dispose() {
    reasonInput.dispose();
    super.dispose();
  }

  late CalendarData selected = widget.row;
  void choose(CalendarData row) => setState(() {
    reasonInput.clear();
    selected = row;
    next = null;
    reason = '';
    error = null;
  });
  bool busy = false;
  int? next;
  String reason = '';
  String? error;
  bool get replacing => selected['teacher_id'] != null;
  bool get mandatory => replacing && widget.m.phase == 'In session';
  Future<void> save() async {
    if (next == null || (mandatory && reason.trim().isEmpty)) {
      setState(
        () => error = next == null
            ? 'Select a teacher.'
            : 'Enter the reason for replacing the teacher.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final row = selected;
      await widget.m.request('PATCH', {
        for (final key in [
          'school_year',
          'term',
          'level',
          'academic_id',
          'section_id',
          'section',
          'slot_id',
          'class_id',
        ])
          key: row[key],
        'previous_id': row['teacher_id'],
        'teacher_id': next,
        'reason': reason.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = calendarMessage(e);
        });
      }
    }
  }

  // Keep the row objects stable while the dashboard refreshes during dismissal.
  late final choices =
      widget.choices ??
      widget.m.items('loads').where((e) => e['pending'] != true).toList();
  // CheckMate assignment form v2. Only use real curriculum metadata.
  String sectionLabel(CalendarData row) {
    final section = row['section'].toString();
    final shs = row['level'] == 'shs';
    // Same generated section formats as sections_screen.dart.
    final match =
        (shs
                ? RegExp(r'^([A-Z][A-Z0-9-]*)(11|12)-[A-Z]$')
                : RegExp(r'^([A-Z][A-Z0-9-]*)([1-4])([12])[A-Z]$'))
            .firstMatch(section);
    final known = match != null && (shs || match[3] == row['term'].toString());
    final program = row['program_code']?.toString() ?? (known ? match[1]! : '');
    final year =
        int.tryParse('${row['year_level']}') ??
        (known ? int.parse(match[2]!) : 0);
    final grade = shs && year > 0
        ? 'Grade ${year < 10 ? year + 10 : year}'
        : !shs && year > 0 && year <= 4
        ? const ['1st year', '2nd year', '3rd year', '4th year'][year - 1]
        : '';
    return [section, program, grade].where((s) => s.isNotEmpty).join(' · ');
  }

  String subjectLabel(CalendarData row) {
    final code = (row['code'] ?? '').toString().trim();
    return [
      if (code.isNotEmpty) code,
      '${row['name']}${row['teacher_id'] == null ? '' : ' (assigned)'}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context, r = selected;
    final title = !replacing
        ? 'Assign teacher'
        : mandatory
        ? 'Replace teacher'
        : 'Change teacher';
    final teachers = widget.m
        .items('teachers')
        .where((t) => t['id'] != r['teacher_id'])
        .toList();
    final names = <String>{},
        repeated = <String>{
          for (final t in teachers)
            if (!names.add(t['name'])) t['name'],
        };
    final version = (r['curriculum_version'] ?? '').toString().trim();
    final meta = [
      if (version.isNotEmpty) 'Curriculum $version',
      _period(r['term'], r['level'] == 'shs'),
      'SY ${r["school_year"].toString().replaceAll("-", "–")}',
    ].join(' · ');
    final compact = MediaQuery.sizeOf(c).width < 480;
    final pad = compact ? 16.0 : 23.0;
    final dark = _dark(c);
    final ink = _ink(c), muted = _muted(c), line = _line(c);
    final outline = dark
        ? CmTheme.hairlineDividerDark
        : const Color(0xffd7dcdf);
    final ring = dark ? const Color(0xff92b7ff) : const Color(0xff4d82e7);
    const gap = SizedBox(height: 14.5);
    final dim =
        MediaQuery.sizeOf(c).height - MediaQuery.viewInsetsOf(c).bottom < 420;
    final divider = Divider(height: 1, thickness: 1, color: line);
    TextStyle style(double size, {int weight = 4, Color? color}) => _style(
      c,
      size,
      weight: weight,
      color: color,
    ).copyWith(fontFamily: CmTheme.fontFamily);
    final radius = BorderRadius.circular(9);
    InputDecoration decoration() => InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: 13.5,
      ),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: ring, width: 2),
      ),
    );
    final arrow = Icon(
      Icons.keyboard_arrow_down_rounded,
      color: muted,
      size: 17,
    );
    Widget field(String label, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: style(14, weight: 7)),
        const SizedBox(height: 7),
        child,
      ],
    );
    Widget selector(
      String label,
      String value,
      Map<String, String> options,
      ValueChanged<String> onChange,
    ) => field(
      label,
      DropdownButtonFormField<String>(
        key: ValueKey('assignment-$label-$value'),
        initialValue: value,
        isExpanded: true,
        style: style(14.4).copyWith(letterSpacing: -.16),
        menuMaxHeight: 300,
        dropdownColor: _surface(c),
        icon: arrow,
        decoration: decoration(),
        selectedItemBuilder: compact && label == 'Subject'
            ? (_) => [
                for (final text in options.values)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      text.replaceFirst(RegExp(r' \(assigned\)$'), ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ]
            : null,
        items: [
          for (final item in options.entries)
            DropdownMenuItem(
              value: item.key,
              child: Text(
                item.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: busy
            ? null
            : (v) {
                if (v != null && v != value) onChange(v);
              },
      ),
    );
    final teacherField = field(
      replacing ? 'New teacher' : 'Teacher',
      mandatory
          ? DropdownButtonFormField<int>(
              key: ObjectKey(r),
              initialValue: next,
              isExpanded: true,
              style: style(14.4).copyWith(letterSpacing: -.16),
              menuMaxHeight: 300,
              icon: arrow,
              hint: Text('Choose a teacher', style: style(14.4)),
              decoration: decoration(),
              items: [
                for (final t in teachers)
                  DropdownMenuItem<int>(
                    value: t['id'],
                    child: Text(
                      '${t["name"]} · #${t["id"]}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      next = v;
                      error = null;
                    }),
            )
          : _TeacherPicker(
              key: ObjectKey(r),
              value: next,
              enabled: !busy && teachers.isNotEmpty,
              focusOnOpen: replacing && !compact,
              labels: {
                for (final t in teachers)
                  t['id']: repeated.contains(t['name'])
                      ? '${t["name"]} · #${t["id"]}'
                      : t['name'],
              },
              onChanged: (v) => setState(() {
                next = v;
                error = null;
              }),
            ),
    );
    final warn = _color(c, _Tone.amber);
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(pad, 19, pad, 19),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: style(20, weight: 7).copyWith(letterSpacing: -.6),
                ),
                const SizedBox(height: 4),
                Text(
                  '${r["section"]} · ${r["name"]}',
                  style: style(
                    13.3,
                    color: muted,
                  ).copyWith(letterSpacing: -.23),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 36,
            height: 36,
            child: IconButton(
              tooltip: 'Close',
              padding: EdgeInsets.zero,
              onPressed: busy ? null : () => Navigator.pop(c),
              icon: Icon(Icons.close, size: 20, color: muted),
            ),
          ),
        ],
      ),
    );
    final body = Padding(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: 21.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          selector(
            'Section',
            r['section'],
            {for (final s in choices) s['section']: sectionLabel(s)},
            (v) {
              final options = choices.where((e) => e['section'] == v);
              choose(
                options.firstWhere(
                  (e) => e['teacher_id'] == null,
                  orElse: () => options.first,
                ),
              );
            },
          ),
          gap,
          selector('Subject', '${choices.indexOf(r)}', {
            for (final e in choices.asMap().entries)
              if (e.value['section'] == r['section'])
                '${e.key}': subjectLabel(e.value),
          }, (v) => choose(choices[int.parse(v)])),
          gap,
          if (replacing) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _wash(c, _Tone.amber),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.people_outline, size: 19, color: warn),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Currently assigned to ${r["teacher_name"] ?? "this teacher"}',
                          style: style(14, weight: 7, color: warn),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Saving replaces this teacher for this subject and section only.',
                          style: style(
                            13.5,
                            color: warn,
                          ).copyWith(letterSpacing: -.20),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            gap,
          ],
          teacherField,
          if (teachers.isEmpty)
            Text(
              'No other active teachers available.',
              style: style(13, color: muted),
            ),
          if (replacing && (mandatory || next != null)) ...[
            gap,
            Text(
              'The new teacher will have access to this class roster, assessments and saved scores. The previous teacher will lose access to this class.',
              style: style(13, color: muted),
            ),
            gap,
            TextField(
              key: ObjectKey(r),
              maxLength: 500,
              maxLines: 2,
              enabled: !busy,
              onChanged: (s) => reason = s,
              controller: reasonInput,
              decoration: decoration().copyWith(
                labelText: mandatory
                    ? 'Reason (required)'
                    : 'Reason (optional)',
              ),
            ),
          ],
          gap,
          Text(
            meta,
            style: style(13.3, color: muted).copyWith(letterSpacing: -.23),
          ),
          if (error != null) _warning(c, error!),
        ],
      ),
    );
    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: ink,
            side: BorderSide(color: outline),
            textStyle: style(14, weight: 7),
            minimumSize: const Size(0, 41),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16),
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          onPressed: busy ? null : () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: dark ? CmTheme.navyTint : const Color(0xff192b4c),
            foregroundColor: dark ? CmTheme.navy : Colors.white,
            textStyle: style(14, weight: 7),
            minimumSize: const Size(0, 41),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16),
            shape: RoundedRectangleBorder(borderRadius: radius),
          ),
          onPressed: teachers.isEmpty || busy ? null : save,
          child: Text(
            busy
                ? 'Saving…'
                : mandatory
                ? 'Transfer class records'
                : title,
          ),
        ),
      ],
    );
    final unassign = Tooltip(
      message: 'A replacement teacher is required for this class.',
      child: TextButton(
        style: TextButton.styleFrom(
          disabledForegroundColor: dark
              ? const Color(0xffffb2bf)
              : const Color(0xffb3243f),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: style(14, weight: 7),
        ),
        onPressed: null,
        child: const Text('Unassign'),
      ),
    );
    final footer = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: pad,
        vertical: compact ? 12 : 18.5,
      ),
      child: LayoutBuilder(
        builder: (c, b) {
          if (!replacing || mandatory)
            return Align(alignment: Alignment.centerRight, child: actions);
          if (b.maxWidth < 355 || MediaQuery.textScalerOf(c).scale(14) > 17)
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(alignment: Alignment.centerLeft, child: unassign),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            );
          return Row(
            children: [
              unassign,
              Expanded(child: actions),
            ],
          );
        },
      ),
    );
    return PopScope(
      canPop: !busy,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
        child: Dialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 16,
            vertical: dim ? 6 : 16,
          ),
          constraints: const BoxConstraints(maxWidth: 500),
          backgroundColor: _surface(c),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: line),
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!dim) ...[heading, divider],
              Flexible(
                child: SingleChildScrollView(
                  child: dim
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [heading, divider, body, divider, footer],
                        )
                      : body,
                ),
              ),
              if (!dim) ...[divider, footer],
            ],
          ),
        ),
      ),
    );
  }
}

class _TeacherPicker extends StatefulWidget {
  const _TeacherPicker({
    super.key,
    required this.value,
    required this.labels,
    required this.enabled,
    required this.onChanged,
    required this.focusOnOpen,
  });
  final int? value;
  final Map<int, String> labels;
  final bool enabled, focusOnOpen;
  final ValueChanged<int?> onChanged;
  @override
  State<_TeacherPicker> createState() => _TeacherPickerState();
}

class _TeacherPickerState extends State<_TeacherPicker> {
  bool opened = false, focused = false;
  Future<void> open() async {
    if (opened || !widget.enabled) return;
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    final choices = <int, String>{-1: 'Choose a teacher', ...widget.labels};
    final mobile = MediaQuery.sizeOf(context).width < 550;
    final h =
        (mobile ? 44.0 : 26.0) *
        MediaQuery.textScalerOf(context).scale(14) /
        14;
    final above = rect.top - 12, below = overlay.size.height - rect.bottom - 12;
    final up = above > below;
    final height = (choices.length * h + 2).clamp(
      0.0,
      (up ? above : below).clamp(100.0, 380.0),
    );
    final top = up ? rect.top - height : rect.bottom;
    setState(() => opened = true);
    try {
      final picked = await showMenu<int>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(rect.left, top, rect.width, 0),
          Offset.zero & overlay.size,
        ),
        constraints: BoxConstraints(
          minWidth: rect.width,
          maxWidth: rect.width,
          maxHeight: height,
        ),
        menuPadding: EdgeInsets.zero,
        elevation: 2,
        shadowColor: Colors.black26,
        surfaceTintColor: Colors.transparent,
        color: _surface(context),
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Color(0xff858b95)),
        ),
        items: [
          for (final e in choices.entries)
            PopupMenuItem<int>(
              value: e.key,
              height: h,
              padding: EdgeInsets.zero,
              child: _RosterLine(
                text: e.value,
                height: h,
                selected: (widget.value ?? -1) == e.key,
              ),
            ),
        ],
      );
      if (mounted && picked != null)
        widget.onChanged(picked == -1 ? null : picked);
    } finally {
      if (mounted) setState(() => opened = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final highlight = opened || focused;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: highlight
            ? [
                BoxShadow(
                  color: _dark(c)
                      ? const Color(0xff92b7ff)
                      : const Color(0xff4d82e7),
                  spreadRadius: 4,
                ),
                BoxShadow(color: _surface(c), spreadRadius: 1.5),
              ]
            : null,
      ),
      child: OutlinedButton(
        onPressed: widget.enabled ? open : null,
        autofocus: widget.focusOnOpen,
        onFocusChange: (b) {
          if (mounted) setState(() => focused = b);
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 43),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: _surface(c),
          overlayColor: Colors.transparent,
          side: BorderSide(
            color: _dark(c) ? _line(c) : const Color(0xffd7dcdf),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.labels[widget.value] ?? 'Choose a teacher',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _style(
                  c,
                  14.4,
                  weight: 4,
                ).copyWith(fontFamily: CmTheme.fontFamily),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: _muted(c)),
          ],
        ),
      ),
    );
  }
}

class _RosterLine extends StatefulWidget {
  const _RosterLine({
    required this.text,
    required this.height,
    required this.selected,
  });
  final String text;
  final double height;
  final bool selected;
  @override
  State<_RosterLine> createState() => _RosterLineState();
}

class _RosterLineState extends State<_RosterLine> {
  bool hovered = false;
  @override
  Widget build(BuildContext c) {
    final active = hovered || widget.selected;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: Container(
        height: widget.height,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        color: active ? const Color(0xff1967cc) : _surface(c),
        child: Text(
          widget.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _style(
            c,
            14.5,
            weight: 4,
            color: active ? Colors.white : _ink(c),
          ).copyWith(fontFamily: CmTheme.fontFamily),
        ),
      ),
    );
  }
}
