import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:talentbay_candidate/features/auth/controllers/auth_controller.dart';
import 'package:talentbay_candidate/features/auth/views/login_screen.dart';
import 'package:talentbay_candidate/features/auth/widgets/success_stories_banner.dart';

class _FakeAuthController extends AuthController {
  @override
  Future<void> build() async {}
}

Future<void> _setupOfflineFontsAndAssets() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  Future<ByteData?> tryReadFile(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    final bytes = await file.readAsBytes();
    return ByteData.view(bytes.buffer);
  }

  Future<void> tryLoadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var added = false;
    for (final path in paths) {
      final bytes = await tryReadFile(path);
      if (bytes != null) {
        loader.addFont(Future.value(bytes));
        added = true;
      }
    }
    if (added) {
      await loader.load();
    }
  }

  const fontDir = r'C:\src\flutter\bin\cache\artifacts\material_fonts';
  await tryLoadFamily('Roboto', [
    '$fontDir\\roboto-regular.ttf',
    '$fontDir\\roboto-medium.ttf',
    '$fontDir\\roboto-bold.ttf',
    '$fontDir\\roboto-black.ttf',
    r'C:\Windows\Fonts\segoeui.ttf',
    r'C:\Windows\Fonts\segoeuib.ttf',
  ]);
  await tryLoadFamily('sans-serif', [
    '$fontDir\\roboto-regular.ttf',
    '$fontDir\\roboto-bold.ttf',
    r'C:\Windows\Fonts\segoeui.ttf',
  ]);
  await tryLoadFamily('Ahem', [
    '$fontDir\\roboto-regular.ttf',
    '$fontDir\\roboto-bold.ttf',
  ]);
  await tryLoadFamily('MaterialIcons', [
    '$fontDir\\materialicons-regular.otf',
  ]);

  final boldBytes = await tryReadFile('$fontDir\\roboto-black.ttf') ??
      await tryReadFile(r'C:\Windows\Fonts\segoeuib.ttf');
  final regularBytes = await tryReadFile('$fontDir\\roboto-regular.ttf') ??
      await tryReadFile(r'C:\Windows\Fonts\segoeui.ttf');

  final splashBytes = await rootBundle.load('assets/images/splash.png');
  ByteData? fontManifestBytes;
  try {
    fontManifestBytes = await rootBundle.load('FontManifest.json');
  } catch (_) {}

  final existingManifest = await rootBundle.load('AssetManifest.bin');
  final decoded =
      const StandardMessageCodec().decodeMessage(existingManifest) as Map?;
  final patchedManifest = <Object?, Object?>{};
  if (decoded != null) {
    patchedManifest.addAll(decoded);
  }
  const jostAssetKey = 'google_fonts/Jost-Black.ttf';
  patchedManifest[jostAssetKey] = <Object?>[
    <Object?, Object?>{'asset': jostAssetKey},
  ];
  final encodedManifest =
      const StandardMessageCodec().encodeMessage(patchedManifest)!;

  final jostFontBytes = boldBytes ?? regularBytes ?? ByteData(0);

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (ByteData? message) async {
    if (message == null) return null;
    final key = utf8.decode(
      message.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes),
    );
    if (key == 'AssetManifest.bin') return encodedManifest;
    if (key == jostAssetKey) return jostFontBytes;
    if (key == 'assets/images/splash.png') return splashBytes;
    if (key == 'FontManifest.json') return fontManifestBytes;
    return null;
  });
}

Future<void> _maybeCaptureBoundary(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  const dirPath = String.fromEnvironment('SCREENSHOT_DIR');
  if (dirPath.isEmpty) return;

  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/images/splash.png'),
      boundaryKey.currentContext!,
    );
  });
  await tester.pumpAndSettle();

  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData != null) {
      final outFile = File('$dirPath${Platform.pathSeparator}$fileName');
      await outFile.writeAsBytes(byteData.buffer.asUint8List());
    }
  });
}

void main() {
  setUpAll(() async {
    await _setupOfflineFontsAndAssets();
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
  });

  testWidgets(
      'SuccessStoriesBanner displays Coming Soon copy without overflow across widths and themes',
      (WidgetTester tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final width in [280.0, 342.0, 452.0]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: const SuccessStoriesBanner(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('TalentBay Success Stories'), findsOneWidget);
        expect(find.text('COMING SOON'), findsOneWidget);
        expect(
          find.text('Real career journeys. Real opportunities. Real success.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
      'LoginScreen preserves existing login form and renders SuccessStoriesBanner cleanly',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final lightKey = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.light),
          home: RepaintBoundary(
            key: lightKey,
            child: const LoginScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SIGN IN'), findsNWidgets(2));
    expect(find.text('Use OTP'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    expect(find.text('TalentBay Success Stories'), findsOneWidget);
    expect(find.text('COMING SOON'), findsOneWidget);
    expect(
      find.text('Real career journeys. Real opportunities. Real success.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await _maybeCaptureBoundary(tester, lightKey, 'flutter_login_light.png');

    // Verify OTP toggle remains intact
    await tester.tap(find.text('Use OTP'));
    await tester.pump();
    expect(find.text('Use Password'), findsOneWidget);
    expect(find.text('Mobile Number'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'LoginScreen dark mode renders SuccessStoriesBanner without overflow',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final darkKey = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_FakeAuthController.new),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark),
          home: RepaintBoundary(
            key: darkKey,
            child: const LoginScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TalentBay Success Stories'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _maybeCaptureBoundary(tester, darkKey, 'flutter_login_dark.png');
  });
}
