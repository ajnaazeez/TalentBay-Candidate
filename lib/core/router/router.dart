import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/controllers/auth_controller.dart';
import '../../features/auth/views/login_screen.dart';
import '../../features/auth/views/register_screen.dart';
import '../../features/auth/views/terms_and_conditions_screen.dart';
import '../../features/auth/views/otp_verification_screen.dart';
import '../../features/home/views/home_screen.dart';
import '../../features/candidate/views/profile_screen.dart';
import '../../features/candidate/views/edit_profile_basic_screen.dart';
import '../../features/settings/views/settings_screen.dart';
import '../../features/jobs/views/job_details_screen.dart';
import '../../features/home/views/invitations_screen.dart';
import '../../features/notifications/views/notification_screen.dart';
import '../../features/assessment/views/career_readiness_screen.dart';
import '../../features/candidate/views/ai_cv/ai_cv_input_screen.dart';
import '../../features/mentorship/models/mentorship_models.dart';
import '../../features/mentorship/views/mentorship_home_screen.dart';
import '../../features/mentorship/views/find_mentors_screen.dart';
import '../../features/mentorship/views/mentor_details_screen.dart';
import '../../features/mentorship/views/candidate_mentorship_profile_screen.dart';
import '../../features/mentorship/views/mentorship_requests_screen.dart';
import '../../features/mentorship/views/mentorship_chat_list_screen.dart';
import '../../features/mentorship/views/mentorship_chat_screen.dart';
import '../../features/ai_assistant/views/ai_assistant_screen.dart';

bool isExternalFirebaseAuthCallbackUri(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final path = uri.path.toLowerCase();

  if (scheme.startsWith('app-') &&
      (host == 'firebaseauth' ||
          path.contains('firebaseauth') ||
          path == '/link')) {
    return true;
  }
  if (scheme.startsWith('com.googleusercontent.apps.') &&
      (host == 'firebaseauth' ||
          path.contains('firebaseauth') ||
          path == '/link')) {
    return true;
  }
  if (host == 'firebaseauth' ||
      path == '/firebaseauth/link' ||
      path.startsWith('/firebaseauth/') ||
      path.startsWith('/__/auth/')) {
    return true;
  }
  if (path == '/link' && uri.queryParameters.containsKey('deep_link_id')) {
    return true;
  }
  return false;
}

class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    _authSub = ref.listen(authStateChangesProvider, (_, _) {
      notifyListeners();
    });
    _holdSub = ref.listen(authNavigationHoldProvider, (_, _) {
      notifyListeners();
    });
  }

  late final ProviderSubscription<AsyncValue<User?>> _authSub;
  late final ProviderSubscription<bool> _holdSub;

  @override
  void dispose() {
    _authSub.close();
    _holdSub.close();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);
  String? lastValidLocation;

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(authStateChangesProvider);
      final hasError = authState.hasError;
      final currentUser = FirebaseAuth.instance.currentUser;
      final isAuthenticated =
          authState.value != null || (currentUser != null && !hasError);

      if (isExternalFirebaseAuthCallbackUri(state.uri)) {
        final fallback =
            lastValidLocation ?? (isAuthenticated ? '/home' : '/login');
        debugPrint(
          '[ROUTER_TRACE] redirect: ignoring Firebase Auth callback (${state.uri.scheme}://${state.uri.host}${state.uri.path}) -> returning $fallback',
        );
        return fallback;
      }

      final hold = ref.read(authNavigationHoldProvider);
      if (hold) {
        debugPrint('[ROUTER_TRACE] redirect: hold=true, suppressing redirection for ${state.uri.path}');
        return null;
      }

      final isLoading = authState.isLoading;

      final isOtpVerification = state.uri.path == '/otp-verification';
      final isLoggingIn = state.uri.path == '/login';
      final isRegistering = state.uri.path == '/register';
      final isTermsAndConditions = state.uri.path == '/terms-and-conditions';

      if (isLoading && currentUser == null) {
        debugPrint('[ROUTER_TRACE] redirect: auth loading and currentUser is null');
        return null;
      }

      if (isAuthenticated) {
        if (isLoggingIn ||
            isRegistering ||
            isOtpVerification ||
            isTermsAndConditions) {
          debugPrint('[ROUTER_TRACE] redirect: authenticated on auth screen (${state.uri.path}) -> redirecting to /home');
          lastValidLocation = '/home';
          return '/home';
        }
      } else {
        if (!isLoggingIn &&
            !isRegistering &&
            !isOtpVerification &&
            !isTermsAndConditions) {
          debugPrint('[ROUTER_TRACE] redirect: unauthenticated on protected screen (${state.uri.path}) -> redirecting to /login');
          lastValidLocation = '/login';
          return '/login';
        }
      }

      if (!isOtpVerification &&
          state.uri.scheme.isEmpty &&
          state.uri.path.isNotEmpty) {
        lastValidLocation = state.uri.toString();
      }

      debugPrint('[ROUTER_TRACE] redirect: no redirection needed for ${state.uri.path} (authenticated=$isAuthenticated)');
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/terms-and-conditions',
        builder: (context, state) => const TermsAndConditionsScreen(),
      ),
      GoRoute(
        path: '/otp-verification',
        builder: (context, state) {
          final extraRaw = state.extra;
          if (extraRaw is! Map) {
            return const LoginScreen();
          }
          final extra = Map<String, dynamic>.from(extraRaw);
          return OtpVerificationScreen(
            verificationId: (extra['verificationId'] as String?) ?? '',
            phoneNumber: (extra['phoneNumber'] as String?) ?? '',
            verificationType: (extra['verificationType'] as String?) ?? 'login',
            correlationId: extra['correlationId'] as String?,
            registrationData:
                extra['registrationData'] as Map<String, dynamic>?,
          );
        },
      ),
      GoRoute(path: '/home', builder: (context, state) => const HomeScreen()),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
        routes: [
          GoRoute(
            path: 'edit-basic',
            builder: (context, state) => const EditProfileBasicScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/invitations',
        builder: (context, state) => const InvitationsScreen(),
      ),
      GoRoute(
        path: '/job/:jobId',
        builder: (context, state) {
          final jobId = state.pathParameters['jobId'] ?? '';
          return JobDetailsScreen(jobId: jobId);
        },
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationScreen(),
      ),
      GoRoute(
        path: '/ai-cv-creation',
        builder: (context, state) => const AiCvInputScreen(),
      ),
      GoRoute(
        path: '/career-readiness',
        builder: (context, state) {
          final jobId = state.uri.queryParameters['jobId'];
          return CareerReadinessScreen(jobId: jobId);
        },
      ),
      GoRoute(
        path: '/ai-assistant',
        builder: (context, state) => const AiAssistantScreen(),
      ),
      GoRoute(
        path: '/mentorship',
        builder: (context, state) => const MentorshipHomeScreen(),
        routes: [
          GoRoute(
            path: 'discover',
            builder: (context, state) => const FindMentorsScreen(),
          ),
          GoRoute(
            path: 'mentor/:mentorId',
            builder: (context, state) {
              final mentorId = state.pathParameters['mentorId'] ?? '';
              final extra = state.extra is MentorPublicProfile
                  ? state.extra as MentorPublicProfile
                  : null;
              return MentorDetailsScreen(
                mentorId: mentorId,
                initialMentor: extra,
              );
            },
          ),
          GoRoute(
            path: 'profile',
            builder: (context, state) => const CandidateMentorshipProfileScreen(),
          ),
          GoRoute(
            path: 'requests',
            builder: (context, state) => MentorshipRequestsScreen(
              initialRequestId: state.uri.queryParameters['requestId'],
            ),
          ),
          GoRoute(
            path: 'chats',
            builder: (context, state) => const MentorshipChatListScreen(),
          ),
          GoRoute(
            path: 'chat/:chatId',
            builder: (context, state) {
              final chatId = state.pathParameters['chatId'] ?? '';
              final extra = state.extra is MentorChatThreadModel
                  ? state.extra as MentorChatThreadModel
                  : null;
              return MentorshipChatScreen(
                chatId: chatId,
                initialThread: extra,
              );
            },
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
