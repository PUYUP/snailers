import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/app.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/auth/data/auth_repository.dart';
import 'package:snailog_core/src/features/auth/data/google_accounts.dart';
import 'package:snailog_core/src/features/auth/presentation/auth_ui.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/hobbies.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

/// A phone where Google answers with [token].
class _Google implements GoogleAccounts {
  _Google({this.canSignIn = true, this.token = 'id-token', this.fails = false});

  @override
  final bool canSignIn;
  final String? token;
  final bool fails;

  @override
  String get clientId => 'web-client';

  @override
  Future<String?> pick() async => fails ? throw StateError('no Play services') : token;

  @override
  Future<void> forget() async {}
}

void main() {
  test('Google refusing is not the same as changing one’s mind', () {
    GoogleSignInException canceled(String? why) =>
        GoogleSignInException(code: GoogleSignInExceptionCode.canceled, description: why);
    expect(GoogleAccounts.changedTheirMind(canceled(null)), isTrue);
    expect(GoogleAccounts.changedTheirMind(canceled('[16] Account reauth failed.')), isFalse);
  });

  late _MockAuthRepository repository;

  Future<void> pumpApp(WidgetTester tester, {_Google? google}) async {
    // A phone-sized screen (iPhone 17 logical size), not the 800x600 test default.
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          googleAccountsProvider.overrideWithValue(google ?? _Google(canSignIn: false)),
          hobbyProvider.overrideWithValue(journalApp),
          // Signed-in users land on the home grid; its parts need an empty collection and feed.
          collectionApiProvider.overrideWithValue(emptyCollection()),
          feedApiProvider.overrideWithValue(fakeFeed()),
          myProfileProvider.overrideWith((ref) async => profile()),
        ],
        child: const SnailogApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    repository = _MockAuthRepository();
    when(() => repository.hasSession()).thenAnswer((_) async => false);
  });

  group('continue with Google', () {
    final button = find.text('Continue with Google');

    setUp(() {
      when(() => repository.signInWithGoogle(idToken: 'id-token', clientId: 'web-client'))
          .thenAnswer((_) async => const SignedIn());
    });

    testWidgets('is on both pages, with the terms, and signs in', (tester) async {
      await pumpApp(tester, google: _Google());
      expect(button, findsOneWidget);
      expect(find.textContaining('terms and community rules'), findsOneWidget);
      await tester.ensureVisible(find.textContaining('Create an account'));
      await tester.tap(find.textContaining('Create an account'));
      await tester.pumpAndSettle();
      expect(find.text('Start your collection'), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Start your collection'), findsNothing);
      verify(() => repository.signInWithGoogle(idToken: 'id-token', clientId: 'web-client'))
          .called(1);
    });

    testWidgets('changing your mind says nothing', (tester) async {
      await pumpApp(tester, google: _Google(token: null));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(FormMessage), findsNothing);
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('a phone where Google fails still has email', (tester) async {
      await pumpApp(tester, google: _Google(fails: true));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('use your email address'), findsOneWidget);
    });

    testWidgets('isn’t there where it can’t be used', (tester) async {
      await pumpApp(tester);
      expect(button, findsNothing);
      expect(find.text('or'), findsNothing);
    });
  });

  testWidgets('signed-out users land on sign in', (tester) async {
    await pumpApp(tester);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('sign in, sign up and reset have no top bar, and lead back to sign in', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byType(AppBar), findsNothing);

    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset password'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('the eye icon shows and hides the password', (tester) async {
    await pumpApp(tester);
    bool obscured() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('password')),
            matching: find.byType(EditableText),
          ),
        )
        .obscureText;

    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(obscured(), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(obscured(), isTrue);
  });

  testWidgets('sign in with an unverified email routes to verification', (tester) async {
    when(() => repository.signIn(email: 'a@example.com', password: 'secret-pw'))
        .thenAnswer((_) async => const EmailVerificationRequired());

    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'secret-pw');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Check your inbox'), findsOneWidget);
  });

  testWidgets('verification codes can be resent only every 3 minutes', (tester) async {
    when(() => repository.signIn(email: 'a@example.com', password: 'secret-pw'))
        .thenAnswer((_) async => const EmailVerificationRequired());
    when(() => repository.resendVerificationCode()).thenAnswer((_) async => null);
    Finder resend(String label) => find.widgetWithText(TextButton, label);
    bool enabled(Finder finder) => tester.widget<TextButton>(finder).onPressed != null;

    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'secret-pw');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(enabled(resend("Didn't get it? Resend code in 3:00")), isFalse);
    await tester.pump(const Duration(minutes: 2, seconds: 15));
    expect(enabled(resend("Didn't get it? Resend code in 45s")), isFalse);

    await tester.pump(const Duration(seconds: 45));
    await tester.tap(resend("Didn't get it? Resend code"));
    await tester.pump();
    await tester.pump();

    verify(() => repository.resendVerificationCode()).called(1);
    expect(find.text('A new code is on its way.'), findsOneWidget);
    expect(enabled(resend("Didn't get it? Resend code in 3:00")), isFalse);
  });

  testWidgets('server errors are shown on the form', (tester) async {
    when(
      () => repository.signIn(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => const AuthFailure('Incorrect email or password.'));

    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Incorrect email or password.'), findsOneWidget);
  });

  group('verification code input', () {
    String typed(String input) => VerificationCodeFormatter()
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: input))
        .text;

    test('formats as XXXX-XXXX while typing or pasting', () {
      expect(typed('bcd'), 'BCD');
      expect(typed('bcdf'), 'BCDF');
      expect(typed('bcdfg'), 'BCDF-G');
      expect(typed('xchk-ntgj'), 'XCHK-NTGJ');
      expect(typed(' xchk ntgj\n'), 'XCHK-NTGJ');
      expect(typed('XCHKNTGJEXTRA'), 'XCHK-NTGJ');
    });

    testWidgets('shows the format as a placeholder', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CodeField(controller: TextEditingController())),
        ),
      );
      expect(find.text('XXXX-XXXX'), findsOneWidget);
    });
  });

  group('forgot password', () {
    Future<void> reachNewPasswordStep(
      WidgetTester tester, {
      String confirmation = 'N3w-snail-pw!',
    }) async {
      await pumpApp(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset password'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('code')), 'bcdfghjk');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('password')), 'N3w-snail-pw!');
      await tester.enterText(find.byKey(const Key('password-confirmation')), confirmation);
      await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
      await tester.pumpAndSettle();
    }

    setUp(() {
      when(() => repository.requestPasswordReset(any())).thenAnswer((_) async => null);
      when(() => repository.confirmPasswordResetCode(any())).thenAnswer((_) async => null);
    });

    testWidgets('email, code and new password sign the user in', (tester) async {
      when(() => repository.resetPassword(any())).thenAnswer((_) async => const SignedIn());

      await reachNewPasswordStep(tester);

      verify(() => repository.requestPasswordReset('a@example.com')).called(1);
      verify(() => repository.confirmPasswordResetCode('BCDF-GHJK')).called(1);
      verify(() => repository.resetPassword('N3w-snail-pw!')).called(1);
      expect(
        find.bySemanticsLabel('snailog journal'),
        findsOneWidget,
      ); // in the app, on its home grid
    });

    testWidgets('returns to sign in when the server wants a fresh sign-in', (tester) async {
      when(() => repository.resetPassword(any()))
          .thenAnswer((_) async => const PasswordResetSignInRequired());

      await reachNewPasswordStep(tester);

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Password changed. Sign in with your new password.'), findsOneWidget);
    });

    testWidgets('a mismatched confirmation is caught before calling the server', (tester) async {
      await reachNewPasswordStep(tester, confirmation: 'N3w-snail-pw?');

      expect(find.text("Passwords don't match"), findsOneWidget);
      verifyNever(() => repository.resetPassword(any()));
    });

    testWidgets('a wrong code is reported and a new one can be requested', (tester) async {
      when(() => repository.confirmPasswordResetCode(any()))
          .thenAnswer((_) async => 'Incorrect code.');

      await pumpApp(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('code')), 'XXXX-XXXX');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Incorrect code.'), findsOneWidget);
      expect(find.byKey(const Key('password')), findsNothing);

      await tester.pump(const Duration(seconds: 30)); // resend cooldown
      await tester.tap(find.textContaining('Send a new code'));
      await tester.pumpAndSettle();
      verify(() => repository.requestPasswordReset('a@example.com')).called(2);
      expect(find.text('A new code is on its way.'), findsOneWidget);
    });

    testWidgets('a new code can be requested only every 30 seconds', (tester) async {
      when(() => repository.confirmPasswordResetCode(any()))
          .thenAnswer((_) async => 'Incorrect code.');
      Finder resend(String label) => find.widgetWithText(TextButton, label);
      bool enabled(Finder finder) => tester.widget<TextButton>(finder).onPressed != null;

      await pumpApp(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('email')), 'a@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // page transition

      expect(enabled(resend("Didn't get it? Send a new code in 30s")), isFalse);

      // A wrong code shows an error above the link; the countdown keeps going.
      await tester.pump(const Duration(seconds: 10));
      await tester.enterText(find.byKey(const Key('code')), 'XXXX-XXXX');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pump();
      expect(find.text('Incorrect code.'), findsOneWidget);
      expect(enabled(resend("Didn't get it? Send a new code in 20s")), isFalse);

      await tester.pump(const Duration(seconds: 20));
      expect(enabled(resend("Didn't get it? Send a new code")), isTrue);
      await tester.tap(resend("Didn't get it? Send a new code"));
      await tester.pump();
      await tester.pump();

      verify(() => repository.requestPasswordReset('a@example.com')).called(2);
      expect(enabled(resend("Didn't get it? Send a new code in 30s")), isFalse);
    });
  });
}
