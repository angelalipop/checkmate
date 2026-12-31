part of 'teacher_analytics_panel.dart';

const _series = [Color(0xff13b38a), Color(0xfff7b645), Color(0xfff36968)];
const _levels = ['Easy', 'Moderate', 'Difficult'];
Color _tone(BuildContext c, int index) => (_dark(c)
    ? const [
        Color(0xff6be2bf),
        Color(0xffffcb72),
        Color(0xffff9194),
        Color(0xff9bb7ff),
        Color(0xffc6a6ff),
      ]
    : const [
        CmTheme.successInk,
        Color(0xff966008),
        Color(0xffbf3944),
        Color(0xff3459cf),
        Color(0xff8151d9),
      ])[index];
String _highestError(TeacherAnalyticsSummary summary) =>
    _pct(summary.items.firstOrNull?.missedRate);

class _Metrics extends StatelessWidget {
  const _Metrics(this.data, this.compact);
  final TeacherAnalyticsSummary data;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final metrics = [
      ('Average score', _pct(data.average), Icons.bar_chart_rounded, 3),
      ('Highest score', _pct(data.highest), Icons.trending_up, 0),
      ('Lowest score', _pct(data.lowest), Icons.trending_down, 1),
      ('Exam attempts', '${data.checked}', Icons.assignment_outlined, 4),
      if (!compact)
        (
          'Highest error rate',
          _highestError(data),
          Icons.warning_amber_rounded,
          2,
        ),
    ];
    return LayoutBuilder(
      builder: (ctx, b) {
        final count = compact ? 2 : 5;
        final gap = compact ? 8.0 : 12.0;
        final width = (b.maxWidth - (count - 1) * gap) / count;
        final narrow = width < 178;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, value, icon, index) in metrics)
              SizedBox(
                width: width,
                child: _Box(
                  radius: compact ? 12 : 15,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: narrow ? 10 : 16,
                      vertical: compact ? 10 : 15,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (width >= 147) ...[
                              Container(
                                width: compact ? 23 : 30,
                                height: compact ? 23 : 30,
                                decoration: BoxDecoration(
                                  color: _tone(
                                    ctx,
                                    index,
                                  ).withValues(alpha: _dark(ctx) ? 0.17 : .1),
                                  borderRadius: BorderRadius.circular(
                                    compact ? 6 : 9,
                                  ),
                                ),
                                child: Icon(
                                  icon,
                                  color: _tone(ctx, index),
                                  size: compact ? 16 : 19,
                                ),
                              ),
                              SizedBox(width: narrow ? 5 : 9),
                            ],
                            Expanded(
                              child: Text(
                                label,
                                style: _meta(
                                  ctx,
                                  narrow ? 12.5 : 14,
                                ).copyWith(fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: compact ? 6 : 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            value,
                            style: _heading(
                              ctx,
                              compact ? 23 : 29,
                            ).copyWith(height: 1.1, letterSpacing: -.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Charts extends StatefulWidget {
  const _Charts(this.data, this.compact);
  final TeacherAnalyticsSummary data;
  final bool compact;
  @override
  State<_Charts> createState() => _ChartsState();
}

class _ChartsState extends State<_Charts> {
  bool _items = false;
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    const titles = ['Score distribution', 'Item difficulty'];
    final hasItems = data.items.isNotEmpty;
    Widget chart(int index) => index == 0
        ? _Distribution(data)
        : hasItems
        ? _Difficulty(data)
        : Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Scores are available, but there are no finalized question responses for this selection.',
              style: _meta(context, 14),
            ),
          );
    if (widget.compact) {
      return _Box(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: CmTheme.fieldFill(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    for (int i = 0; i < 2; i++)
                      Expanded(
                        child: Semantics(
                          selected: _items == (i == 1),
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              backgroundColor: _items == (i == 1)
                                  ? CmTheme.cardSurface(context)
                                  : Colors.transparent,
                              foregroundColor: _items == (i == 1)
                                  ? CmTheme.primaryInk(context)
                                  : CmTheme.mutedInk(context),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                            onPressed: () => setState(() => _items = i == 1),
                            child: Text(
                              titles[i],
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(height: 163, child: chart(_items ? 1 : 0)),
            ],
          ),
        ),
      );
    }
    return Row(
      children: [
        for (int i = 0; i < 2; i++) ...[
          if (i == 1) const SizedBox(width: 16),
          Expanded(
            flex: i == 0 ? 14 : 10,
            child: _Box(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 16,
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: 32,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(titles[i], style: _heading(context)),
                          ),
                          if (i == 0)
                            Text(
                              '${data.checked} ${data.checked == 1 ? 'attempt' : 'attempts'}',
                              style: _meta(context),
                            )
                          else
                            IconButton(
                              tooltip: 'Difficulty thresholds',
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.info_outline, size: 18),
                              onPressed: () => _about(context),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(height: 178, child: chart(i)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Distribution extends StatelessWidget {
  const _Distribution(this.data);
  final TeacherAnalyticsSummary data;
  @override
  Widget build(BuildContext context) {
    final bins = data.buckets;
    final peak = bins.values.reduce(math.max);
    final step = math.max(1, (peak * 1.2 / 4).ceil());
    final color = _dark(context)
        ? const Color(0xff7296ff)
        : const Color(0xff476ced);
    return LayoutBuilder(
      builder: (ctx, b) {
        final h = b.maxHeight - 49;
        final left = step >= 25 ? 31.0 : 21.0;
        final w = (b.maxWidth - left) / 5;
        return Stack(
          children: [
            for (int i = 0; i <= 4; i++)
              Positioned(
                top: 17 + h * (1 - i / 4),
                left: 0,
                right: 0,
                height: 16,
                child: Row(
                  children: [
                    SizedBox(
                      width: left - 5,
                      child: FittedBox(
                        alignment: Alignment.centerRight,
                        fit: BoxFit.scaleDown,
                        child: Text('${step * i}', style: _meta(ctx, 12)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: CmTheme.hairline(ctx),
                      ),
                    ),
                  ],
                ),
              ),
            Positioned.fill(
              left: left,
              child: Row(
                children: [
                  for (final entry in bins.entries)
                    Expanded(
                      child: Semantics(
                        label: '${entry.key} percent, ${entry.value} attempts',
                        excludeSemantics: true,
                        child: Tooltip(
                          message:
                              '${entry.value} of ${data.checked} attempts · ${_pct(100 * entry.value / data.checked)}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              SizedBox(
                                height: 20,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${entry.value}',
                                    style: _heading(ctx, 13),
                                  ),
                                ),
                              ),
                              Container(
                                width: math.min(80.0, w * .58),
                                height: h * entry.value / (4 * step),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: entry.value == peak
                                        ? [color, const Color(0xff284dc4)]
                                        : [const Color(0xff799afb), color],
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 24,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    1,
                                    5,
                                    1,
                                    0,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${entry.key}%',
                                      style: _meta(ctx, w < 78 ? 12 : 13),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Difficulty extends StatelessWidget {
  const _Difficulty(this.data);
  final TeacherAnalyticsSummary data;
  @override
  Widget build(BuildContext context) {
    final counts = [data.easy, data.moderate, data.difficult];
    final n = data.items.length;
    return LayoutBuilder(
      builder: (ctx, b) {
        final size = math.min(b.maxHeight - 10, b.maxWidth * .43);
        final slim = b.maxWidth < 292;
        return Row(
          children: [
            SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: _Ring(counts, n),
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(size * .15),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$n',
                            style: _heading(ctx, 30).copyWith(height: 1.12),
                          ),
                          Text(
                            n == 1 ? 'Question' : 'Questions',
                            style: _meta(ctx),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: b.maxWidth * .055),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < 3; i++) ...[
                    if (i != 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: CmTheme.hairline(ctx),
                      ),
                    SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: _series[i],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(_levels[i]),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            flex: 1,
                            fit: FlexFit.tight,
                            child: FittedBox(
                              alignment: Alignment.centerRight,
                              fit: BoxFit.scaleDown,
                              child: Row(
                                children: [
                                  Text(
                                    '${counts[i]}',
                                    style: _heading(ctx, 15),
                                  ),
                                  if (!slim) ...[
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 45,
                                      child: Text(
                                        _pct(counts[i] * 100 / n),
                                        textAlign: TextAlign.right,
                                        style: _meta(ctx),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.counts, this.total);
  final List<int> counts;
  final int total;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .117;
    final box = (Offset.zero & size).deflate(paint.strokeWidth / 2);
    var start = -math.pi / 2;
    for (int i = 0; i < counts.length; i++) {
      if (counts[i] == 0) continue;
      final angle = 2 * math.pi * counts[i] / total;
      final gap = counts[i] == total ? 0.0 : math.min(.041, angle * .15);
      canvas.drawArc(
        box,
        start + gap / 2,
        angle - gap,
        false,
        paint..color = _series[i],
      );
      start += angle;
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.total != total || old.counts.indexed.any((e) => counts[e.$1] != e.$2);
}
