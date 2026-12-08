import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'admin_user_service.dart';

/// Export admin : PDF tabulaire professionnel + image filigranée.
class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  static const _green = PdfColor.fromInt(0xFF00A86B);
  static const _navy = PdfColor.fromInt(0xFF0A1F44);
  static const _muted = PdfColor.fromInt(0xFF6B7280);
  static const _bg = PdfColor.fromInt(0xFFF5F7FA);
  static const _white = PdfColors.white;

  /// Rapport PDF structuré : en-tête, résumé, tableau des tokens.
  Future<void> sharePdfFromUsers({
    required List<AdminUserRecord> users,
    String title = 'NKC VPN — Rapport administrateur',
  }) async {
    final doc = pw.Document(
      title: title,
      author: 'NKC VPN',
      creator: 'NKC VPN Admin',
    );

    final now = DateTime.now();
    final dateLabel =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final total = users.length;
    final active = users.where((u) => u.isActive).length;
    final revoked = users.where((u) => u.revoked).length;
    final inactive = total - active - revoked;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 40, 36, 40),
        header: (ctx) => _buildHeader(dateLabel),
        footer: (ctx) => _buildFooter(ctx),
        build: (ctx) => [
          pw.SizedBox(height: 8),
          _buildSummaryRow(total, active, revoked, inactive),
          pw.SizedBox(height: 20),
          pw.Text(
            'Registre des tokens',
            style: pw.TextStyle(
              color: _navy,
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 8),
          if (users.isEmpty)
            pw.Text(
              'Aucun token local enregistré.',
              style: pw.TextStyle(color: _muted, fontSize: 11),
            )
          else
            _buildTokensTable(users),
          pw.SizedBox(height: 24),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _bg,
              borderRadius: pw.BorderRadius.circular(6),
              border: pw.Border.all(color: PdfColor.fromInt(0xFFE5E7EB)),
            ),
            child: pw.Text(
              'Document confidentiel — usage interne NKC VPN uniquement. '
              'Les données affichées sont locales à l’appareil administrateur.',
              style: pw.TextStyle(color: _muted, fontSize: 9),
            ),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-rapport-${now.millisecondsSinceEpoch}.pdf';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf', name: name)],
      subject: title,
      text: 'Rapport NKC VPN (PDF)',
    );
  }

  /// Compatibilité ancienne API (texte) — redirige vers PDF minimal.
  Future<void> sharePdf({
    required String title,
    required String body,
  }) async {
    // Prefer structured path when possible; fallback text export removed.
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-rapport-${DateTime.now().millisecondsSinceEpoch}.txt';
    final file = File('${dir.path}/$name');
    await file.writeAsString('$title\n\n$body\n\n— NKC VPN —', flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/plain', name: name)],
      subject: title,
    );
  }

  pw.Widget _buildHeader(String dateLabel) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Container(
              width: 36,
              height: 36,
              decoration: pw.BoxDecoration(
                color: _green,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              alignment: pw.Alignment.center,
              child: pw.Text(
                'NKC',
                style: pw.TextStyle(
                  color: _white,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'NKC VPN',
                    style: pw.TextStyle(
                      color: _navy,
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Rapport administrateur',
                    style: pw.TextStyle(color: _muted, fontSize: 10),
                  ),
                ],
              ),
            ),
            pw.Text(
              dateLabel,
              style: pw.TextStyle(color: _muted, fontSize: 9),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Divider(color: _green, thickness: 2),
      ],
    );
  }

  pw.Widget _buildFooter(pw.Context ctx) {
    return pw.Column(
      children: [
        pw.Divider(color: PdfColor.fromInt(0xFFE5E7EB)),
        pw.SizedBox(height: 4),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'NKC VPN — Confidentiel',
              style: pw.TextStyle(color: _muted, fontSize: 8),
            ),
            pw.Text(
              'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
              style: pw.TextStyle(color: _muted, fontSize: 8),
            ),
          ],
        ),
      ],
    );
  }

  pw.Widget _buildSummaryRow(int total, int active, int revoked, int inactive) {
    pw.Widget cell(String label, String value, PdfColor accent) {
      return pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.symmetric(horizontal: 3),
          padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: pw.BoxDecoration(
            color: _bg,
            borderRadius: pw.BorderRadius.circular(8),
            border: pw.Border.all(color: PdfColor.fromInt(0xFFE5E7EB)),
          ),
          child: pw.Column(
            children: [
              pw.Text(
                value,
                style: pw.TextStyle(
                  color: accent,
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                label,
                style: pw.TextStyle(color: _muted, fontSize: 8),
              ),
            ],
          ),
        ),
      );
    }

    return pw.Row(
      children: [
        cell('Tokens', '$total', _navy),
        cell('Actifs', '$active', _green),
        cell('Révoqués', '$revoked', PdfColor.fromInt(0xFFDC2626)),
        cell('Inactifs', '$inactive', _muted),
      ],
    );
  }

  pw.Widget _buildTokensTable(List<AdminUserRecord> users) {
    final headers = [
      'Token',
      'Forfait',
      'Go',
      'BW',
      'Expire',
      'État',
    ];

    final data = users.map((u) {
      final bw = u.bandwidthMbps == null
          ? '—'
          : '${u.bandwidthMbps!.toStringAsFixed(0)} Mb/s';
      final gb = (u.planGb == null || u.planGb! >= 5000)
          ? 'Illimité'
          : (u.planGb?.toStringAsFixed(0) ?? '—');
      final exp = u.expiresAt == null
          ? '—'
          : '${u.expiresAt!.day.toString().padLeft(2, '0')}/'
              '${u.expiresAt!.month.toString().padLeft(2, '0')}/'
              '${u.expiresAt!.year}';
      String status;
      if (u.revoked) {
        status = 'RÉVOQUÉ';
      } else if (u.isActive) {
        status = 'ACTIF';
      } else {
        status = 'INACTIF';
      }
      final tokenShort = u.token.length > 18
          ? '${u.token.substring(0, 16)}…'
          : u.token;
      return [
        tokenShort,
        u.planName ?? '—',
        gb,
        bw,
        exp,
        status,
      ];
    }).toList();

    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      headerStyle: pw.TextStyle(
        color: _white,
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
      ),
      headerDecoration: const pw.BoxDecoration(color: _navy),
      headerAlignment: pw.Alignment.centerLeft,
      cellStyle: const pw.TextStyle(fontSize: 8, color: _navy),
      cellAlignment: pw.Alignment.centerLeft,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      border: pw.TableBorder.all(
        color: PdfColor.fromInt(0xFFE5E7EB),
        width: 0.5,
      ),
      oddRowDecoration: const pw.BoxDecoration(color: _bg),
      columnWidths: {
        0: const pw.FlexColumnWidth(2.4),
        1: const pw.FlexColumnWidth(2.0),
        2: const pw.FlexColumnWidth(1.0),
        3: const pw.FlexColumnWidth(1.2),
        4: const pw.FlexColumnWidth(1.2),
        5: const pw.FlexColumnWidth(1.1),
      },
    );
  }

  /// Image PNG avec filigrane (aperçu rapide).
  Future<void> shareImageFromUsers({
    required List<AdminUserRecord> users,
    String title = 'NKC VPN Report',
  }) async {
    final total = users.length;
    final active = users.where((u) => u.isActive).length;
    final revoked = users.where((u) => u.revoked).length;

    final lines = <String>[
      'Généré : ${DateTime.now().toIso8601String()}',
      'Tokens : $total  |  Actifs : $active  |  Révoqués : $revoked',
      '',
      'TOKEN | FORFAIT | GO | BW | ÉTAT',
      '----------------------------------------------',
    ];
    for (final u in users.take(40)) {
      final bw = u.bandwidthMbps == null
          ? '—'
          : '${u.bandwidthMbps!.toStringAsFixed(0)}Mb/s';
      final gb = (u.planGb == null || u.planGb! >= 5000)
          ? '∞'
          : (u.planGb?.toStringAsFixed(0) ?? '—');
      final st = u.revoked ? 'REV' : (u.isActive ? 'OK' : 'OFF');
      final tok = u.token.length > 14 ? '${u.token.substring(0, 12)}…' : u.token;
      lines.add('$tok | ${u.planName ?? '—'} | $gb | $bw | $st');
    }
    if (users.length > 40) {
      lines.add('… +${users.length - 40} autres');
    }

    await shareImage(title: title, body: lines.join('\n'));
  }

  Future<void> shareImage({
    required String title,
    required String body,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const width = 1080.0;
    final lines = body.split('\n');
    final height = (140.0 + lines.length * 26).clamp(640.0, 4200.0);
    final bg = Paint()..color = const Color(0xFFF5F7FA);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height), bg);

    // Header bar
    final headerPaint = Paint()..color = const Color(0xFF0A1F44);
    canvas.drawRect(Rect.fromLTWH(0, 0, width, 90), headerPaint);
    final accent = Paint()..color = const Color(0xFF00A86B);
    canvas.drawRect(Rect.fromLTWH(0, 90, width, 4), accent);

    final titlePainter = TextPainter(
      text: TextSpan(
        text: title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 32,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 80);
    titlePainter.paint(canvas, const Offset(40, 28));

    var y = 120.0;
    for (final line in lines) {
      final p = TextPainter(
        text: TextSpan(
          text: line,
          style: const TextStyle(
            color: Color(0xFF0A1F44),
            fontSize: 20,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 80);
      p.paint(canvas, Offset(40, y));
      y += 26;
      if (y > height - 60) break;
    }

    final wm = TextPainter(
      text: const TextSpan(
        text: 'NKC VPN',
        style: TextStyle(
          color: Color(0x3300A86B),
          fontSize: 80,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(width * 0.22, height * 0.42);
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
