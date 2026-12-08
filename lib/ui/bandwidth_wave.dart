import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';

/// Courbes sinusoïdales animées représentant le débit entrant et sortant.
class BandwidthWave extends StatefulWidget {
  const BandwidthWave({
    super.key,
    required this.active,
    this.downloadMbps = 12,
    this.uploadMbps = 4,
  });

  final bool active;
  final double downloadMbps;
  final double uploadMbps;

  @override
  State<BandwidthWave> createState() => _BandwidthWaveState();
}

class _BandwidthWaveState extends State<BandwidthWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              S.bandwidth,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : kNightBlue,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.active ? S.liveSpeed : S.connectToSee,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? kMutedDark : kMuted,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 72,
              width: double.infinity,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) {
                  return CustomPaint(
                    painter: _WavePainter(
                      phase: _ctrl.value * 2 * math.pi,
                      active: widget.active,
                      ampDown: widget.active ? 0.35 : 0.08,
                      ampUp: widget.active ? 0.22 : 0.05,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _Legend(
                  color: kGreen,
                  label:
                      'DL ${widget.active ? widget.downloadMbps.toStringAsFixed(1) : '0.0'} Mb/s',
                ),
                const SizedBox(width: 16),
                _Legend(
                  color: const Color(0xFF3B82F6),
                  label:
                      'UL ${widget.active ? widget.uploadMbps.toStringAsFixed(1) : '0.0'} Mb/s',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.phase,
    required this.active,
    required this.ampDown,
    required this.ampUp,
  });

  final double phase;
  final bool active;
  final double ampDown;
  final double ampUp;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    void drawWave(Color color, double amp, double freq, double phaseShift) {
      final path = Path();
      for (double x = 0; x <= size.width; x++) {
        final t = x / size.width;
        final y = mid +
            math.sin(t * freq * 2 * math.pi + phase + phaseShift) *
                amp *
                size.height +
            math.sin(t * freq * 4 * math.pi + phase * 1.3) *
                amp *
                0.25 *
                size.height;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final paint = Paint()
        ..color = color.withValues(alpha: active ? 0.9 : 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, paint);
    }

    drawWave(kGreen, ampDown, 2.2, 0);
    drawWave(const Color(0xFF3B82F6), ampUp, 1.7, 1.1);
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.phase != phase || old.active != active;
}
