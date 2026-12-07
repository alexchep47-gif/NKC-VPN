import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Export admin en fichier texte ou image avec filigrane NKC VPN.
class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  Future<void> sharePdf({
    required String title,
    required String body,
  }) async {
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-rapport-${DateTime.now().millisecondsSinceEpoch}.txt';
    final file = File('${dir.path}/$name');
    final content = '$title\n\n$body\n\n— NKC VPN (confidentiel) —';
    await file.writeAsString(content, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/plain', name: name)],
      subject: title,
      text: 'Rapport NKC VPN',
    );
  }

  Future<void> shareImage({
    required String title,
    required String body,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const width = 1080.0;
    final lines = body.split('\n');
    final height = (120.0 + lines.length * 28).clamp(600.0, 4000.0);
    final bg = Paint()..color = const Color(0xFFF5F7FA);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), bg);

    final titlePainter = TextPainter(
      text: TextSpan(
        text: title,
        style: const TextStyle(
          color: Color(0xFF0A1F44),
          fontSize: 36,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 80);
    titlePainter.paint(canvas, const Offset(40, 40));

    var y = 110.0;
    for (final line in lines) {
      final p = TextPainter(
        text: TextSpan(
          text: line,
          style: const TextStyle(color: Color(0xFF0A1F44), fontSize: 22),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 80);
      p.paint(canvas, Offset(40, y));
      y += 28;
      if (y > height - 80) break;
    }

    final wm = TextPainter(
      text: const TextSpan(
        text: 'NKC VPN',
        style: TextStyle(
          color: Color(0x4000A86B),
          fontSize: 72,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(width * 0.25, height * 0.45);
    canvas.rotate(-0.4);
    wm.paint(canvas, Offset.zero);
    canvas.restore();

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.toInt(), height.toInt());
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final png = bd!.buffer.asUint8List();
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-rapport-${DateTime.now().millisecondsSinceEpoch}.png';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(png, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'image/png', name: name)],
      subject: title,
    );
  }
}
