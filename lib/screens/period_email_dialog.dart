import 'package:flutter/material.dart';

import '../theme/cm_theme.dart';

typedef GradeRecipient = ({int id, String name, String number});
typedef PeriodRequest = Future<Map<String, dynamic>> Function(
  String period,
  int? student,
  bool all,
  String? ticket,
);

class PeriodEmailDialog extends StatefulWidget {
  const PeriodEmailDialog({
    super.key,
    required this.section,
    required this.students,
    required this.periods,
    required this.initial,
    required this.request,
  });
  final List<GradeRecipient> students;
  final String section, initial;
  final Map<String, String> periods;
  final PeriodRequest request;
  @override
  State<PeriodEmailDialog> createState() => _EmailState();
}

class _EmailState extends State<PeriodEmailDialog> {
  late String period = widget.periods.containsKey(widget.initial)
      ? widget.initial
      : widget.periods.keys.first;
  GradeRecipient? selected;
  String search = '';
  bool all = false, busy = false, review = false, sending = false, done = false;
  int generation = 0, index = 0;
  Map<String, dynamic>? data;
  String? error;
  List<Map> list(String key) =>
      (data?[key] as List?)?.whereType<Map>().toList() ?? [];
  int count(String k) => data?[k] as int? ?? 0;
  Color get ink => CmTheme.primaryInk(context);
  Color get muted => CmTheme.mutedInk(context);
  Color get border => CmTheme.brandStroke(context);
  bool get test => data?['test_mode'] == true;
  String nameOf(Map row) => test
      ? 'Sample student'
      : widget.students
                .where((s) => s.id == row['student_id'])
                .map((s) => '${s.name} · ${s.number}')
                .firstOrNull ??
            'Refresh roster';
  static const reasons = {
    'skipped_no_email': 'Missing, invalid or shared school email',
    'skipped_duplicate': 'Already sent or in progress',
    'skipped_not_final': 'Score needs review or classification',
    'skipped_needs_review': 'Check delivery in Resend before retrying',
    'skipped_changed': 'Record changed or already claimed',
    'needs_review': 'Delivery unconfirmed. Check Resend',
    'failed': 'Rejected by Resend',
    'not_attempted': 'Not attempted. Preview again to continue',
  };
  void change(VoidCallback edit) {
    generation++;
    setState(() {
      edit();
      data = null;
      error = null;
      index = 0;
      review = false;
      busy = false;
      search = '';
    });
    if (all || selected != null) load();
  }

  Future<void> load({bool send = false}) async {
    if (busy || done || (!all && selected == null)) return;
    final ticket = send ? (data?['preview_id'] as String?) : null;
    if (send && (!review || ticket == null || count('eligible') < 1)) return;
    final seq = ++generation;
    setState(() {
      busy = true;
      sending = send;
      error = null;
    });
    try {
      final result = await widget.request(
        period,
        all ? null : selected!.id,
        all,
        ticket,
      );
      if (!mounted || generation != seq) return;
      final n = result['eligible'] as int;
      if (result['grading_period'] != period ||
          result['all_students'] != all ||
          result['test_mode'] is! bool ||
          n < 0 ||
          ((!all || result['test_mode'] == true) && n > 1) ||
          (!send &&
              n > 0 &&
              (result['preview_id'] is! String ||
                  result['cards'] is! List ||
                  (result['cards'] as List).length != n)))
        throw const FormatException();
      if (!send && n > 0 && result['test_mode'] == false) {
        final ids = (result['cards'] as List)
            .map((r) => r['student_id'] as int)
            .toSet();
        if (ids.length != n ||
            (!all && !ids.contains(selected!.id)) ||
            !widget.students.map((s) => s.id).toSet().containsAll(ids))
          throw const FormatException();
      }
      data = result;
      done = send;
      review = false;
    } catch (e) {
      if (!mounted || generation != seq) return;
      data = null;
      review = false;
      final msg = e.toString();
      error = msg.startsWith('Exception: ') && msg.length < 240
          ? msg.substring(11)
          : send
          ? 'Delivery could not be confirmed. Check the email logs before retrying.'
          : 'Preview unavailable. Refresh your section or try again.';
    } finally {
      if (mounted && generation == seq)
        setState(() {
          busy = false;
          sending = false;
        });
    }
  }

  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(
      text,
      style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 14),
    ),
  );
  Widget box(Widget child, {Color? bg}) => Material(
    color: bg ?? CmTheme.cardSurface(context),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: border),
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
  InputDecoration field(String hint, {IconData? icon}) => InputDecoration(
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, size: 19),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
    enabledBorder: OutlineInputBorder(
      borderSide: BorderSide(color: border),
      borderRadius: BorderRadius.circular(9),
    ),
  );
  Widget picker() {
    final q = search.trim().toLowerCase();
    final shown = widget.students
        .where((s) => '${s.name} ${s.number}'.toLowerCase().contains(q))
        .toList();
    Widget person(GradeRecipient s, bool active) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      dense: true,
      title: Text(
        s.name,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ink),
      ),
      subtitle: Text(s.number, style: TextStyle(fontSize: 12, color: muted)),
      onTap: active ? null : () => change(() => selected = s),
      trailing: active
          ? TextButton(
              onPressed: () => change(() => selected = null),
              child: Text('Change', style: TextStyle(color: ink)),
            )
          : const Icon(Icons.chevron_right, size: 18),
    );
    if (selected != null) return box(person(selected!, true));
    return Column(
      children: [
        TextField(
          onChanged: (v) => setState(() => search = v),
          decoration: field(
            'Search by name or student no.',
            icon: Icons.search,
          ),
        ),
        const SizedBox(height: 6),
        box(
          shown.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No matching students.'),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 166),
                  child: ListView.separated(
                    primary: false,
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (_, i) => person(shown[i], false),
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: border),
                  ),
                ),
        ),
      ],
    );
  }

  Widget notice(String text, {bool warn = false}) {
    final color = warn ? CmTheme.verificationWarningInk(context) : ink;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .075),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warn ? Icons.info_outline : Icons.mark_email_read_outlined,
            size: 19,
            color: color,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, height: 1.4, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> form() {
    final ready = count('eligible'), total = count('total_students');
    final skip = list('skipped');
    final inc = list('cards').where((c) => c['status'] == 'INC').length;
    return [
      box(
        CheckboxListTile(
          value: all,
          onChanged: (v) => change(() => all = v == true),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(
            'Send to all students in this section',
            style: TextStyle(
              color: ink,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            '${widget.section} · ${widget.students.length} students',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ),
        bg: CmTheme.activePage,
      ),
      if (!all) ...[gap, label('Student'), picker()],
      gap,
      label('Grading period'),
      DropdownButtonFormField<String>(
        key: ValueKey(period),
        initialValue: period,
        isExpanded: true,
        decoration: field('Choose a period'),
        items: [
          for (final e in widget.periods.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) {
          if (v != null && v != period) change(() => period = v);
        },
      ),
      gap,
      if (busy)
        const LinearProgressIndicator()
      else if (error != null) ...[
        notice(error!, warn: true),
        TextButton(
          onPressed: () => load(),
          child: const Text('Refresh preview'),
        ),
      ] else if (data == null)
        Text(
          'Select a student to preview their grade card.',
          style: TextStyle(color: muted),
        )
      else ...[
        if (test) ...[
          notice(
            'TEST mode · Only the configured test inbox can receive one fictional card. No student data will be sent.',
            warn: true,
          ),
          gap,
        ],
        if (ready == 0)
          notice('No grade cards are ready to send.', warn: true)
        else if (test || !all)
          notice(
            "${data!['destination']} · ${widget.periods[period]}\n${data!['grade_summary']}",
          )
        else
          notice(
            '$ready of $total students ready · ${widget.periods[period]}\nEach receives only their own grade card.${inc == 0 ? '' : ' $inc marked INC.'}',
          ),
        if (skip.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              '${skip.length} skipped · View reasons',
              style: TextStyle(fontSize: 13, color: ink),
            ),
            children: [
              for (final s in skip)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(nameOf(s)),
                  subtitle: Text(reasons[s['reason']] ?? 'Unavailable'),
                ),
            ],
          ),
      ],
    ];
  }

  static const gap = SizedBox(height: 14);
  Widget card(Map c) {
    const navy = Color(0xff111c33), white = Colors.white;
    Widget line(
      List values, {
      Color fill = white,
      bool bold = false,
      Color color = navy,
    }) => Container(
      color: fill,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Text(
                '$v',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
    return Material(
      color: white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "CheckMate · ${widget.periods[period]} grade card",
              style: const TextStyle(color: navy, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              "Hello ${c['name']},\n${c['course']}",
              style: const TextStyle(color: navy, fontSize: 13),
            ),
            gap,
            line(
              ['Date', 'Items', 'Raw score', 'Weighted'],
              fill: navy,
              color: white,
              bold: true,
            ),
            for (final (j, group) in (c['groups'] as List).indexed) ...[
              line(
                [group['heading']],
                fill: const Color(0xffe9eef5),
                bold: true,
              ),
              for (final (n, row) in (group['rows'] as List).indexed)
                line(
                  [...row as List, n == 0 ? group['points'] : ''],
                  fill: row[0] == 'Total'
                      ? white
                      : const [
                          Color(0xffe0efff),
                          Color(0xffdcf7e4),
                          Color(0xfffff4bd),
                        ][j],
                  bold: row[0] == 'Total',
                ),
            ],
            line(
              ['Rank', 'Equivalent', 'Grade'],
              fill: navy,
              color: white,
              bold: true,
            ),
            line([c['rank'] ?? '—', c['equivalent'], c['grade']], bold: true),
            line(
              ["${c['status']} · ${c['remark']}"],
              bold: true,
              fill: switch (c['status']) {
                'Passed' => const Color(0xffc9f2da),
                'Failed' => const Color(0xffffd5d4),
                _ => const Color(0xffffe6bc),
              },
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> preview() {
    final cards = list('cards');
    return [
      if (test)
        notice(
          "Test only · One fictional card to ${data!['destination']}",
          warn: true,
        )
      else if (all)
        notice('${cards.length} private emails · ${widget.periods[period]}'),
      if (cards.length > 1) ...[
        gap,
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: index,
          decoration: field('Preview recipient'),
          items: [
            for (final (i, c) in cards.indexed)
              DropdownMenuItem(
                value: i,
                child: Text(nameOf(c), overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: sending ? null : (i) => setState(() => index = i ?? 0),
        ),
      ],
      gap,
      Text(
        "To  ${cards[index]['destination']}",
        style: TextStyle(color: muted),
      ),
      gap,
      card(cards[index]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ready = count('eligible'), sent = count('sent');
    final heading = done
        ? 'Email summary'
        : review
        ? 'Review emails'
        : 'Email results';
    final pad = MediaQuery.sizeOf(context).width < 480 ? 15.0 : 22.0;
    void close() => Navigator.pop(context);
    return PopScope(
      canPop: !sending,
      child: Dialog(
        backgroundColor: CmTheme.cardSurface(context),
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: SizedBox(
          width: 510,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, 10, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            heading,
                            style: TextStyle(
                              fontSize: 20,
                              color: ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.section,
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: sending ? null : close,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: border),
              Flexible(
                child: SingleChildScrollView(
                  key: ValueKey(heading),
                  padding: EdgeInsets.all(pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: done
                        ? [
                            notice(
                              "${test ? 'TEST · ' : ''}${widget.periods[period]} · $sent of $ready accepted by Resend. Check Resend for delivery.",
                              warn: sent != ready,
                            ),
                            for (final e in reasons.entries)
                              if (count(e.key) > 0) ...[
                                gap,
                                Text(
                                  '${e.value}  ·  ${count(e.key)}',
                                  style: TextStyle(color: ink),
                                ),
                              ],
                          ]
                        : review
                        ? preview()
                        : form(),
                  ),
                ),
              ),
              Divider(height: 1, color: border),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad, vertical: 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      onPressed: sending
                          ? null
                          : review
                          ? () => setState(() => review = false)
                          : close,
                      child: Text(
                        done
                            ? 'Done'
                            : review
                            ? 'Back'
                            : 'Cancel',
                        style: TextStyle(color: ink),
                      ),
                    ),
                    if (!done)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: ink,
                          foregroundColor: CmTheme.cardSurface(context),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                        ),
                        onPressed: busy || ready == 0
                            ? null
                            : review
                            ? () => load(send: true)
                            : () => setState(() => review = true),
                        icon: Icon(
                          review
                              ? Icons.send_outlined
                              : Icons.visibility_outlined,
                          size: 16,
                        ),
                        label: Text(
                          sending
                              ? 'Sending…'
                              : review
                              ? test
                                    ? 'Send test email'
                                    : all
                                    ? 'Send $ready emails'
                                    : 'Send email'
                              : all
                              ? 'Review emails'
                              : 'Preview email',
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
}
