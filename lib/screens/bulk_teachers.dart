part of 'teachers_admin_screen.dart';

bool _attention(String? status) => const {
  'failed',
  'verify address',
  'expired',
  'unconfirmed',
}.contains(status);
String _inviteLabel(String status) => switch (status) {
  'failed' => 'Invitation failed',
  'delivered' => 'Accepted by recipient server',
  'submitted' => 'Invitation submitted',
  'delayed' => 'Delivery delayed',
  'sending' => 'Submitting invitation',
  'expired' => 'Invitation expired',
  'verify address' => 'Verify address',
  _ => 'Delivery unconfirmed',
};

class _BulkTeachers extends StatefulWidget {
  const _BulkTeachers({
    required this.departments,
    required this.existing,
    required this.create,
    required this.refresh,
    required this.assign,
    required this.correct,
  });
  final List<String> departments;
  final List<Map<String, dynamic>> Function() existing;
  final Future<Map<String, dynamic>> Function(TeacherDraft) create;
  final Future<void> Function() refresh;
  final Future<void> Function(Map<String, dynamic>) assign, correct;
  @override
  State<_BulkTeachers> createState() => _BulkTeachersState();
}

class _BulkTeachersState extends State<_BulkTeachers> {
  List<TeacherDraft> rows = [];
  final saved = <TeacherDraft, Map<String, dynamic>>{};
  final failures = <TeacherDraft, String>{};
  bool busy = false, review = false, results = false;
  String message = '';
  static const excel = XTypeGroup(
    label: 'Excel workbook',
    extensions: ['xlsx'],
    mimeTypes: [TeacherExcel.mime],
    uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet'],
  );
  static const types = [
    excel,
    XTypeGroup(
      label: 'CSV',
      extensions: ['csv'],
      mimeTypes: ['text/csv'],
      uniformTypeIdentifiers: ['public.comma-separated-values-text'],
    ),
  ];
  late List<String> _departments = TeacherExcel.options(widget.departments);

  Future<void> _reloadDepartments() async {
    final token = await AuthStorage.getToken();
    if (token == null || token.isEmpty) {
      throw const FormatException('Sign in again to load departments.');
    }
    try {
      _departments = TeacherExcel.options(
        await ApiService.getTeacherDepartments(token)
            .timeout(const Duration(seconds: 20)),
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'Could not refresh departments. Check your connection and try again.',
      );
    }
  }

  Future<void> template() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await _reloadDepartments();
      if (!mounted) return;
      const name = 'CheckMate_Teacher_Emails.xlsx';
      final file = XFile.fromData(
        TeacherExcel.build(_departments),
        name: name,
        mimeType: TeacherExcel.mime,
      );
      if (kIsWeb) {
        await file.saveTo(name);
      } else if ([
        TargetPlatform.iOS,
        TargetPlatform.android,
      ].contains(defaultTargetPlatform)) {
        final box = context.findRenderObject() as RenderBox;
        await SharePlus.instance.share(
          ShareParams(
            files: [file],
            sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
          ),
        );
      } else {
        final location = await getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: const [excel],
        );
        if (location != null) await file.saveTo(location.path);
      }
    } on FormatException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Could not save the Excel template.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> upload() async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final file = await openFile(acceptedTypeGroups: types);
      if (file == null) return;
      if (await file.length() > 1000000) {
        throw const FormatException('Use a workbook or CSV under 1 MB.');
      }
      final data = await file.readAsBytes();
      final name = file.name.toLowerCase();
      final next = name.endsWith('.xlsx')
          ? TeacherExcel.parse(data)
          : name.endsWith('.csv')
          ? parseTeachers(utf8.decode(data))
          : throw const FormatException(
              'Choose an .xlsx workbook or CSV file.',
            );
      await _reloadDepartments();
      for (final r in next) {
        final matched = _departments.where(
          (d) => d.toLowerCase() == r.department.toLowerCase(),
        );
        if (matched.isNotEmpty) r.department = matched.first;
      }
      if (!mounted) return;
      if (rows.isNotEmpty) {
        final replace = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Replace draft rows?'),
            content: Text('Load ${next.length} teachers from the new file?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Replace'),
              ),
            ],
          ),
        );
        if (!mounted || replace != true) return;
      }
      rows = next;
      message = '';
      failures.clear();
    } on FormatException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Could not read this file. Use the Excel template from Step 1 or a UTF-8 CSV.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Map<TeacherDraft, String> errors() {
    final used = widget
        .existing()
        .map((t) => _tEmail(t).trim().toLowerCase())
        .toSet();
    final counts = <String, int>{};
    for (final r in rows) {
      counts[r.login] = (counts[r.login] ?? 0) + 1;
    }
    final out = <TeacherDraft, String>{};
    for (final r in rows) {
      final error = r.email.trim().isEmpty
          ? 'Enter the teacher email.'
          : !r.validEmail
          ? 'Enter a teacher email at malolos.sti.edu.ph.'
          : used.contains(r.login)
          ? 'Email already registered.'
          : counts[r.login]! > 1
          ? 'Duplicate email in this upload.'
          : !_departments.contains(r.department)
          ? (r.department.isEmpty
                ? 'Select a department.'
                : 'Unknown department “${r.department}”. Select a current department.')
          : _Identity.nameError(
                  r.first,
                  label: 'First name',
                  isRequired: true,
                ) ??
                _Identity.nameError(
                  r.last,
                  label: 'Last name',
                  isRequired: true,
                );
      if (error != null) out[r] = error;
    }
    return out;
  }

  Future<void> submit() async {
    if (busy || rows.isEmpty || errors().isNotEmpty) return;
    setState(() {
      busy = true;
      failures.clear();
      message = 'Starting import…';
    });
    var index = 0;
    for (final r in rows) {
      if (!mounted) return;
      setState(
        () => message = 'Creating ${++index} of ${rows.length} · ${r.login}',
      );
      try {
        final t = await widget.create(r);
        saved[r] = {
          ...t,
          'invite_status': t['link_sent'] == true ? 'submitted' : 'failed',
        };
      } on TimeoutException {
        failures[r] =
            'Response timed out. Check the directory before retrying.';
        break;
      } catch (e) {
        failures[r] = _clean(e);
      }
      if (index < rows.length)
        await Future<void>.delayed(const Duration(milliseconds: 550));
    }
    if (!mounted) return;
    await widget.refresh();
    if (!mounted) return;
    setState(() {
      busy = false;
      results = true;
      review = false;
      message =
          '${saved.length} created · ${rows.length - saved.length} unresolved. Submission does not confirm delivery.';
    });
  }

  Future<void> action(Future<void> Function() task) async {
    setState(() => busy = true);
    try {
      await task();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget outcome(TeacherDraft r) {
    final original = saved[r];
    if (original == null)
      return ListTile(
        title: Text(r.login),
        subtitle: Text(failures[r] ?? 'Not attempted.'),
      );
    final matches = widget.existing().where(
      (item) => _tId(item) == _tId(original),
    );
    final current = matches.isEmpty ? original : matches.first;
    final status = current['invite_status']?.toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _tName(current),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Text(_tEmail(current)),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(status == null ? 'Account created' : _inviteLabel(status)),
              if (_attention(status))
                TextButton(
                  onPressed: busy
                      ? null
                      : () => action(() => widget.correct(current)),
                  child: const Text('Correct & resend'),
                ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => action(() => widget.assign(current)),
                child: const Text('Assign'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget editor(TeacherDraft r, String? error, bool narrow) {
    InputDecoration cell(String label) {
      final border = OutlineInputBorder(
        borderSide: BorderSide(color: CmTheme.hairline(context)),
        borderRadius: BorderRadius.circular(9),
      );
      return InputDecoration(
        isDense: true,
        labelText: narrow ? label : null,
        hintText: label,
        filled: true,
        fillColor: CmTheme.cardSurface(context),
        border: border,
        enabledBorder: border,
        contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 11),
      );
    }

    final style = TextStyle(fontSize: 13, color: CmTheme.primaryInk(context));
    void changed(void Function() fn) => setState(() {
      fn();
      failures.remove(r);
    });
    Widget field(
      String label,
      String value,
      ValueChanged<String> onChange, {
      bool email = false,
    }) => TextFormField(
      key: ValueKey(email ? label : '$label-${r.login}'),
      initialValue: value,
      keyboardType: email ? TextInputType.emailAddress : TextInputType.name,
      enabled: !busy,
      style: style,
      decoration: cell(label),
      onChanged: (v) => changed(() => onChange(v)),
    );
    final fields = [
      field('STI Email', r.email, (v) {
        r.email = v;
        r.suggest();
      }, email: true),
      field('First Name', r.first, (v) {
        r.first = v;
        r.firstEdited = v.trim().isNotEmpty;
      }),
      field('Last Name', r.last, (v) {
        r.last = v;
        r.lastEdited = v.trim().isNotEmpty;
      }),
      DropdownButtonFormField<String>(
        key: ValueKey((r.department, _departments.contains(r.department))),
        isExpanded: true,
        initialValue: _departments.contains(r.department) ? r.department : null,
        style: style,
        decoration: cell('Department'),
        items: [
          for (final d in _departments)
            DropdownMenuItem(
              value: d,
              child: Text(d, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: busy ? null : (v) => changed(() => r.department = v ?? ''),
      ),
    ];
    final remove = IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 36),
      tooltip: 'Remove row',
      onPressed: busy
          ? null
          : () => setState(() {
              rows.remove(r);
              failures.remove(r);
            }),
      icon: const Icon(Icons.close, size: 18),
    );
    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (narrow) ...[
            Row(
              children: [
                Expanded(child: fields[0]),
                remove,
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: fields[1]),
                const SizedBox(width: 8),
                Expanded(child: fields[2]),
              ],
            ),
            const SizedBox(height: 14),
            fields[3],
          ] else
            _grid(fields, remove),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Color get _ink => CmTheme.primaryInk(context);
  Color get _muted => CmTheme.mutedInk(context);
  Color get _line => CmTheme.hairline(context);
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  Color get _soft => _dark ? const Color(0xff1b2940) : const Color(0xfff7f9fc);

  Widget _grid(List<Widget> cells, Widget end) => Row(
    children: [
      for (var i = 0; i < 4; i++) ...[
        Expanded(flex: (const [200, 94, 94, 108])[i], child: cells[i]),
        const SizedBox(width: 8),
      ],
      SizedBox(width: 32, child: end),
    ],
  );

  Widget _step(
    int number,
    IconData icon,
    String title,
    String detail,
    VoidCallback callback,
  ) {
    return OutlinedButton(
      onPressed: busy ? null : callback,
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        foregroundColor: _ink,
        side: BorderSide(color: _line),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _soft,
              border: Border.all(color: _line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'STEP $number',
                  style: TextStyle(
                    fontSize: 10,
                    color: _muted,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                  ),
                ),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    color: _muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _top(double width, int count) {
    final download = _step(
      1,
      Icons.download_outlined,
      'Download template',
      'Excel with department dropdown',
      template,
    );
    final pick = _step(
      2,
      Icons.upload_file,
      'Upload filled template',
      'Choose your completed .xlsx or CSV',
      upload,
    );
    final warning = _dark ? const Color(0xffffcc80) : const Color(0xff905606);
    final success = _dark ? const Color(0xff72dfc2) : const Color(0xff087456);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (width >= 440) ...[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: CmTheme.navy,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.people_outline,
                  size: 25,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    results
                        ? 'Activation results'
                        : review
                        ? 'Review teacher accounts'
                        : 'Bulk create teachers',
                    style: TextStyle(
                      fontSize: width < 440 ? 19 : 22,
                      color: _ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_on_outlined, size: 15, color: _muted),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          teacherBranch,
                          style: TextStyle(fontSize: 13, color: _muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: busy ? null : () => Navigator.pop(context),
              icon: Icon(Icons.close, color: _muted),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12, top: 8),
            child: Text(message, style: TextStyle(color: _ink)),
          ),
        if (!review && !results) ...[
          if (width < 590)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [download, const SizedBox(height: 8), pick],
            )
          else
            Row(
              children: [
                Expanded(child: download),
                const SizedBox(width: 14),
                Expanded(child: pick),
              ],
            ),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 15),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: _dark ? _soft : const Color(0xfff1f6fc),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: _muted, size: 19),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'Start in row 2 of Teachers. Enter full STI emails and choose departments from the dropdown. See Instructions in Excel. After upload, check the suggested names and spacing.',
                    style: TextStyle(
                      fontSize: 13,
                      color: _dark ? _ink : const Color(0xff344864),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Teacher details · ${rows.length}',
                      style: TextStyle(
                        fontSize: 14,
                        color: _ink,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          count == 0
                              ? Icons.check
                              : Icons.warning_amber_rounded,
                          color: count == 0 ? success : warning,
                          size: 16,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            count == 0 ? 'No issues' : '$count to correct',
                            style: TextStyle(
                              fontSize: 12,
                              color: count == 0 ? success : warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ink,
                  side: BorderSide(color: _line),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: busy || rows.length >= 500
                    ? null
                    : () => setState(() {
                        rows.insert(0, TeacherDraft('', ''));
                      }),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add row', style: TextStyle(fontSize: 13)),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ] else if (review)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Text(
              'Verify the names and addresses against the faculty roster. Each teacher receives a temporary password valid for 30 minutes and must change it on first login.',
            ),
          ),
      ],
    );
  }

  Widget _footer(bool compact, bool blocked) {
    final buttons = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        if (results) ...[
          TextButton(
            onPressed: busy ? null : () => action(widget.refresh),
            child: const Text('Refresh status'),
          ),
          if (saved.length < rows.length)
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      rows.removeWhere(saved.containsKey);
                      saved.clear();
                      results = false;
                      message = 'Review unresolved rows before retrying.';
                    }),
              child: const Text('Review unresolved'),
            ),
          FilledButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ] else ...[
          TextButton(
            onPressed: busy
                ? null
                : () {
                    if (review) {
                      setState(() => review = false);
                    } else {
                      Navigator.pop(context);
                    }
                  },
            child: Text(
              review ? 'Back' : 'Cancel',
              style: TextStyle(color: _muted),
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: CmTheme.navy,
              foregroundColor: Colors.white,
              disabledBackgroundColor: _dark ? _soft : const Color(0xffe5eaf1),
              disabledForegroundColor: _muted,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: blocked
                ? null
                : () {
                    if (review) {
                      submit();
                    } else {
                      setState(() {
                        review = true;
                        message = '';
                      });
                    }
                  },
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(
              review ? 'Create & send invites' : 'Review accounts',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 18),
      child: compact || review || results
          ? buttons
          : Row(
              children: [
                Expanded(
                  child: Text(
                    'No emails are sent during review',
                    style: TextStyle(color: _muted, fontSize: 12),
                  ),
                ),
                Flexible(flex: 2, fit: FlexFit.tight, child: buttons),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final invalid = errors();
    final editing = !review && !results;
    final size = MediaQuery.sizeOf(context);
    final radius = BorderRadius.circular(14);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: CmTheme.cardSurface(context),
        insetPadding: EdgeInsets.symmetric(
          horizontal: size.width * .02,
          vertical: size.height * .025,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 875),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              size.width < 740 ? 16 : 28,
              20,
              size.width < 740 ? 16 : 28,
              0,
            ),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final narrow = bounds.maxWidth < 688;
                final scrollFooter =
                    bounds.maxHeight < 360 || bounds.maxWidth < 380;
                final footer = _footer(
                  narrow,
                  busy || rows.isEmpty || invalid.isNotEmpty,
                );
                final labels = editing && !narrow;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: CustomScrollView(
                        key: ValueKey((review, results)),
                        shrinkWrap: true,
                        slivers: [
                          SliverToBoxAdapter(
                            child: _top(bounds.maxWidth, invalid.length),
                          ),
                          if (labels)
                            PinnedHeaderSliver(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: _soft,
                                  border: Border.all(color: _line),
                                  borderRadius: BorderRadius.vertical(
                                    top: radius.topLeft,
                                  ),
                                ),
                                child: _grid([
                                  for (final text in [
                                    'STI email',
                                    'First name',
                                    'Last name',
                                    'Department',
                                  ])
                                    Text(
                                      text,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _muted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ], const SizedBox.shrink()),
                              ),
                            ),
                          SliverList.builder(
                            itemCount: rows.isEmpty ? 1 : rows.length,
                            itemBuilder: (context, index) {
                              final r = rows.isEmpty ? null : rows[index];
                              final error = invalid[r];
                              final first = !labels && index == 0;
                              final last =
                                  r == null || index == rows.length - 1;
                              return Container(
                                key: ObjectKey(r),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: editing && error != null
                                      ? (_dark
                                            ? const Color(0xff352b21)
                                            : const Color(0xfffffbf4))
                                      : CmTheme.cardSurface(context),
                                  border: Border.all(color: _line),
                                  borderRadius: BorderRadius.vertical(
                                    top: first ? radius.topLeft : Radius.zero,
                                    bottom: last
                                        ? radius.bottomLeft
                                        : Radius.zero,
                                  ),
                                ),
                                child: r == null
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 28,
                                        ),
                                        child: Text(
                                          'Upload a workbook or add a row to begin.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: _muted,
                                          ),
                                        ),
                                      )
                                    : results
                                    ? outcome(r)
                                    : review
                                    ? ListTile(
                                        title: Text('${r.first} ${r.last}'),
                                        subtitle: Text(
                                          '${r.login}\n${r.department}',
                                        ),
                                      )
                                    : editor(r, error, narrow),
                              );
                            },
                          ),
                          if (scrollFooter) SliverToBoxAdapter(child: footer),
                        ],
                      ),
                    ),
                    if (!scrollFooter) footer,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
