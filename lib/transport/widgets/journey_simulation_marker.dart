import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/journey_simulation.dart';

/// Marker simulasi tunggal pada peta. Bentuk ikon angkot selalu konsisten;
/// saat perpindahan langsung antarangkot hanya warna bodi dan nomor trayek
/// yang berubah secara halus.
class JourneySimulationMarker extends StatelessWidget {
  final SimulationSnapshot snapshot;

  const JourneySimulationMarker({super.key, required this.snapshot});

  @override
  Widget build(BuildContext context) {
    if (snapshot.isArrived ||
        snapshot.markerMode == SimulationMarkerMode.completed) {
      return const AnimatedArrivalMarker();
    }

    if (snapshot.markerMode == SimulationMarkerMode.walking) {
      return AnimatedWalkingMarker(
        walkPhase: snapshot.walkProgress,
        tooltip: '${snapshot.statusText}\n${snapshot.currentLocation}',
      );
    }

    return AnimatedAngkotMarker(
      color: snapshot.activeColor,
      routeId: snapshot.activeRouteId,
      bearingRadians: snapshot.bearingRadians,
      tooltip: '${snapshot.statusText}\n${snapshot.currentLocation}',
    );
  }
}

/// Marker manusia berjalan dengan animasi ayunan kaki dan tangan halus.
class AnimatedWalkingMarker extends StatelessWidget {
  final double walkPhase;
  final String tooltip;

  const AnimatedWalkingMarker({
    super.key,
    required this.walkPhase,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final swing = math.sin(walkPhase * 2 * math.pi);
    final bobOffset = -swing.abs() * 2.5;

    return Tooltip(
      message: tooltip,
      child: Transform.translate(
        offset: Offset(0, bobOffset),
        child: Container(
          key: const Key('sim_marker_walking'),
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: CustomPaint(painter: _WalkingPersonPainter(swing: swing)),
        ),
      ),
    );
  }
}

class _WalkingPersonPainter extends CustomPainter {
  final double swing;

  const _WalkingPersonPainter({required this.swing});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final bodyPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final headPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Kepala
    canvas.drawCircle(Offset(cx, 11.5), 3.6, headPaint);

    // Tubuh
    final neck = Offset(cx, 16.0);
    final hip = Offset(cx, 25.0);
    canvas.drawLine(neck, hip, bodyPaint);

    // Lengan (ayunan berlawanan dengan kaki)
    final shoulder = Offset(cx, 17.5);
    final armSwing = -swing * 5.8;
    canvas.drawLine(shoulder, Offset(cx + armSwing, 23.8), bodyPaint);
    canvas.drawLine(shoulder, Offset(cx - armSwing, 23.8), bodyPaint);

    // Kaki depan & belakang dengan sendi lutut menekuk saat melangkah
    final frontKneeX = cx + swing * 3.8;
    final frontKneeY = 29.2 - swing.abs() * 1.1;
    final frontFootX = cx + swing * 7.2;
    final frontFootY = 34.2;
    canvas.drawLine(hip, Offset(frontKneeX, frontKneeY), bodyPaint);
    canvas.drawLine(
      Offset(frontKneeX, frontKneeY),
      Offset(frontFootX, frontFootY),
      bodyPaint,
    );

    final backKneeX = cx - swing * 3.5;
    final backKneeY = 29.4;
    final backFootX = cx - swing * 7.0;
    final backFootY = 34.0 - (swing.clamp(0.0, 1.0)) * 1.4;
    canvas.drawLine(hip, Offset(backKneeX, backKneeY), bodyPaint);
    canvas.drawLine(
      Offset(backKneeX, backKneeY),
      Offset(backFootX, backFootY),
      bodyPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _WalkingPersonPainter oldDelegate) {
    return (oldDelegate.swing - swing).abs() > 0.01;
  }
}

/// Marker angkot yang bentuk, ukuran, dan desainnya konsisten di seluruh trayek.
/// Arah hadap bodi mengikuti bearing perjalanan, sementara badge nomor trayek
/// tetap tegak agar mudah dibaca.
class AnimatedAngkotMarker extends StatelessWidget {
  final Color color;
  final String? routeId;
  final double bearingRadians;
  final String tooltip;

  const AnimatedAngkotMarker({
    super.key,
    required this.color,
    required this.routeId,
    required this.bearingRadians,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final badgeText = routeId != null && routeId!.isNotEmpty ? routeId! : '';

    return Tooltip(
      message: tooltip,
      child: SizedBox(
        key: const Key('sim_marker_angkot'),
        width: 50,
        height: 50,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.rotate(
              angle: bearingRadians,
              child: CustomPaint(
                size: const Size(32, 42),
                painter: _AngkotBodyPainter(bodyColor: color),
              ),
            ),
            if (badgeText.isNotEmpty)
              Container(
                key: Key('sim_angkot_badge_$badgeText'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: color, width: 1.5),
                  boxShadow: const [
                    BoxShadow(color: Colors.black26, blurRadius: 2),
                  ],
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AngkotBodyPainter extends CustomPainter {
  final Color bodyColor;

  const _AngkotBodyPainter({required this.bodyColor});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bodyRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(4.5, 3, w - 9, h - 6),
      topLeft: const Radius.circular(8),
      topRight: const Radius.circular(8),
      bottomLeft: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    );

    // Bayangan ringan
    canvas.drawRRect(
      bodyRect.shift(const Offset(0, 1.6)),
      Paint()..color = Colors.black26,
    );

    // Spion kiri & kanan khas angkot (mikrolet Kota Serang)
    final mirrorPaint = Paint()..color = const Color(0xFF1E293B);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(1.5, 9.5, 3.5, 2.6),
        const Radius.circular(1),
      ),
      mirrorPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w - 5.0, 9.5, 3.5, 2.6),
        const Radius.circular(1),
      ),
      mirrorPaint,
    );

    // Bodi kendaraan angkot (warna berubah halus saat perpindahan langsung)
    canvas.drawRRect(bodyRect, Paint()..color = bodyColor);

    // Garis lis putih di sekeliling bodi angkot
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9,
    );

    // Panel atap putih / krem khas angkot agar menyerupai mikrolet Kota Serang
    final roofPanel = RRect.fromRectAndRadius(
      Rect.fromLTWH(7.2, 13.5, w - 14.4, h - 22.0),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      roofPanel,
      Paint()..color = Colors.white.withValues(alpha: 0.24),
    );
    canvas.drawRRect(
      roofPanel,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    // Kaca depan menghadap atas (arah perjalanan 0 rad = Utara)
    final windshield = RRect.fromRectAndCorners(
      Rect.fromLTWH(7.0, 6.2, w - 14.0, 6.2),
      topLeft: const Radius.circular(4),
      topRight: const Radius.circular(4),
      bottomLeft: const Radius.circular(1.5),
      bottomRight: const Radius.circular(1.5),
    );
    canvas.drawRRect(
      windshield,
      Paint()..color = const Color(0xFFE0F2FE).withValues(alpha: 0.95),
    );

    // Kaca belakang kecil
    final rearGlass = RRect.fromRectAndRadius(
      Rect.fromLTWH(8.0, h - 8.8, w - 16.0, 3.6),
      const Radius.circular(1.6),
    );
    canvas.drawRRect(
      rearGlass,
      Paint()..color = const Color(0xFFBAE6FD).withValues(alpha: 0.78),
    );

    // Bumper depan & lampu depan kuning hangat
    final headlightPaint = Paint()..color = const Color(0xFFFEF08A);
    canvas.drawCircle(const Offset(8.5, 4.7), 1.6, headlightPaint);
    canvas.drawCircle(Offset(w - 8.5, 4.7), 1.6, headlightPaint);

    // Lampu rem belakang merah
    final tailPaint = Paint()..color = const Color(0xFFEF4444);
    canvas.drawRect(Rect.fromLTWH(6.8, h - 4.3, 3.6, 1.4), tailPaint);
    canvas.drawRect(Rect.fromLTWH(w - 10.4, h - 4.3, 3.6, 1.4), tailPaint);
  }

  @override
  bool shouldRepaint(covariant _AngkotBodyPainter oldDelegate) {
    return oldDelegate.bodyColor != bodyColor;
  }
}

/// Marker tanda centang beranimasi saat perjalanan tiba di tujuan akhir.
class AnimatedArrivalMarker extends StatelessWidget {
  const AnimatedArrivalMarker({super.key});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.4, end: 1.0),
      duration: const Duration(milliseconds: 520),
      curve: Curves.elasticOut,
      builder: (context, scale, child) {
        return Transform.scale(scale: scale, child: child);
      },
      child: Tooltip(
        message: 'Anda telah sampai di tujuan',
        child: Container(
          key: const Key('sim_marker_arrived'),
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF16A34A),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: const Icon(Icons.check_rounded, color: Colors.white, size: 28),
        ),
      ),
    );
  }
}
