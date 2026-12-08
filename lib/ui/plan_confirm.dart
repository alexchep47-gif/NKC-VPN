import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../l10n/app_strings.dart';

void showPlanConfirm(
  BuildContext context,
  String name,
  String price,
  String duration,
  String token,
) {
  String network = 'Orange';
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModal) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  S.confirmPlan,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kNightBlue,
                  ),
                ),
                const SizedBox(height: 12),
                Text('${S.planLabel} : $name'),
                Text('${S.priceLabel} : $price'),
                Text('${S.durationLabel} : $duration'),
                Text('Token : $token'),
                const SizedBox(height: 12),
                Text(S.paymentNetwork),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Orange'),
                      selected: network == 'Orange',
                      onSelected: (_) => setModal(() => network = 'Orange'),
                      selectedColor: kGreen.withValues(alpha: 0.2),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('MTN'),
                      selected: network == 'MTN',
                      onSelected: (_) => setModal(() => network = 'MTN'),
                      selectedColor: kGreen.withValues(alpha: 0.2),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  S.sendWhatsApp,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          final now = DateTime.now();
                          final date =
                              '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                          final msg = S.isEn
                              ? 'Hello NKC VPN, I want to activate my plan:\n'
                                  'Token: $token\n'
                                  'Plan: $name\n'
                                  'Price: $price\n'
                                  'Network: $network\n'
                                  'Device: Android\n'
                                  'Date: $date\n'
                                  'I made the payment and will send my screenshot. Please activate my plan.'
                              : 'Bonjour NKC VPN, je veux activer mon forfait :\n'
                                  'Mon Token : $token\n'
                                  'Forfait : $name\n'
                                  'Prix : $price\n'
                                  'Réseau : $network\n'
                                  'Appareil : Android\n'
                                  'Date : $date\n'
                                  'J’ai effectué le paiement et je joins ma capture. Merci d’activer mon forfait.';
                          Navigator.pop(ctx);
                          openWhatsApp(kAdmin1, text: msg);
                        },
                        child: const Text('Admin 1'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          final now = DateTime.now();
                          final date =
                              '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                          final msg = S.isEn
                              ? 'Hello NKC VPN, I want to activate my plan:\n'
                                  'Token: $token\n'
                                  'Plan: $name\n'
                                  'Price: $price\n'
                                  'Network: $network\n'
                                  'Device: Android\n'
                                  'Date: $date\n'
                                  'I made the payment and will send my screenshot. Please activate my plan.'
                              : 'Bonjour NKC VPN, je veux activer mon forfait :\n'
                                  'Mon Token : $token\n'
                                  'Forfait : $name\n'
                                  'Prix : $price\n'
                                  'Réseau : $network\n'
                                  'Appareil : Android\n'
                                  'Date : $date\n'
                                  'J’ai effectué le paiement et je joins ma capture. Merci d’activer mon forfait.';
                          Navigator.pop(ctx);
                          openWhatsApp(kAdmin2, text: msg);
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: kNightBlue,
                        ),
                        child: const Text('Admin 2'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
