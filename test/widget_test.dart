import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:firebase_setup/auth_gate.dart';
import 'package:firebase_setup/login_screen.dart';
import 'package:firebase_setup/main.dart';
import 'package:firebase_setup/main_screen.dart';
import 'package:firebase_setup/profile_page.dart';
import 'package:firebase_setup/register_screen.dart';
import 'package:firebase_setup/social_media/create_post_sheet.dart';
import 'package:firebase_setup/social_media/post_card.dart';

class _TestHttpOverrides extends HttpOverrides {}

class _MockImagePickerPlatform extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    final bytes = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);
    return XFile.fromData(
      bytes,
      path: 'uploaded_photo.png',
      name: 'uploaded_photo.png',
      mimeType: 'image/png',
    );
  }

  @override
  Future<XFile?> getImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
  }) async {
    return getImageFromSource(source: source);
  }
}

class _FakeUser extends Fake implements User {
  @override
  final String uid;
  @override
  final String? email;
  @override
  final bool isAnonymous;

  _FakeUser({
    required this.uid,
    this.email,
    this.isAnonymous = false,
  });
}

class _FakeUserCredential extends Fake implements UserCredential {
  @override
  final User? user;

  _FakeUserCredential(this.user);
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  String? lastSignInEmail;
  String? lastRegisterEmail;
  bool signedOut = false;
  FirebaseAuthException? errorToThrow;

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    lastSignInEmail = email;
    return _FakeUserCredential(_FakeUser(uid: 'uid-1', email: email));
  }

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (errorToThrow != null) throw errorToThrow!;
    lastRegisterEmail = email;
    return _FakeUserCredential(_FakeUser(uid: 'uid-2', email: email));
  }

  @override
  Future<void> signOut() async {
    signedOut = true;
  }
}

void main() {
  setUp(() {
    HttpOverrides.global = _TestHttpOverrides();
    ImagePickerPlatform.instance = _MockImagePickerPlatform();
  });

  testWidgets('AuthGate routes loading, anonymous, signed-in, and signed-out',
      (WidgetTester tester) async {
    final controller = StreamController<User?>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      StudentApp(home: AuthGate(authStream: controller.stream)),
    );

    // Waiting state shows loading indicator
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Null user -> LoginScreen
    controller.add(null);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    // Anonymous user -> LoginScreen
    controller.add(_FakeUser(uid: 'anon-uid', isAnonymous: true));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    // Authenticated email/password user -> MainScreen with Dashboard
    controller.add(_FakeUser(uid: 'uid-alice', email: 'alice@example.com'));
    await tester.pumpAndSettle();
    expect(find.byType(MainScreen), findsOneWidget);
    expect(find.text('Welcome, alice@example.com!'), findsOneWidget);

    // Sign out -> back to LoginScreen
    controller.add(null);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('LoginScreen validates inputs and handles FirebaseAuthException',
      (WidgetTester tester) async {
    final fakeAuth = _FakeFirebaseAuth();
    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(auth: fakeAuth)),
    );

    // Empty fields fail validation
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);

    // Invalid credentials show FirebaseAuthException code
    fakeAuth.errorToThrow = FirebaseAuthException(code: 'invalid-credential');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'alice@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'wrongpass',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();
    expect(find.text('Login failed: invalid-credential'), findsOneWidget);

    // Valid credentials call signInWithEmailAndPassword
    fakeAuth.errorToThrow = null;
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();
    expect(fakeAuth.lastSignInEmail, 'alice@example.com');
  });

  testWidgets('RegisterScreen validates inputs and creates account',
      (WidgetTester tester) async {
    final fakeAuth = _FakeFirebaseAuth();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RegisterScreen(auth: fakeAuth),
                  ),
                );
              },
              child: const Text('Open Register'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Register'));
    await tester.pumpAndSettle();

    // Validation blocks mismatched passwords and short passwords
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'invalid-email',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      '123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      '456',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Register'));
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Use at least 6 characters.'), findsOneWidget);
    expect(find.text('Passwords do not match.'), findsOneWidget);

    // Valid registration pops back
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'bob@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm Password'),
      'secret123',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Register'));
    await tester.pumpAndSettle();

    expect(fakeAuth.lastRegisterEmail, 'bob@example.com');
    expect(find.text('Open Register'), findsOneWidget);
  });

  testWidgets('MainScreen modules and ProfilePage logout work for signed-in user',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final user = _FakeUser(uid: 'uid-alice', email: 'alice@example.com');
    await tester.pumpWidget(
      MaterialApp(home: MainScreen(user: user)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome, alice@example.com!'), findsOneWidget);

    final navCalculator = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Calculator'),
    );
    final navSocial = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Social'),
    );
    final navProfile = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Profile'),
    );

    // Calculator works
    await tester.tap(navCalculator);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'First Number'),
      '10',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Second Number'),
      '5',
    );
    await tester.tap(find.widgetWithText(ElevatedButton, '+'));
    await tester.pump();
    expect(find.text('15.0'), findsOneWidget);

    // Social post displays signed-in email
    await tester.tap(navSocial);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tap to upload photo from device'));
    await tester.pumpAndSettle();
    final captionField = find.descendant(
      of: find.byType(CreatePostSheet),
      matching: find.byType(TextField),
    );
    await tester.enterText(captionField, 'Post from Alice');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Submit Post'));
    await tester.pumpAndSettle();
    expect(find.text('Post from Alice'), findsOneWidget);
    expect(find.text('alice@example.com'), findsOneWidget);

    // Like & comment work
    await tester.tap(
      find.descendant(
        of: find.byType(PostCard).first,
        matching: find.widgetWithText(TextButton, 'Like'),
      ),
    );
    await tester.pump();
    expect(find.widgetWithText(TextButton, 'Liked'), findsOneWidget);

    // Profile displays email and UID
    await tester.tap(navProfile);
    await tester.pumpAndSettle();
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(find.text('uid-alice'), findsOneWidget);

    // Standalone ProfilePage logout test with injected FakeFirebaseAuth
    final fakeAuth = _FakeFirebaseAuth();
    await tester.pumpWidget(
      MaterialApp(home: ProfilePage(user: user, auth: fakeAuth)),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, 'Logout'));
    await tester.pumpAndSettle();
    expect(fakeAuth.signedOut, isTrue);
  });
}
