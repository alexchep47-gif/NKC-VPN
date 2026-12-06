import 'package:flutter_test/flutter_test.dart';

import 'package:nkc_vpn/domain/token_entitlement.dart';
import 'package:nkc_vpn/security/safe_logger.dart';
import 'package:nkc_vpn/storage/session_store.dart';

void main() {
  test('stocke la session uniquement en mémoire puis l’efface', () {
    final store = MemorySessionStore();

    expect(store.current, isNull);
    store.save(demoEntitlement);
    expect(store.current?.token.value, demoEntitlement.token.value);

    store.clear();
    expect(store.current, isNull);
  });

  test('masque les secrets connus dans les messages de log', () {
    const logger = SafeLogger();
    const message =
        'token=NKC-SECRET-123 api_key=super-secret Authorization: Bearer abc123';

    final sanitized = logger.sanitize(message);

    expect(sanitized, isNot(contains('NKC-SECRET-123')));
    expect(sanitized, isNot(contains('super-secret')));
    expect(sanitized, isNot(contains('abc123')));
    expect(sanitized, contains('[REDACTED]'));
  });
}
