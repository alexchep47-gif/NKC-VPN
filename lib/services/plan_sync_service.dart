import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'activation_api_client.dart';

class PlanSyncService {
  PlanSyncService._();

  static final instance = PlanSyncService._();

  ActivationApiClient get _client => ActivationApiClient(
        baseUrl: AppConfig.runtime.apiBaseUrl,
        apiKey: AppConfig.runtime.apiKey,
      );

  Future<void> refresh(String token) async {
    if (!AppConfig.runtime.isComplete || token.trim().isEmpty) return;

    final response = await _client.statusResult(token);
    final prefs = await SharedPreferences.getInstance();

    if (response.isSuccess && response.data != null) {
      await _saveEntitlement(prefs, response.data!);
      return;
    }

    // Le serveur reste autoritaire pour les états définitifs.
    if (response.statusCode == 404 || response.statusCode == 409 ||
        response.statusCode == 410) {
      await prefs.setBool('nkc_has_plan', false);
      await prefs.setBool('nkc_plan_server_inactive', true);
    }
    // Une erreur réseau, 401 ou 503 ne détruit pas le dernier état local.
  }

  Future<void> _saveEntitlement(
    SharedPreferences prefs,
    Map<String, dynamic> data,
  ) async {
    final status = data['status']?.toString().toLowerCase();
    final active = status == 'active' && data['ok'] == true;
    await prefs.setBool('nkc_has_plan', active);
    await prefs.setBool('nkc_plan_server_inactive', !active);
    final planName = data['planName']?.toString();
    if (planName != null && planName.isNotEmpty) {
      await prefs.setString('nkc_plan_name', planName);
    }
    final expiresAt = data['expiresAt']?.toString();
    if (expiresAt != null && expiresAt.isNotEmpty) {
      await prefs.setString('nkc_expires_at', expiresAt);
    }
    final total = _number(data['totalGb']);
    final used = _number(data['usedGb']);
    final remaining = _number(data['remainingGb']);
    if (total != null) await prefs.setDouble('nkc_total_gb', total);
    if (used != null) await prefs.setDouble('nkc_used_gb', used);
    if (remaining != null) await prefs.setDouble('nkc_remaining_gb', remaining);
    await prefs.setString('nkc_plan_server_status', status ?? 'unknown');
  }

  double? _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}
