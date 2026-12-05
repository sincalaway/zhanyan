/// 录音时的实时波形动画。
///
/// 有音量数据（Android / iOS）时随音量起伏；没有音量回调的平台（Web）用柔和的呼吸动画代替。
library;

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class LiveWaveform extends StatefulWidget {
  const LiveWaveform({super.key, required this.level, required this.color, this.bars = 28, this.height = 44});

  final ValueListenable<double> level;
  final Color color;
  final int bars;
  final double height;

  @override
  State<LiveWaveform> createState() => _LiveWaveformState();
}

class _LiveWaveformState extends State<LiveWaveform> with SingleTickerProviderStateMixin {
  late final AnimationController _ticker =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  late List<double> _history = List.filled(widget.bars, 0.05);
  double _smoothed = 0;
  DateTime _lastLevelAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    widget.level.addListener(_onLevel);
    _ticker.addListener(_tick);
  }

  void _onLevel() => _lastLevelAt = DateTime.now();

  void _tick() {
    final hasRealLevel = DateTime.now().difference(_lastLevelAt) < const Duration(milliseconds: 600);
    final target = hasRealLevel
        ? widget.level.value
        : 0.25 + 0.2 * sin(DateTime.now().millisecondsSinceEpoch / 260); // 无音量数据时的呼吸效果
    _smoothed = _smoothed * 0.6 + target * 0.4;
    final jitter = 0.75 + Random().nextDouble() * 0.5;
    setState(() => _history = [..._history.skip(1), (_smoothed * jitter).clamp(0.05, 1.0)]);
  }

  @override
  void dispose() {
    widget.level.removeListener(_onLevel);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final v in _history)
            AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              width: 4,
              height: max(4, widget.height * v),
              decoration: BoxDecoration(
                color: widget.color.withValues(alpha: 0.35 + 0.65 * v),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}
