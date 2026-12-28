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

Future<void> _assignments(
  BuildContext context,
  CalendarController model,
) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _AssignmentList(model),
  );
}

class _AssignmentList extends StatefulWidget {
  const _AssignmentList(this.m);
  final CalendarController m;
  @override
  State<_AssignmentList> createState() => _AssignmentListState();
}

class _AssignmentListState extends State<_AssignmentList> {
  String search = '';
  bool history = false;
  Future<void> edit(CalendarData row) async {
    final m = widget.m;
    final success = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeacherChange(m, row),
    );
    if (mounted && success == true) {
      await m.refresh(selectYear: m.year, selectTerm: m.term);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    return ListenableBuilder(
      listenable: m,
      builder: (c, _) {
        final rows = m
            .items(history ? 'history' : 'loads')
            .where(
              (r) => [
                r['section'],
                r['code'],
                r['name'],
                r['teacher_name'],
                r['subject_name'],
                r['previous_name'],
                r['next_name'],
              ].join(' ').toLowerCase().contains(search),
            )
            .toList();
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          title: Text('Teacher assignments', style: _style(c, 20, weight: 7)),
          content: SizedBox(
            width: 660,
            height: 470,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'SY ${m.year} · ${_period(m.term, m.shs)}',
                      style: _style(c, 13),
                    ),
                    TextButton(
                      onPressed: () => setState(() => history = !history),
                      child: Text(
                        history ? 'Show assignments' : 'Replacement history',
                      ),
                    ),
                  ],
                ),
                TextField(
                  onChanged: (s) =>
                      setState(() => search = s.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    hintText: 'Subject, section or teacher',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (m.busy) const LinearProgressIndicator(),
                if (m.error != null) _warning(c, m.error!),
                if (rows.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        search.isNotEmpty
                            ? 'No matching records.'
                            : history
                            ? 'No recorded replacements.'
                            : 'Create sections and publish a curriculum to see assignments.',
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => Divider(color: _line(c)),
                      itemBuilder: (c, i) {
                        final r = rows[i];
                        if (history) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${r["section"]} · ${r["subject_name"]}',
                                  style: _style(c, 14, weight: 7),
                                ),
                                Text(
                                  '${r["previous_name"]} → ${r["next_name"]}',
                                ),
                                if ((r['reason'] ?? '').toString().isNotEmpty)
                                  Text(r['reason']),
                                Text(
                                  '${r["admin"]} · ${r["changed"]} PHT',
                                  style: _style(c, 12, color: _muted(c)),
                                ),
                              ],
                            ),
                          );
                        }
                        final assigned = r['teacher_id'] != null;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${r["section"]} · ${r["name"]}',
                                      style: _style(c, 14, weight: 7),
                                    ),
                                    Text(
                                      r['pending'] == true
                                          ? 'Finalize elective first'
                                          : r['teacher_name'] ?? 'Unassigned',
                                      style: _style(c, 13, color: _muted(c)),
                                    ),
                                  ],
                                ),
                              ),
                              if (r['pending'] != true &&
                                  m.phase != 'Completed')
                                TextButton(
                                  onPressed: m.busy ? null : () => edit(r),
                                  child: Text(assigned ? 'Replace' : 'Assign'),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

class _TeacherChange extends StatefulWidget {
  const _TeacherChange(this.m, this.row);
  final CalendarController m;
  final CalendarData row;
  @override
  State<_TeacherChange> createState() => _TeacherChangeState();
}

class _TeacherChangeState extends State<_TeacherChange> {
  bool busy = false;
  int? next;
  String reason = '';
  String? error;
  bool get replacing => widget.row['teacher_id'] != null;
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
      final row = widget.row;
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

  @override
  Widget build(BuildContext context) {
    final c = context, r = widget.row;
    final list = widget.m
        .items('teachers')
        .where((t) => t['id'] != r['teacher_id']);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(replacing ? 'Replace teacher' : 'Assign teacher'),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${r["section"]} · ${r["name"]}',
                style: _style(c, 16, weight: 7),
              ),
              Text(
                'SY ${r["school_year"]} · ${_period(r["term"], r["level"] == "shs")}',
                style: _style(c, 13, color: _muted(c)),
              ),
              const SizedBox(height: 14),
              if (replacing)
                Text(
                  '${r["teacher_name"]} will lose access to this class. Its roster, assessments, and saved scores will be available to the new teacher. Other sections keep their records.',
                  style: _style(c, 14),
                ),
              const SizedBox(height: 18),
              if (list.isEmpty)
                const Text('No other active teachers available.')
              else
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'New teacher',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final t in list)
                      DropdownMenuItem<int>(
                        value: t['id'],
                        child: Text(
                          '${t["name"]} · #${t["id"]}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: busy ? null : (v) => setState(() => next = v),
                ),
              if (replacing) ...[
                const SizedBox(height: 16),
                TextField(
                  maxLength: 500,
                  maxLines: 2,
                  enabled: !busy,
                  onChanged: (s) => reason = s,
                  decoration: InputDecoration(
                    labelText: mandatory
                        ? 'Reason (required)'
                        : 'Reason (optional)',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              if (error != null) _warning(c, error!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: list.isEmpty || busy ? null : save,
            child: Text(
              busy
                  ? 'Saving…'
                  : replacing
                  ? 'Transfer class records'
                  : 'Assign',
            ),
          ),
        ],
      ),
    );
  }
}
