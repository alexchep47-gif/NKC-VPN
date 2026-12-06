// Reserved for future server-driven plan model.
class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.gb,
    required this.days,
    required this.priceFcfa,
  });

  final String id;
  final String name;
  final double gb;
  final int days;
  final int priceFcfa;
}
