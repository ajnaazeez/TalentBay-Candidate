import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kTaraFirstWelcomeText =
    "Hi! I'm Tara, your TalentBay assistant. If you face any issues or need help with anything, I'm always here for you. How can I help you today?";

const String kTaraChatGreetingText =
    "Hi there! I'm Tara. Need any help? Just let me know. 😊";

class TaraVoiceService {
  static const String _prefPrefix = 'talentbay_tara_welcomed_';
  static const String _voiceEnabledPrefix = 'talentbay_tara_voice_enabled_';
  static const MethodChannel _ttsChannel =
      MethodChannel('com.talentbay.candidate/tara_voice');

  static const double preferredSpeechRate = 1.11;
  static const double preferredPitch = 1.02;
  static const double preferredVolume = 0.92;

  static final ValueNotifier<bool> voiceEnabledNotifier =
      ValueNotifier<bool>(true);
  static final ValueNotifier<String?> speakingMessageIdNotifier =
      ValueNotifier<String?>(null);

  static bool _handlerRegistered = false;
  static int _playbackToken = 0;

  static void ensureInitialized() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    try {
      _ttsChannel.setMethodCallHandler((call) async {
        if (call.method == 'onSpeechState' && call.arguments is Map) {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          if (args['speaking'] == false) {
            speakingMessageIdNotifier.value = null;
          }
        }
      });
    } catch (_) {
      // Ignore handler registration error in unit test binding before init
    }
  }

  static String _resolveUid([String? explicitUid]) {
    if (explicitUid != null && explicitUid.trim().isNotEmpty) {
      return explicitUid.trim();
    }
    try {
      return FirebaseAuth.instance.currentUser?.uid ?? '';
    } catch (_) {
      return '';
    }
  }

  static String _voiceEnabledKey([String? explicitUid]) {
    final uid = _resolveUid(explicitUid);
    return '$_voiceEnabledPrefix${uid.isEmpty ? 'global' : uid}';
  }

  static Future<bool> isVoiceEnabled([String? explicitUid]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_voiceEnabledKey(explicitUid)) ?? true;
      voiceEnabledNotifier.value = enabled;
      return enabled;
    } catch (_) {
      return voiceEnabledNotifier.value;
    }
  }

  static Future<void> setVoiceEnabled(bool enabled, [String? explicitUid]) async {
    voiceEnabledNotifier.value = enabled;
    if (!enabled) {
      await stop();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_voiceEnabledKey(explicitUid), enabled);
    } catch (_) {
      // Ignore storage errors
    }
  }

  /// Cleans markdown formatting for natural speech without ever falling back to welcome text.
  static String sanitizeSpeechText(String rawText) {
    return rawText
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAllMapped(RegExp(r'`([^`]*)`'), (m) => m.group(1) ?? '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1) ?? '')
        .replaceAll(RegExp(r'^[#>\-*•]+\s+', multiLine: true), '')
        .replaceAll(RegExp(r'[*_~]+'), '')
        .replaceAll(RegExp(r'\s*[—–]+\s*'), ', ')
        .replaceAll(RegExp(r'\n+'), '. ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Future<bool> hasWelcomed([String? explicitUid]) async {
    final uid = _resolveUid(explicitUid);
    if (uid.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool('$_prefPrefix$uid') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markWelcomed([String? explicitUid]) async {
    final uid = _resolveUid(explicitUid);
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('$_prefPrefix$uid', true);
    } catch (_) {
      // Ignore storage errors
    }
  }

  static Future<String> getGreetingForUser([String? explicitUid]) async {
    return kTaraFirstWelcomeText;
  }

  static Future<bool> speakMessage({
    required String messageId,
    required String text,
    String? explicitUid,
  }) async {
    ensureInitialized();
    final enabled = await isVoiceEnabled(explicitUid);
    if (!enabled) {
      return false;
    }

    final cleanText = sanitizeSpeechText(text);
    if (cleanText.isEmpty) {
      return false;
    }

    final token = ++_playbackToken;
    if (speakingMessageIdNotifier.value != null) {
      try {
        await _ttsChannel.invokeMethod<void>('stop');
      } catch (_) {}
    }

    if (token != _playbackToken) return false;
    speakingMessageIdNotifier.value = messageId;

    try {
      final result = await _ttsChannel.invokeMethod<dynamic>('speak', {
        'text': cleanText,
        'voiceGender': 'female',
        'rate': preferredSpeechRate,
        'pitch': preferredPitch,
        'volume': preferredVolume,
      });
      if (token != _playbackToken) return false;
      final ok = result is bool ? result : true;
      if (!ok) {
        speakingMessageIdNotifier.value = null;
      }
      return ok;
    } catch (_) {
      if (token == _playbackToken) {
        speakingMessageIdNotifier.value = null;
      }
      return false;
    }
  }

  static Future<bool> speakWelcome({
    String text = kTaraFirstWelcomeText,
    String? explicitUid,
  }) {
    return speakMessage(
      messageId: 'welcome_local',
      text: text,
      explicitUid: explicitUid,
    );
  }

  static Future<void> stop() async {
    _playbackToken += 1;
    speakingMessageIdNotifier.value = null;
    try {
      await _ttsChannel.invokeMethod<void>('stop');
    } catch (_) {
      // Ignore missing channel or dispose race
    }
  }

  static Future<bool> triggerOneTimeWelcome([String? explicitUid]) async {
    final uid = _resolveUid(explicitUid);
    if (uid.isEmpty) return false;
    final enabled = await isVoiceEnabled(uid);
    if (!enabled) return false;
    final welcomed = await hasWelcomed(uid);
    if (welcomed) return false;
    final spoken = await speakWelcome(
      text: kTaraFirstWelcomeText,
      explicitUid: uid,
    );
    if (spoken) {
      await markWelcomed(uid);
    }
    return spoken;
  }

  static Future<bool> triggerWelcomeOnScreenOpen([String? explicitUid]) async {
    final uid = _resolveUid(explicitUid);
    final enabled = await isVoiceEnabled(uid);
    if (!enabled) return false;
    final spoken = await speakWelcome(
      text: kTaraFirstWelcomeText,
      explicitUid: uid,
    );
    if (spoken && uid.isNotEmpty) {
      await markWelcomed(uid);
    }
    return spoken;
  }
}
