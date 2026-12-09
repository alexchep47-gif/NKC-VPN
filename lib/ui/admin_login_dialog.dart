import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/admin_stats_service.dart';
import '../services/nkc_api_client.dart';

Future<bool> showAdminLoginDialog(BuildContext context) async {
  final username = TextEditingController();
  final password = TextEditingController();
  var busy = false;
  String? errorMessage;
  try {
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setLocalState) {
              return AlertDialog(
                title: Text(S.isEn ? 'Administrator login' : 'Connexion administrateur'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: username,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      decoration: InputDecoration(
                        labelText: S.isEn ? 'Username' : 'Nom d’utilisateur',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: S.isEn ? 'Password' : 'Mot de passe',
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) async {
                        setLocalState(() { busy = true; errorMessage = null; });
                        try {
                          final ok = await AdminStatsService.instance.login(
                            username: username.text,
                            password: password.text,
                          );
                          if (ok && dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          } else if (dialogContext.mounted) {
                            setLocalState(() => errorMessage = S.isEn
                                ? 'The server did not grant an admin session.'
                                : 'Le serveur n’a pas accordé de session administrateur.');
                          }
                        } on NkcApiException catch (error) {
                          setLocalState(() => errorMessage = error.message);
                        } finally {
                          if (dialogContext.mounted) setLocalState(() => busy = false);
                        }
                      },
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(errorMessage!, style: const TextStyle(color: Colors.red)),
                      ),
                    ],
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(dialogContext, false),
                    child: Text(S.cancel),
                  ),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setLocalState(() { busy = true; errorMessage = null; });
                            try {
                              final ok = await AdminStatsService.instance.login(
                                username: username.text,
                                password: password.text,
                              );
                              if (ok && dialogContext.mounted) {
                                Navigator.pop(dialogContext, true);
                              } else if (dialogContext.mounted) {
                                setLocalState(() => errorMessage = S.isEn
                                    ? 'The server did not grant an admin session.'
                                    : 'Le serveur n’a pas accordé de session administrateur.');
                              }
                            } on NkcApiException catch (error) {
                              setLocalState(() => errorMessage = error.message);
                            } finally {
                              if (dialogContext.mounted) setLocalState(() => busy = false);
                            }
                          },
                    child: busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(S.enter),
                  ),
                ],
              );
            },
          ),
        ) ??
        false;
  } finally {
    username.dispose();
    password.clear();
    password.dispose();
  }
}
