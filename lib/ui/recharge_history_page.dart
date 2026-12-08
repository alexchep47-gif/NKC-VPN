import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';

class RechargeHistoryPage extends StatefulWidget {
  const RechargeHistoryPage({super.key});

  @override
  State<RechargeHistoryPage> createState() => _RechargeHistoryPageState();
}

class _RechargeHistoryPageState extends State<RechargeHistoryPage> {
  List<String> _items = [];
  String _token = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('nkc_recharge_history') ?? [];
    final token = p.getString('nkc_token') ?? '';
    if (mounted) {
      setState(() {
        _items = list;
        _token = token;
      });
    }
  }

  Future<void> _deleteAt(int index) async {
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList('nkc_recharge_history') ?? [];
    if (index < 0 || index >= list.length) return;
    list.removeAt(index);
    await p.setStringList('nkc_recharge_history', list);
    if (mounted) setState(() => _items = list);
  }

  /// Parse a stored history line into fields for the PDF.
  /// Expected shape examples:
  /// ADMIN · PLAN · 5 Go · 3 j · BW 10 Mb/s · 08/12/2026
  Map<String, String> _parse(String raw) {
    final parts = raw.split('·').map((e) => e.trim()).toList();
    String plan = parts.length > 1 ? parts[1] : raw;
    String duration = parts.length > 3 ? parts[3] : '—';
    String date = parts.isNotEmpty ? parts.last : '—';
    return {
      'plan': plan,
      'duration': duration,
      'subscribed': date,
      'expires': date,
      'raw': raw,
    };
  }

  Future<void> _downloadPdf(String raw) async {
    final fields = _parse(raw);
    final doc = pw.Document();
    final navy = PdfColor.fromInt(0xFF0A1F44);
    final green = PdfColor.fromInt(0xFF00A86B);
    final muted = PdfColor.fromInt(0xFF6B7280);

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(
                  width: 40,
                  height: 40,
                  decoration: pw.BoxDecoration(
                    color: green,
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  alignment: pw.Alignment.center,
                  child: pw.Text(
                    'NKC',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'NKC VPN',
                      style: pw.TextStyle(
                        color: navy,
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text(
                      S.isEn ? 'Top-up receipt' : 'Reçu de recharge',
                      style: pw.TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Divider(color: green, thickness: 2),
            pw.SizedBox(height: 20),
            _pdfRow(S.isEn ? 'Token' : 'Token', _token.isEmpty ? '—' : _token, navy),
            _pdfRow(S.isEn ? 'Plan' : 'Forfait', fields['plan']!, navy),
            _pdfRow(S.isEn ? 'Duration' : 'Durée', fields['duration']!, navy),
            _pdfRow(
              S.isEn ? 'Subscribed' : 'Souscription',
              fields['subscribed']!,
              navy,
            ),
            _pdfRow(
              S.isEn ? 'Expires' : 'Expiration',
              fields['expires']!,
              navy,
            ),
            pw.SizedBox(height: 28),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFFF5F7FA),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                S.isEn
                    ? 'Official NKC VPN receipt. Keep this document for your records.'
                    : 'Reçu officiel NKC VPN. Conservez ce document pour vos archives.',
                style: pw.TextStyle(color: muted, fontSize: 9),
              ),
            ),
          ],
        ),
      ),
    );

    final bytes = await doc.save();
    final dir = await getTemporaryDirectory();
    final name =
        'NKC-VPN-recharge-${DateTime.now().millisecondsSinceEpoch}.pdf';
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/pdf', name: name)],
      subject: S.isEn ? 'NKC VPN receipt' : 'Reçu NKC VPN',
    );
  }

  pw.Widget _pdfRow(String label, String value, PdfColor color) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 10),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 120,
            child: pw.Text(
              label,
              style: pw.TextStyle(
                color: PdfColor.fromInt(0xFF6B7280),
                fontSize: 11,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final muted = isDark ? kMutedDark : kMuted;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.rechargeHistory,
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: _items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  S.noRechargeYet,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 15),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final item = _items[i];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long, color: kGreen),
                    title: Text(item, style: const TextStyle(fontSize: 13)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'pdf') await _downloadPdf(item);
                        if (v == 'delete') await _deleteAt(i);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'pdf',
                          child: Text(S.isEn ? 'Download PDF' : 'Télécharger PDF'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(S.isEn ? 'Delete' : 'Supprimer'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
