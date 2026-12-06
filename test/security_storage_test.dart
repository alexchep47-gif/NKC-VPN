import 'package:flutter_test/flutter_test.dart';
import 'package:nkc_vpn/storage/session_store.dart';

void main() {
  test('SessionStore clears token',
      () {
    final store = SessionStore();
    store.token = 'NKC-123';
    store.clear();
    expect(store.token, isNull);
  });
}
