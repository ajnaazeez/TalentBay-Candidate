import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'notification_navigation.dart';
import 'repositories/notification_repository.dart';

// Top level function for handling background messages
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('Handling a background message: ${message.messageId}');
}

@pragma('vm:entry-point')
void _localNotificationBackgroundHandler(NotificationResponse response) {
  debugPrint('Local notification clicked in background: ${response.payload}');
}

class NotificationService {
  NotificationService(
    this._router, {
    NotificationRepository? notificationRepository,
    String? Function()? currentUserIdProvider,
  })  : _notificationRepository =
            notificationRepository ?? NotificationRepository(),
        _currentUserIdProvider = currentUserIdProvider;

  FirebaseMessaging get _firebaseMessaging => FirebaseMessaging.instance;
  FlutterLocalNotificationsPlugin get _localNotificationsPlugin =>
      _localNotificationsPluginInstance ??= FlutterLocalNotificationsPlugin();
  FlutterLocalNotificationsPlugin? _localNotificationsPluginInstance;

  final GoRouter _router;
  final NotificationRepository _notificationRepository;
  final String? Function()? _currentUserIdProvider;

  bool _initialized = false;
  final Set<String> _handledMessageIds = <String>{};
  String? _lastNavigationKey;
  DateTime? _lastNavigationAt;
  StreamSubscription<User?>? _pendingAuthSubscription;

  String? _resolveCurrentUserId() {
    if (_currentUserIdProvider != null) {
      return _currentUserIdProvider();
    }
    if (Firebase.apps.isEmpty) return null;
    return FirebaseAuth.instance.currentUser?.uid;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    // Request permission
    final NotificationSettings settings =
        await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      debugPrint('User granted notification permissions');
    }

    // Register Background Handler
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Initialise local notifications
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings();

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    await _localNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        _handleNotificationTap(response.payload);
      },
      onDidReceiveBackgroundNotificationResponse:
          _localNotificationBackgroundHandler,
    );

    // Handle messages while in Foreground
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('Got a message whilst in the foreground!');
      final RemoteNotification? notification = message.notification;
      final AndroidNotification? android = message.notification?.android;

      if (notification != null && android != null) {
        final payloadMap = Map<String, dynamic>.from(message.data);
        if (notification.title != null && !payloadMap.containsKey('title')) {
          payloadMap['title'] = notification.title;
        }
        _localNotificationsPlugin.show(
          id: notification.hashCode,
          title: notification.title ?? '',
          body: notification.body ?? '',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'talentbay_candidate_channel',
              'TalentBay Candidate Notifications',
              channelDescription: 'Notifications for jobs and updates',
              icon: '@mipmap/ic_launcher',
              importance: Importance.max,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
          payload: payloadMap.isNotEmpty ? jsonEncode(payloadMap) : null,
        );
      }
    });

    // Handle background notification clicks
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleMessageOpen(message);
    });

    // Handle notification click from terminated state (FCM)
    final RemoteMessage? initialMessage =
        await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      await _handleMessageOpen(initialMessage);
    } else {
      // Handle local notification launch from terminated state
      final launchDetails =
          await _localNotificationsPlugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        await _handleNotificationTap(
          launchDetails?.notificationResponse?.payload,
        );
      }
    }

    // Save Token
    await saveUserToken();

    // Listen to token refresh
    _firebaseMessaging.onTokenRefresh.listen((String token) {
      _updateUserTokenInFirestore(token);
    });
  }

  Future<String?> _handleMessageOpen(RemoteMessage message) async {
    debugPrint('Message clicked! id=${message.messageId}');
    if (message.data.isEmpty) return null;
    final data = Map<String, dynamic>.from(message.data);
    if (message.notification?.title != null && !data.containsKey('title')) {
      data['title'] = message.notification!.title;
    }
    return handleNotificationData(data, messageId: message.messageId);
  }

  Future<String?> _handleNotificationTap(String? payload) async {
    if (payload == null || payload.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        return handleNotificationData(Map<String, dynamic>.from(decoded));
      }
    } catch (e) {
      debugPrint('Failed to decode notification payload: $e');
    }
    return null;
  }

  /// Resolves, deduplicates, marks read, and navigates for a push/local payload.
  /// Returns the navigated route path, or `null` if ignored/unactionable.
  Future<String?> handleNotificationData(
    Map<String, dynamic> data, {
    String? currentUserId,
    String? messageId,
  }) async {
    final trimmedMessageId = messageId?.trim() ?? '';
    if (trimmedMessageId.isNotEmpty) {
      if (_handledMessageIds.contains(trimmedMessageId)) {
        return null;
      }
      _handledMessageIds.add(trimmedMessageId);
      if (_handledMessageIds.length > 50) {
        _handledMessageIds.remove(_handledMessageIds.first);
      }
    }

    final resolvedUid = currentUserId ?? _resolveCurrentUserId();
    final target = resolveNotificationTarget(
      data: data,
      currentUserId: resolvedUid,
    );

    final routePath = target.routePath;
    if (routePath == null || routePath.isEmpty) {
      return null;
    }

    final now = DateTime.now();
    final navKey = '${target.kind.name}|$routePath';
    if (_lastNavigationKey == navKey &&
        _lastNavigationAt != null &&
        now.difference(_lastNavigationAt!) < const Duration(milliseconds: 1200)) {
      return null;
    }
    _lastNavigationKey = navKey;
    _lastNavigationAt = now;

    if (resolvedUid != null && resolvedUid.isNotEmpty) {
      unawaited(
        _notificationRepository.markMatchingNotificationsRead(
          userId: resolvedUid,
          notificationId: target.notificationId,
          chatId: target.chatId,
          requestId: target.requestId,
        ),
      );
    }

    // If cold start auth hasn't hydrated yet in Firebase runtime, wait once for user login
    if (_currentUserIdProvider == null &&
        Firebase.apps.isNotEmpty &&
        FirebaseAuth.instance.currentUser == null) {
      await _pendingAuthSubscription?.cancel();
      _pendingAuthSubscription = FirebaseAuth.instance
          .authStateChanges()
          .where((user) => user != null)
          .take(1)
          .listen((user) {
        if (user != null) {
          unawaited(
            _notificationRepository.markMatchingNotificationsRead(
              userId: user.uid,
              notificationId: target.notificationId,
              chatId: target.chatId,
              requestId: target.requestId,
            ),
          );
          _pushIfNotAlreadyAt(routePath);
        }
      });
      return routePath;
    }

    _pushIfNotAlreadyAt(routePath);
    return routePath;
  }

  void _pushIfNotAlreadyAt(String routePath) {
    final currentUri = _router.routerDelegate.currentConfiguration.uri.toString();
    if (currentUri == routePath) {
      return;
    }
    _router.push(routePath);
  }

  Future<void> saveUserToken() async {
    try {
      String? token;

      if (Platform.isIOS) {
        // Required for iOS
        token = await _firebaseMessaging.getAPNSToken();
        if (token != null) {
          token = await _firebaseMessaging.getToken();
        }
      } else {
        token = await _firebaseMessaging.getToken();
      }

      debugPrint('FCM Token: $token');
      if (token != null) {
        await _updateUserTokenInFirestore(token);
      }
    } catch (e) {
      debugPrint('Failed to get FCM token: $e');
    }
  }

  Future<void> _updateUserTokenInFirestore(String token) async {
    if (Firebase.apps.isEmpty) return;
    final User? currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      try {
        await FirebaseFirestore.instance
            .collection('candidates')
            .doc(currentUser.uid)
            .update({
              'fcmTokens': FieldValue.arrayUnion([token]),
            });
      } catch (e) {
        // Collection might not be created or user doc doesn't exist
        debugPrint('Error saving token: $e');
      }
    }
  }
}
