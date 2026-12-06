import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import 'account_page.dart';
import 'plan_confirm.dart';

class ForfaitsTab extends StatelessWidget {
  const ForfaitsTab({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;
    final plans = const [
      ('BEST SELLER 5 Go', '500 F', '3 jours', 'BEST SELLER'),
      ('15 Go', '2 000 F', '30 jours', null),
      ('30 Go', '3 800 F', '30 jours', null),
      ('50 Go', '5 500 F', '30 jours', null),
      ('100 Go', '9 500 F', '30 jours', null),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('Forfaits', style: TextStyle(fontWeight: FontWeight.w800, color: titleColor)),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AccountPage(token: token)),
            ),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: plans.length,
        itemBuilder: (context, i) {
          final p = plans[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              title: Row(
                children: [
                  Expanded(child: Text(p.$1, style: TextStyle(fontWeight: FontWeight.w700, color: titleColor))),
                  if (p.$4 != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: kGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(p.$4!, style: const TextStyle(color: kGreen, fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
              subtitle: Text('${p.$3} • ${p.$2}', style: TextStyle(color: isDark ? kMutedDark : kMuted)),
              trailing: Icon(Icons.chevron_right, color: titleColor),
              onTap: () => showPlanConfirm(context, p.$1, p.$2, p.$3, token),
            ),
          );
        },
      ),
    );
  }
}
