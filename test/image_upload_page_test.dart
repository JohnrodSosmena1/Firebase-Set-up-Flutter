import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:firebase_setup/dashboard_page.dart';
import 'package:firebase_setup/image_upload_page.dart';

class _TestHttpOverrides extends HttpOverrides {}

class _FakeImagePickerPlatform extends ImagePickerPlatform {
  XFile? nextFile;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    return nextFile;
  }

  @override
  Future<XFile?> getImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
  }) async {
    return nextFile;
  }
}

final Uint8List _validPngBytes = Uint8List.fromList([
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

void main() {
  late _FakeImagePickerPlatform fakePicker;

  setUp(() {
    HttpOverrides.global = _TestHttpOverrides();
    fakePicker = _FakeImagePickerPlatform();
    ImagePickerPlatform.instance = fakePicker;
  });

  testWidgets('Dashboard navigates to ImageUploadPage', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: DashboardPage(username: 'admin'),
      ),
    );

    final uploadButton = find.widgetWithText(ElevatedButton, 'Upload Image');
    expect(uploadButton, findsOneWidget);

    await tester.ensureVisible(uploadButton);
    await tester.tap(uploadButton);
    await tester.pumpAndSettle();

    expect(find.text('Cloudinary Image Upload'), findsOneWidget);
    expect(find.text('No image selected'), findsOneWidget);
  });

  testWidgets('Image selection validation, cancel, and upload flow',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Uri? capturedUri;
    String? capturedBody;

    final mockClient = MockClient((request) async {
      capturedUri = request.url;
      capturedBody = utf8.decode(request.bodyBytes, allowMalformed: true);

      return http.Response(
        jsonEncode({
          'secure_url':
              'https://res.cloudinary.com/dalvjt5u/image/upload/v1/sample.png',
        }),
        200,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: ImageUploadPage(clientFactory: () => mockClient),
      ),
    );

    // Upload button is disabled initially.
    final uploadBtnFinder = find.widgetWithText(ElevatedButton, 'Upload Image');
    final ElevatedButton initialBtn = tester.widget(uploadBtnFinder);
    expect(initialBtn.onPressed, isNull);

    // Unsupported format triggers validation message.
    fakePicker.nextFile = XFile.fromData(
      _validPngBytes,
      path: 'bad_image.gif',
      name: 'bad_image.gif',
      mimeType: 'image/gif',
    );
    await tester.tap(find.text('Select Image'));
    await tester.pumpAndSettle();
    expect(find.text('Select a JPG, JPEG, or PNG image.'), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
        .clearSnackBars();
    await tester.pumpAndSettle();

    // Oversized image (> 5 MB) triggers validation message.
    fakePicker.nextFile = XFile.fromData(
      Uint8List(5 * 1024 * 1024 + 1),
      path: 'too_big.png',
      name: 'too_big.png',
      mimeType: 'image/png',
    );
    await tester.tap(find.text('Select Image'));
    await tester.pumpAndSettle();
    expect(find.text('Select an image smaller than 5 MB.'), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
        .clearSnackBars();
    await tester.pumpAndSettle();

    // Select a valid PNG -> preview appears and Upload button becomes enabled.
    fakePicker.nextFile = XFile.fromData(
      _validPngBytes,
      path: 'photo.png',
      name: 'photo.png',
      mimeType: 'image/png',
    );
    await tester.tap(find.text('Select Image'));
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    final ElevatedButton enabledBtn = tester.widget(uploadBtnFinder);
    expect(enabledBtn.onPressed, isNotNull);

    // Cancelling next selection preserves existing selection.
    fakePicker.nextFile = null;
    await tester.tap(find.text('Select Image'));
    await tester.pumpAndSettle();
    expect(find.text('photo.png'), findsOneWidget);

    // Upload valid image -> sends request with preset and displays URL.
    await tester.tap(uploadBtnFinder);
    await tester.pumpAndSettle();

    expect(
      capturedUri.toString(),
      'https://api.cloudinary.com/v1_1/dalvjt5u/image/upload',
    );
    expect(capturedBody, contains('name="upload_preset"'));
    expect(capturedBody, contains('cloudinary.upload'));
    expect(capturedBody, contains('filename="photo.png"'));
    expect(find.text('Image uploaded successfully!'), findsOneWidget);
    expect(find.text('Uploaded Image'), findsOneWidget);
    expect(find.text('Cloudinary Image URL'), findsOneWidget);
    expect(
      find.text(
        'https://res.cloudinary.com/dalvjt5u/image/upload/v1/sample.png',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Displays error message when Cloudinary rejects upload',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final failingClient = MockClient(
      (request) async => http.Response('{"error":{"message":"Bad preset"}}', 400),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ImageUploadPage(clientFactory: () => failingClient),
      ),
    );

    fakePicker.nextFile = XFile.fromData(
      _validPngBytes,
      path: 'photo.jpg',
      name: 'photo.jpg',
      mimeType: 'image/jpeg',
    );
    await tester.tap(find.text('Select Image'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ElevatedButton, 'Upload Image'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Upload did not complete:'),
      findsOneWidget,
    );
  });
}
