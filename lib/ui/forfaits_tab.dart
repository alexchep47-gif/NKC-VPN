import 'package:material_ui/material_ui.dart';

import '../constants.dart';
import '../domain/plan.dart';
import '../l10n/app_strings.dart';
import '../services/plan_catalog_service.dart';
import 'plan_confirm.dart';

class ForfaitsTab extends StatefulWidget {
  const ForfaitsTab({super.key, required this.token});
  final String token;

  @override
  State<ForfaitsTab> createState() => _ForfaitsTabState();
}

class _ForfaitsTabState extends State<ForfaitsTab> {
  late Future<List<Plan>> _plansFuture;

  @override
  void initState() {
    super.initState();
    _plansFuture = _loadPlans();
  }

  Future<List<Plan>> _loadPlans() =>
      PlanCatalogService.instance.loadPlans();

  void _retry() {
    setState(() => _plansFuture = _loadPlans());
  }

  List<Plan> _section(List<Plan> all, String kind) {
    switch (kind) {
      case 'daily':
        return all.where((p) => p.days <= 3).toList();
      case 'weekly':
        return all.where((p) => p.days > 3 && p.days <= 7).toList();
      case 'monthly':
        return all.where((p) => p.days > 7).toList();
      default:
        return all;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : kNightBlue;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.plans,
          style: TextStyle(fontWeight: FontWeight.w800, color: titleColor),
        ),
      ),
      body: FutureBuilder<List<Plan>>(
        future: _plansFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator(color: kGreen));
          }
          if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(S.plansUnavailable, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _retry, child: Text(S.retry)),
                  ],
                ),
              ),
            );
          }

          final all = snapshot.data!;
          final sections = <(String, List<Plan>)>[
            (S.isEn ? 'Daily' : 'Journaliers', _section(all, 'daily')),
            (S.isEn ? 'Weekly' : 'Hebdomadaires', _section(all, 'weekly')),
            (S.isEn ? 'Monthly' : 'Mensuels', _section(all, 'monthly')),
          ];

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              for (final (title, plans) in sections)
                if (plans.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: titleColor,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  ...plans.map((plan) => _PlanCard(
                        plan: plan,
                        titleColor: titleColor,
                        isDark: isDark,
                        token: widget.token,
                      )),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.titleColor,
    required this.isDark,
    required this.token,
  });

  final Plan plan;
  final Color titleColor;
  final bool isDark;
  final String token;

  @override
  Widget build(BuildContext context) {
    final isBest = (plan.badge ?? '').toUpperCase().contains('BEST');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: isBest ? 4 : 2,
      child: ListTile(
        title: Row(
          children: [
            Expanded(
              child: Text(
                plan.displayName,
                style: TextStyle(fontWeight: FontWeight.w700, color: titleColor),
              ),
            ),
            if (plan.badge != null && plan.badge!.isNotEmpty && !plan.unlimited)
              Container(
                constraints: const BoxConstraints(maxWidth: 130),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: kGreen.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  plan.badge!,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: const TextStyle(
                    color: kGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          '${plan.gbLabel} • ${plan.durationLabel} • ${plan.priceLabel}',
          style: TextStyle(color: isDark ? kMutedDark : kMuted),
        ),
        trailing: Icon(Icons.chevron_right, color: titleColor),
        onTap: () => showPlanConfirm(
          context,
          plan.displayName,
          plan.priceLabel,
          plan.durationLabel,
          token,
        ),
      ),
    );
  }
}
