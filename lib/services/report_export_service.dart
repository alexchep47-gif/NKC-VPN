import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// Export admin en PDF ou image avec filigrane NKC VPN.
class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  Future<void> sharePdf({
    required String title,
    required String body,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (ctx) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              title,
              style: pw.TextStyle(
                fontSize: 18,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(body, style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 24),
          pw.Center(
            child: pw.Opacity(
              opacity: 0.25,
              child: pw.Text(
                'NKC VPN',
                style: pw.TextStyle(
                  fontSize: 42,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Document confidentiel — ${DateTime.now().toIso8601String()}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey),
          ),
        ],
      ),
    );
    final bytes = await doc.save();
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-rapport-${DateTime.now().millisecondsSinceEpoch}.pdf';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf', name: name)],
      subject: title,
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

    // Filigrane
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
