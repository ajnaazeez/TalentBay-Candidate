import 'dart:developer' as developer;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'firebase_options.dart';
import 'core/router/router.dart';
import 'notification/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Enable edge-to-edge display
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Set transparent status and navigation bars
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider(),
      providerApple: kDebugMode ? const AppleDebugProvider() : const AppleDeviceCheckProvider(),
    );
  } catch (e) {
    debugPrint('Firebase AppCheck activation warning: $e');
  }

  try {
    final initStatus = await MobileAds.instance.initialize();
    developer.log('Google Mobile Ads SDK initialized: ${initStatus.adapterStatuses}', name: 'GoogleMobileAds');
    debugPrint('Google Mobile Ads SDK initialized: ${initStatus.adapterStatuses}');
  } catch (e, st) {
    developer.log('Google Mobile Ads SDK initialization error: $e', error: e, stackTrace: st, name: 'GoogleMobileAds');
    debugPrint('Google Mobile Ads SDK initialization error: $e\n$st');
  }

  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  @override
  void initState() {
    super.initState();
    // Delay initialization to make sure context is available
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final router = ref.read(routerProvider);
      await NotificationService(router).init();
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'TalentBay Candidate',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        final mediaQueryData = MediaQuery.of(context);
        final shortestSide = mediaQueryData.size.shortestSide;
        final isTablet = shortestSide >= 600;
        final textScaleFactor = isTablet ? 1.15 : 1.0;
        
        return MediaQuery(
          data: mediaQueryData.copyWith(
            textScaler: TextScaler.linear(textScaleFactor),
          ),
          child: child,
        );
      },
    );
  }
}
