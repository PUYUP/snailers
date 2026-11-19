// End-to-end smoke test of the *generated* client against a running backend.
//
//   make up && make dev      # in another terminal
//   make smoke
//
// Signs up a throwaway user, reads the verification code from Mailpit, verifies,
// calls the domain API with the JWT and rotates the refresh token.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:snailstamp_api/api_v1.dart';
import 'package:snailstamp_api/auth.dart' as auth;

Future<void> main() async {
  final baseUrl = Platform.environment['API_BASE_URL'] ?? 'http://localhost:8000';
  final mailpit = Platform.environment['MAILPIT_URL'] ?? 'http://localhost:8025';
  final email = 'smoke+${DateTime.now().millisecondsSinceEpoch}@example.com';
  final dio = Dio(BaseOptions(baseUrl: baseUrl));
  final authApi = auth.AuthApi(dio);

  step('signup $email');
  final signup = await authApi.authenticationAccount.postAuthSignup(
    body: auth.Signup(email: auth.Email(email), password: auth.Password('Sn4il-stamp-pw!')),
  );
  final sessionToken = switch (signup) {
    auth.PostAuthSignup401(:final value) => value.meta.sessionToken!,
    final other => fail('expected pending verify_email flow, got $other'),
  };

  step('fetch verification code from Mailpit');
  final code = await _latestCode(Dio(BaseOptions(baseUrl: mailpit)), email);

  step('verify email with code $code');
  final verified = await authApi.authenticationAccount.postAuthEmailVerify(
    body: auth.VerifyEmail(key: code),
    options: Options(headers: {'X-Session-Token': sessionToken}),
  );
  final meta = switch (verified) {
    auth.PostAuthEmailVerify200(:final value) => value.meta,
    final other => fail('verification failed: $other'),
  };

  step('GET /api/v1/users/me/ with the access token');
  final api = SnailstampApiV1(
    Dio(BaseOptions(baseUrl: baseUrl, headers: {'Authorization': 'Bearer ${meta.accessToken}'})),
  );
  final me = await api.users.usersMeRetrieve();
  if (me.email != email) fail('unexpected user ${me.email}');

  step('PATCH name');
  final patched = await api.users.usersMePartialUpdate(body: PatchedUserRequest(name: 'Smoke'));
  if (patched.name != 'Smoke') fail('name not updated');

  step('refresh token rotation');
  final refreshed = await authApi.tokens.postTokensRefresh(
    body: auth.PostTokensRefreshRequest(refreshToken: auth.RefreshToken(meta.refreshToken!)),
  );
  if (refreshed is! auth.PostTokensRefresh200) fail('refresh failed: $refreshed');
  if (refreshed.value.data.refreshToken?.value == meta.refreshToken) fail('refresh not rotated');

  stdout.writeln('\n✓ generated client and backend agree on every call');
}

Future<String> _latestCode(Dio mailpit, String email) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    final list = await mailpit.get<Map<String, dynamic>>(
      '/api/v1/search',
      queryParameters: {'query': 'to:"$email"'},
    );
    final messages = (list.data!['messages'] as List<dynamic>).cast<Map<String, dynamic>>();
    if (messages.isNotEmpty) {
      final message = await mailpit.get<Map<String, dynamic>>(
        '/api/v1/message/${messages.first['ID']}',
      );
      final match = RegExp(
        r'^\s*([A-Z0-9]{4}-[A-Z0-9]{4})\s*$',
        multiLine: true,
      ).firstMatch(message.data!['Text'] as String);
      if (match != null) return match.group(1)!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('no verification email for $email');
}

void step(String message) => stdout.writeln('→ $message');

Never fail(String message) {
  stderr.writeln('✗ $message');
  exit(1);
}
