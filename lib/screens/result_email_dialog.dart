import 'package:flutter/material.dart';

import '../theme/cm_theme.dart';

/// A request without a preview ID can only fetch counts.
class ResultEmailDialog extends StatefulWidget {
  const ResultEmailDialog({
    super.key,
    required this.section,
    required this.assessments,
    required this.request,
    this.student,
    this.selected,
  });
  final String section;
  final Map<int, String> assessments;
  final Future<Map<String, dynamic>> Function(int examId, String? previewId)
  request;
  final String? student;
  final int? selected;

  @override
  State<ResultEmailDialog> createState() => _ResultEmailDialogState();
}

class _ResultEmailDialogState extends State<ResultEmailDialog> {
  int? _exam;
  Map<String, dynamic>? _data;
  String? _error;
  bool _busy = false, _sending = false, _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.assessments.containsKey(widget.selected)) {
      _exam = widget.selected;
    } else if (widget.selected == null && widget.assessments.length == 1) {
      _exam = widget.assessments.keys.single;
    }
    if (_exam != null) _load(_exam!);
  }

  Future<void> _load(int exam, [String? ticket]) async {
    if (_busy || _done) return;
    setState(() {
      _exam = exam;
      _error = null;
      _busy = true;
      _sending = ticket != null;
      if (!_sending) _data = null;
    });
    try {
      final result = await widget.request(exam, ticket);
      if (!mounted) return;
      if (result['exam_id'] != exam ||
          result['test_mode'] is! bool ||
          result['eligible'] is! int ||
          ((_sending || result['eligible'] > 0) &&
              (_sending
                  ? result['sent'] is! int
                  : result['preview_id'] is! String))) {
        throw const FormatException();
      }
      _data = result;
      _done = _sending;
    } catch (e) {
      if (!mounted) return;
      _data = null;
      final message = e.toString();
      _error = message.startsWith('Exception: ') && message.length < 240
          ? message.substring(11)
          : _sending
          ? 'Delivery could not be confirmed. Check the email logs before trying again.'
          : 'Could not load the preview. Check your connection and try again.';
    } finally {
      if (mounted)
        setState(() {
          _busy = _sending = false;
        });
    }
  }

  Widget _notice(
    IconData icon,
    String title,
    String detail,
    Color fill,
    Color ink,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ink, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(detail, style: TextStyle(height: 1.45, color: ink)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = CmTheme.primaryInk(context);
    final muted = CmTheme.mutedInk(context);
    final stroke = CmTheme.brandStroke(context);
    final data = _data;
    final test = data?['test_mode'] == true;
    final ticket = data?['preview_id'];
    int count(String key) => data?[key] as int? ?? 0;
    final ready = count('eligible');
    final sent = count('sent');
    final address = data?['destination'];
    final single = widget.student != null;
    final pad = MediaQuery.sizeOf(context).width < 480 ? 16.0 : 24.0;
    final label = TextStyle(fontWeight: FontWeight.w700, color: ink);
    final danger = CmTheme.dangerColor(context);
    final warning = CmTheme.verificationWarningInk(context);
    final incomplete = _done && sent != ready;
    final issues = <String, int>{
      'Missing, invalid or shared school email': count('skipped_no_email'),
      'Score incomplete or under review': count('skipped_not_final'),
      'Already sent or in progress': count('skipped_duplicate'),
      'Check delivery in Resend before retrying':
          count('skipped_needs_review') + count('needs_review'),
      'Record changed or claimed elsewhere': count('skipped_changed'),
      'Rejected by Resend': count('failed'),
      'Paused before sending': count('not_attempted'),
    };
    return PopScope(
      canPop: !_sending,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        backgroundColor: CmTheme.cardSurface(context),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 536,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 18, 12, 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _done
                                  ? 'Email summary'
                                  : single
                                  ? 'Email result'
                                  : 'Email results',
                              style: label.copyWith(fontSize: 21),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.section,
                              style: TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: _sending
                            ? null
                            : () => Navigator.pop(context),
                        icon: Icon(Icons.close, color: muted),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: stroke),
                Padding(
                  padding: EdgeInsets.all(pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Assessment', style: label),
                      const SizedBox(height: 8),
                      if (widget.assessments.isEmpty)
                        Text(
                          'No eligible assessments. Publish an assessment or record manual scores first.',
                          style: TextStyle(color: muted),
                        )
                      else if (_done)
                        Text(
                          widget.assessments[_exam]!,
                          style: TextStyle(color: ink),
                        )
                      else
                        DropdownButtonFormField<int>(
                          initialValue: _exam,
                          isExpanded: true,
                          menuMaxHeight: 360,
                          dropdownColor: CmTheme.cardSurface(context),
                          icon: Icon(Icons.expand_more, color: muted),
                          hint: const Text('Choose an assessment'),
                          decoration: InputDecoration(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: stroke),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          items: [
                            for (final item in widget.assessments.entries)
                              DropdownMenuItem(
                                value: item.key,
                                child: Text(
                                  item.value,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ink),
                                ),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) {
                                  if (value != null) _load(value);
                                },
                        ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Icon(
                            single
                                ? Icons.person_outline
                                : Icons.group_outlined,
                            size: 20,
                            color: muted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.student ??
                                  (test
                                      ? 'Configured test student only'
                                      : 'Whole section'),
                              style: label,
                            ),
                          ),
                        ],
                      ),
                      if (_busy) ...[
                        const SizedBox(height: 18),
                        LinearProgressIndicator(
                          semanticsLabel: _sending
                              ? 'Sending'
                              : 'Checking recipients',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _sending
                              ? 'Sending individually. Keep this window open.'
                              : 'Checking recipients…',
                          style: TextStyle(color: muted),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        _notice(
                          Icons.error_outline,
                          'Check email setup or preview',
                          _error!,
                          CmTheme.dangerSoftFill(context),
                          danger,
                        ),
                      ],
                      if (data != null) ...[
                        const SizedBox(height: 16),
                        if (test)
                          _notice(
                            Icons.science_outlined,
                            'Test mode',
                            'Only $address receives a sample score of 8/10. No student names or grades are included.',
                            CmTheme.verificationWarningFill(context),
                            warning,
                          ),
                        if (test) const SizedBox(height: 12),
                        if (!_sending)
                          _notice(
                            _done
                                ? (incomplete
                                      ? Icons.info_outline
                                      : Icons.check_circle_outline)
                                : Icons.outgoing_mail,
                            _done
                                ? '$sent of $ready accepted by Resend'
                                : ready == 0
                                ? 'No results ready to send'
                                : test
                                ? '1 sample ready to send'
                                : '$ready of ${count("total_students")} ready to send',
                            _done
                                ? (incomplete
                                      ? 'Review the details below before trying again.'
                                      : 'Inbox delivery can be checked in Resend.')
                                : ready == 0
                                ? 'Check the details below or choose a different assessment.'
                                : test
                                ? 'This test is recorded separately from live delivery.'
                                : 'Live delivery${address == null ? "" : " to $address"}. Each student receives only their own score and percentage.',
                            incomplete || ready == 0
                                ? CmTheme.brandSoftFill(context)
                                : CmTheme.successSoftFill(context),
                            incomplete || ready == 0
                                ? ink
                                : CmTheme.successPillInk(context),
                          ),
                        for (final issue in issues.entries)
                          if (issue.value > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      issue.key,
                                      style: TextStyle(color: muted),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text('${issue.value}', style: label),
                                ],
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: stroke),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 16, horizontal: pad),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: _sending
                            ? null
                            : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ink,
                          side: BorderSide(color: stroke),
                          minimumSize: const Size(88, 46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(_done ? 'Done' : 'Cancel'),
                      ),
                      if (!_done && widget.assessments.isNotEmpty)
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : _error != null
                              ? () => _load(_exam!)
                              : ready > 0 && ticket is String
                              ? () => _load(_exam!, ticket)
                              : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: CmTheme.primaryActionFill(context),
                            foregroundColor: CmTheme.surfaceWhite,
                            minimumSize: const Size(110, 46),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: Icon(
                            _error != null
                                ? Icons.refresh
                                : Icons.send_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _error != null
                                ? 'Refresh preview'
                                : _sending
                                ? 'Sending…'
                                : test
                                ? 'Send test email'
                                : ready == 0
                                ? 'Send email'
                                : ready == 1
                                ? 'Send 1 email'
                                : 'Send $ready emails',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
