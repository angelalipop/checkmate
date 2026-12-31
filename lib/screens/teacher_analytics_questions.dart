part of 'teacher_analytics_panel.dart';

class _Questions extends StatefulWidget {
  const _Questions({
    super.key,
    required this.summary,
    required this.compact,
    required this.multiple,
  });
  final TeacherAnalyticsSummary summary;
  final bool compact, multiple;
  @override
  State<_Questions> createState() => _QuestionsState();
}

class _QuestionsState extends State<_Questions> {
  bool _allRows = false, _ascending = false;
  final _opened = <(int, int)>{};
  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final missed = widget.summary.missed;
    final ordered = _ascending ? missed.reversed : missed;
    final visible = _allRows ? ordered : ordered.take(5);
    final inset = EdgeInsets.symmetric(
      horizontal: compact ? 13 : 18,
      vertical: 10,
    );
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: CmTheme.hairline(context),
    );
    return _Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inset,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Frequently missed questions',
                              style: _heading(context, compact ? 16 : 18),
                            ),
                          ),
                          if (!compact) ...[
                            const SizedBox(width: 9),
                            _Tag('${missed.length}', CmTheme.mutedInk(context)),
                          ],
                        ],
                      ),
                      if (compact)
                        Text(
                          'Highest error rate · ${_highestError(widget.summary)}',
                          style: _meta(context, 12),
                        ),
                    ],
                  ),
                ),
                if (missed.length > 5)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: _accent(context),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () => setState(() {
                      _allRows = !_allRows;
                      if (!_allRows) _ascending = false;
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_allRows ? 'Show top 5' : 'View all'),
                        if (!compact)
                          Icon(
                            _allRows ? Icons.expand_less : Icons.chevron_right,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (missed.isEmpty)
            Padding(
              padding: inset,
              child: Text(
                'No incorrect responses among the scored items.',
                style: _meta(context, 14),
              ),
            )
          else if (!compact) ...[
            divider,
            ColoredBox(
              color: CmTheme.fieldFill(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: _Columns(
                  question: Text('Question', style: _meta(context)),
                  level: Text('Difficulty', style: _meta(context)),
                  rate: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: CmTheme.mutedInk(context),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => setState(() {
                        _ascending = !_ascending;
                        _allRows = true;
                      }),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Error rate'),
                          Icon(
                            _ascending
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                            size: 15,
                          ),
                        ],
                      ),
                    ),
                  ),
                  end: const SizedBox.shrink(),
                ),
              ),
            ),
          ],
          for (final q in visible) ...[
            divider,
            Builder(
              builder: (ctx) {
                final id = (q.examId, q.questionId);
                final open = _opened.contains(id);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      button: true,
                      expanded: open,
                      child: InkWell(
                        onTap: () => setState(() {
                          if (open) {
                            _opened.remove(id);
                          } else {
                            _opened.add(id);
                          }
                        }),
                        child: Padding(
                          padding: inset,
                          child: _summary(ctx, q, open),
                        ),
                      ),
                    ),
                    if (open) _breakdown(ctx, q),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _summary(BuildContext ctx, AnalyticsItem q, bool open) {
    final compact = widget.compact;
    final level = _levels.indexOf(q.difficulty);
    final tone = _tone(ctx, level);
    final tag = _Tag(q.difficulty, tone);
    final end = Icon(
      open ? Icons.expand_less : Icons.expand_more,
      color: CmTheme.mutedInk(ctx),
      size: 19,
    );
    final text = q.question.isEmpty
        ? '${q.section} · Question ${q.number}'
        : q.question;
    final contextLabel = [
      if (widget.multiple) q.examTitle,
      if (q.question.isNotEmpty && q.section != 'Exam part') q.section,
    ].join(' · ');
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(fontWeight: FontWeight.w500),
          maxLines: open ? null : (compact ? 2 : 1),
          overflow: open ? null : TextOverflow.ellipsis,
        ),
        if (contextLabel.isNotEmpty)
          Text(
            contextLabel,
            maxLines: open ? null : 1,
            overflow: open ? null : TextOverflow.ellipsis,
            style: _meta(ctx, 12),
          ),
      ],
    );
    final rate = LayoutBuilder(
      builder: (context, b) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return Row(
          children: [
            if (b.maxWidth > 100 * scale) ...[
              Expanded(child: _Meter(q.incorrect / q.total, _series[level])),
              const SizedBox(width: 8),
            ],
            SizedBox(
              width: 48 * scale,
              child: FittedBox(
                alignment: Alignment.centerRight,
                fit: BoxFit.scaleDown,
                child: Text(
                  _pct(q.missedRate),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
            if (b.maxWidth > 150 * scale) ...[
              const SizedBox(width: 7),
              SizedBox(
                width: 48 * scale,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${q.incorrect}/${q.total}',
                    style: _meta(ctx, 12),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
    final num = _Tag(q.number > 0 ? 'Q${q.number}' : 'Q', _accent(ctx));
    if (compact)
      return Row(
        children: [
          num,
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 7),
                LayoutBuilder(
                  builder: (ctx, b) {
                    if (b.maxWidth <
                        154 * MediaQuery.textScalerOf(ctx).scale(14) / 14)
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [tag, rate],
                      );
                    return Row(
                      children: [
                        tag,
                        const SizedBox(width: 12),
                        Expanded(child: rate),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          end,
        ],
      );
    return _Columns(
      question: Row(
        children: [
          num,
          const SizedBox(width: 12),
          Expanded(child: title),
        ],
      ),
      level: Align(alignment: Alignment.centerLeft, child: tag),
      rate: rate,
      end: end,
    );
  }

  Widget _breakdown(BuildContext ctx, AnalyticsItem q) {
    final wrong = q.commonWrongAnswers;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Answer breakdown', style: _heading(ctx, 15)),
        const SizedBox(height: 5),
        Text(
          'Correct answer · ${q.correctAnswer.isEmpty ? 'Not available' : q.correctAnswer}   ·   ${_pct(q.accuracy)} accuracy',
        ),
        const SizedBox(height: 4),
        Text(
          '${q.correct} correct · ${q.incorrect} missed, including ${q.unanswered} unanswered',
          style: _meta(ctx),
        ),
      ],
    );
    final answers = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Common incorrect answers', style: _heading(ctx, 15)),
        if (wrong.isEmpty)
          Text('No nonblank incorrect responses recorded.', style: _meta(ctx)),
        for (final pair in wrong.take(3))
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Row(
              children: [
                Flexible(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(pair.key),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: _Meter(
                    pair.value / (q.incorrect - q.unanswered),
                    _accent(ctx),
                  ),
                ),
                const SizedBox(width: 10),
                Text('${pair.value}'),
              ],
            ),
          ),
      ],
    );
    return ColoredBox(
      color: CmTheme.fieldFill(ctx),
      child: Padding(
        padding: EdgeInsets.fromLTRB(widget.compact ? 16 : 68, 16, 18, 16),
        child: widget.compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [info, const SizedBox(height: 16), answers],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: info),
                  const SizedBox(width: 20),
                  Expanded(child: answers),
                ],
              ),
      ),
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns({
    required this.question,
    required this.level,
    required this.rate,
    required this.end,
  });
  final Widget question, level, rate, end;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(flex: 55, child: question),
      const SizedBox(width: 12),
      Expanded(flex: 17, child: level),
      const SizedBox(width: 9),
      Expanded(flex: 24, child: rate),
      const SizedBox(width: 14),
      SizedBox(width: 20, child: end),
    ],
  );
}

class _Meter extends StatelessWidget {
  const _Meter(this.value, this.color);
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    height: 7,
    alignment: Alignment.centerLeft,
    decoration: BoxDecoration(
      color: CmTheme.hairline(context),
      borderRadius: BorderRadius.circular(6),
    ),
    child: FractionallySizedBox(
      widthFactor: value,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: _dark(context) ? 0.19 : .095),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        color: color,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
