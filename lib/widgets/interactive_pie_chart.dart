import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme.dart';

class InteractivePieSlice {
  final String label;
  final double value;
  final Color color;
  final String formattedAmount;
  final String percentageLabel;

  const InteractivePieSlice({
    required this.label,
    required this.value,
    required this.color,
    required this.formattedAmount,
    required this.percentageLabel,
  });
}

/// Interactive donut/pie chart that supports smooth implicit animations,
/// tap-to-inspect slice expansion, and drag/flick-to-spin rotation with inertia.
class InteractivePieChart extends StatefulWidget {
  final List<InteractivePieSlice> slices;
  final double height;
  final double centerSpaceRadius;
  final double sectionRadius;
  final String centerTopText;
  final String centerBottomText;
  final bool showHint;

  const InteractivePieChart({
    super.key,
    required this.slices,
    required this.centerTopText,
    required this.centerBottomText,
    this.height = 200,
    this.centerSpaceRadius = 40,
    this.sectionRadius = 50,
    this.showHint = true,
  });

  @override
  State<InteractivePieChart> createState() => _InteractivePieChartState();
}

class _InteractivePieChartState extends State<InteractivePieChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  double _startDegreeOffset = -90;
  double? _lastPointerAngleRad;
  Duration? _lastPointerTimestamp;
  double _angularVelocityDegPerSec = 0;
  bool _isDragging = false;
  int? _touchedIndex;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _startDegreeOffset = _spinController.value % 360;
        });
      });
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  double _angleFromCenter(Offset localPosition, Size boxSize) {
    final center = Offset(boxSize.width / 2, boxSize.height / 2);
    final delta = localPosition - center;
    return math.atan2(delta.dy, delta.dx);
  }

  void _onPanStart(DragStartDetails details, Size boxSize) {
    _spinController.stop();
    setState(() {
      _isDragging = true;
      _lastPointerAngleRad = _angleFromCenter(details.localPosition, boxSize);
      _lastPointerTimestamp = details.sourceTimeStamp;
      _angularVelocityDegPerSec = 0;
    });
  }

  void _onPanUpdate(DragUpdateDetails details, Size boxSize) {
    final currentAngle = _angleFromCenter(details.localPosition, boxSize);
    final previous = _lastPointerAngleRad;
    if (previous == null) {
      _lastPointerAngleRad = currentAngle;
      _lastPointerTimestamp = details.sourceTimeStamp;
      return;
    }

    var deltaRad = currentAngle - previous;
    while (deltaRad > math.pi) {
      deltaRad -= 2 * math.pi;
    }
    while (deltaRad < -math.pi) {
      deltaRad += 2 * math.pi;
    }

    final deltaDeg = deltaRad * 180 / math.pi;
    final nowTs = details.sourceTimeStamp;
    final prevTs = _lastPointerTimestamp;
    if (nowTs != null && prevTs != null) {
      final dtSec = (nowTs - prevTs).inMicroseconds / 1e6;
      if (dtSec > 0.001) {
        final instantVelocity = deltaDeg / dtSec;
        _angularVelocityDegPerSec =
            (_angularVelocityDegPerSec * 0.45) + (instantVelocity * 0.55);
      }
    }

    _lastPointerAngleRad = currentAngle;
    _lastPointerTimestamp = nowTs;
    setState(() {
      _startDegreeOffset = (_startDegreeOffset + deltaDeg) % 360;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    final velocity = _angularVelocityDegPerSec.clamp(-1400.0, 1400.0);
    setState(() {
      _isDragging = false;
      _lastPointerAngleRad = null;
      _lastPointerTimestamp = null;
    });
    if (velocity.abs() > 35) {
      final simulation = FrictionSimulation(0.08, _startDegreeOffset, velocity);
      _spinController.animateWith(simulation);
    }
  }

  @override
  Widget build(BuildContext context) {
    final validTouchedIndex =
        (_touchedIndex != null &&
                _touchedIndex! >= 0 &&
                _touchedIndex! < widget.slices.length)
            ? _touchedIndex
            : null;
    final activeSlice =
        validTouchedIndex != null ? widget.slices[validTouchedIndex] : null;
    final animDuration = (_isDragging || _spinController.isAnimating)
        ? Duration.zero
        : const Duration(milliseconds: 350);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: activeSlice == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.getBgColor(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: activeSlice.color.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: activeSlice.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            '${activeSlice.label} · ${activeSlice.formattedAmount} (${activeSlice.percentageLabel})',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => setState(() => _touchedIndex = null),
                          child: Icon(
                            Icons.close,
                            size: 14,
                            color: AppTheme.getTextMuted(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final boxSize = Size(constraints.maxWidth, widget.height);
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (details) => _onPanStart(details, boxSize),
                onPanUpdate: (details) => _onPanUpdate(details, boxSize),
                onPanEnd: _onPanEnd,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        startDegreeOffset: _startDegreeOffset,
                        sectionsSpace: 1.5,
                        centerSpaceRadius: widget.centerSpaceRadius,
                        pieTouchData: PieTouchData(
                          enabled: true,
                          touchCallback: (event, response) {
                            if (event is! FlTapUpEvent) return;
                            final idx =
                                response?.touchedSection?.touchedSectionIndex;
                            setState(() {
                              if (idx == null ||
                                  idx < 0 ||
                                  idx >= widget.slices.length ||
                                  idx == _touchedIndex) {
                                _touchedIndex = null;
                              } else {
                                _touchedIndex = idx;
                              }
                            });
                          },
                        ),
                        sections: widget.slices.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final slice = entry.value;
                          final isTouched = idx == validTouchedIndex;
                          final numericPct = double.tryParse(
                                slice.percentageLabel.replaceAll('%', ''),
                              ) ??
                              0.0;
                          final showSliceTitle = numericPct >= 5.0 || isTouched;
                          return PieChartSectionData(
                            color: slice.color,
                            value: slice.value,
                            showTitle: showSliceTitle,
                            title: slice.percentageLabel,
                            radius: isTouched
                                ? widget.sectionRadius + 7
                                : widget.sectionRadius,
                            titleStyle: TextStyle(
                              fontSize: isTouched ? 11 : 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          );
                        }).toList(),
                      ),
                      duration: animDuration,
                      curve: Curves.easeOutCubic,
                    ),
                    IgnorePointer(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: widget.centerSpaceRadius * 1.85,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              activeSlice != null
                                  ? activeSlice.formattedAmount
                                  : widget.centerTopText,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: activeSlice != null ? 14 : 15,
                                color: activeSlice?.color,
                              ),
                            ),
                            Text(
                              activeSlice != null
                                  ? activeSlice.label
                                  : widget.centerBottomText,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.getTextMuted(context),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        if (widget.showHint && widget.slices.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Drag ring to spin · Tap slice for details',
            style: TextStyle(
              fontSize: 10,
              color: AppTheme.getTextMuted(context),
            ),
          ),
        ],
      ],
    );
  }
}
