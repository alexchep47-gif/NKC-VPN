import 'package:flutter/foundation.dart';

class SafeLogger {
  const SafeLogger();

  String sanitize(String message) {
    var sanitized = message;
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'(authorization\s*:\s*bearer\s+)[^\s,]+', caseSensitive: false),
      (match) => '${match.group(1)}[REDACTED]',
    );
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'(api[_-]?key\s*[=:]\s*)[^\s,]+', caseSensitive: false),
      (match) => '${match.group(1)}[REDACTED]',
    );
    sanitized = sanitized.replaceAllMapped(
      RegExp(r'(token\s*[=:]\s*)[^\s,]+', caseSensitive: false),
      (match) => '${match.group(1)}[REDACTED]',
    );
    return sanitized;
  }

  void debug(String message) {
    debugPrint(sanitize(message));
  }
}
