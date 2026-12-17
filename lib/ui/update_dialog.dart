import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/update_service.dart';

/// Télécharge la mise à jour dans l’appli, la vérifie, puis ouvre l’installateur Android.
Future<void> showUpdateDialog(BuildContext context, UpdateInfo info, {UpdateService? service}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(info: info, service: service ?? UpdateService()),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info, required this.service});

  final UpdateInfo info;
  final UpdateService service;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

enum _Step { downloading, needsPermission, installing, failed }

class _UpdateDialogState extends State<_UpdateDialog> {
  _Step _step = _Step.downloading;
  double? _progress;
  String? _path;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.info.canInstallInApp) {
      _download();
    } else {
      _step = _Step.failed;
      _error = S.isEn
          ? 'This version cannot be checked in the app: download it from the website.'
          : 'Cette version ne peut pas être vérifiée dans l’appli : télécharge-la depuis le site.';
    }
  }

  Future<void> _download() async {
    setState(() {
      _step = _Step.downloading;
      _progress = null;
      _error = null;
    });
    try {
      final path = await widget.service.download(
        widget.info,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
      );
      if (!mounted) return;
      _path = path;
      await _install();
    } on UpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _step = _Step.failed;
        _error = error.message;
      });
    }
  }

  Future<void> _install() async {
    final path = _path;
    if (path == null) return _download();
    setState(() => _step = _Step.installing);
    try {
      final outcome = await widget.service.install(path);
      if (!mounted) return;
      if (outcome == InstallOutcome.needsPermission) {
        setState(() => _step = _Step.needsPermission);
      } else {
        Navigator.of(context).pop();
      }
    } on UpdateException catch (error) {
      if (!mounted) return;
      setState(() {
        _step = _Step.failed;
        _error = error.message;
        _path = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final version = widget.info.latestVersion;
    final percent = _progress == null ? '' : ' ${(_progress! * 100).round()} %';
    final Widget body = switch (_step) {
      _Step.downloading => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(S.isEn ? 'Downloading version $version…$percent' : 'Téléchargement de la version $version…$percent'),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: _progress),
          ],
        ),
      _Step.installing => Text(S.isEn ? 'Opening the installer…' : 'Ouverture de l’installateur…'),
      _Step.needsPermission => Text(S.isEn
          ? 'Android asks you, once, to allow NKC VPN to install updates. Turn on “Allow from this source”, come back, then tap Install.'
          : 'Android te demande, une seule fois, d’autoriser NKC VPN à installer ses mises à jour. Active « Autoriser cette source », reviens ici, puis touche Installer.'),
      _Step.failed => Text(_error ?? ''),
    };
    return AlertDialog(
      title: Text(S.isEn ? 'Update to $version' : 'Mise à jour $version'),
      content: body,
      actions: [
        if (_step != _Step.installing)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_step == _Step.downloading ? (S.isEn ? 'Hide' : 'Masquer') : (S.isEn ? 'Close' : 'Fermer')),
          ),
        if (_step == _Step.needsPermission)
          FilledButton(onPressed: _install, child: Text(S.isEn ? 'Install' : 'Installer')),
        if (_step == _Step.failed && widget.info.canInstallInApp)
          FilledButton(onPressed: _download, child: Text(S.isEn ? 'Retry' : 'Réessayer')),
        if (_step == _Step.failed)
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              widget.service.openUpdate(widget.info);
            },
            child: Text(S.isEn ? 'Website' : 'Site'),
          ),
      ],
    );
  }
}
