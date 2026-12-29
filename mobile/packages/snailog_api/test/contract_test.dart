// Sanity checks that generated models round-trip real backend payloads.
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_api/auth.dart' as auth;
import 'package:test/test.dart';

void main() {
  test('User decodes the /api/v1/users/me/ payload', () {
    final user = User.fromJson({
      'id': '019a0000-0000-7000-8000-000000000000',
      'email': 'a@example.com',
      'name': 'Shelly',
      'date_joined': '2026-11-19T03:00:00Z',
      'has_password': false,
    });
    expect(user.email, 'a@example.com');
    expect(user.dateJoined.isUtc, isTrue);
    expect(user.hasPassword, isFalse); // came with Google
  });

  test('AuthenticationMeta exposes the JWT pair', () {
    final meta = auth.AuthenticationMeta.fromJson({
      'is_authenticated': true,
      'access_token': 'a',
      'refresh_token': 'r',
    });
    expect(meta.refreshToken, 'r');
  });

  test('unknown flow ids are preserved, not rejected (forward compatibility)', () {
    final id = auth.FlowId.fromJson('some_future_flow');
    expect(id, isA<auth.FlowIdUnknown>());
  });
}
