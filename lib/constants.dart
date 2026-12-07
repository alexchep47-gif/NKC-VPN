import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kGreen = Color(0xFF00A86B);
const Color kNightBlue = Color(0xFF0A1F44);
const Color kBg = Color(0xFFF5F7FA);
const Color kCard = Colors.white;
const Color kMuted = Color(0xFF6B7280);
const Color kBgDark = Color(0xFF0F172A);
const Color kCardDark = Color(0xFF1E293B);
const Color kMutedDark = Color(0xFF94A3B8);

/// Logo officiel NKC VPN (WebP, généré / assets/branding).
const String kLogoAsset = 'assets/branding/nkc-vpn-logo-original.webp';

const String kAdmin1 = '237698877771';
const String kAdmin2 = '237679682272';
const String kChannel = 'https://whatsapp.com/channel/0029VbEAT2y2Jl88nIN97r3H';

Future<void> openWhatsApp(String number, {String? text}) async {
  final uri = text != null && text.isNotEmpty
      ? Uri.parse('https://wa.me/$number?text=${Uri.encodeComponent(text)}')
      : Uri.parse('https://wa.me/$number');
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

Future<void> openChannel() async {
  final uri = Uri.parse(kChannel);
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
