import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ai_assistant_models.dart';

final aiAssistantServiceProvider = Provider<AiAssistantService>((ref) {
  return AiAssistantService();
});

class AiAssistantService {
  final FirebaseFunctions? _injectedFunctions;

  AiAssistantService({FirebaseFunctions? functions})
      : _injectedFunctions = functions;

  FirebaseFunctions get _functions =>
      _injectedFunctions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _normalizeValue(v)));
    }
    return <String, dynamic>{};
  }

  dynamic _normalizeValue(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _normalizeValue(v)));
    }
    if (value is List) {
      return value.map(_normalizeValue).toList();
    }
    return value;
  }

  Future<({AiAssistantMessage userMessage, AiAssistantMessage assistantMessage})>
      sendMessage({
    required String message,
    String? quickActionId,
  }) async {
    final callable = _functions.httpsCallable('sendAiAssistantMessage');
    final result = await callable.call(<String, dynamic>{
      'message': message,
      if (quickActionId != null && quickActionId.isNotEmpty)
        'quickActionId': quickActionId,
      'platform': 'Candidate App',
    });

    final data = _asMap(result.data);
    final userMsg = AiAssistantMessage.fromMap(_asMap(data['userMessage']));
    final assistantMsg = AiAssistantMessage.fromMap(
      _asMap(data['assistantMessage']),
    );
    return (userMessage: userMsg, assistantMessage: assistantMsg);
  }

  Future<List<AiAssistantMessage>> fetchHistory({int limit = 30}) async {
    final callable = _functions.httpsCallable('getAiAssistantHistory');
    final result = await callable.call(<String, dynamic>{'limit': limit});
    final data = _asMap(result.data);
    final rawList = data['messages'] is List ? data['messages'] as List : const [];
    return rawList
        .whereType<Map>()
        .map((m) => AiAssistantMessage.fromMap(_asMap(m)))
        .toList();
  }

  Future<void> clearHistory() async {
    final callable = _functions.httpsCallable('clearAiAssistantHistory');
    await callable.call(<String, dynamic>{});
  }

  Future<SupportTicketModel> createSupportTicket({
    required String category,
    String? subject,
    required String description,
    String? conversationSummary,
  }) async {
    final resolvedKey = resolveIssueCategoryKey(category) ?? 'other';
    final issueLabel = kSupportTicketCategories[resolvedKey] ?? category;
    final callable = _functions.httpsCallable('createSupportTicket');
    final result = await callable.call(<String, dynamic>{
      'category': resolvedKey,
      'issueCategory': issueLabel,
      'subject': (subject != null && subject.trim().isNotEmpty)
          ? subject.trim()
          : issueLabel,
      'description': description,
      if (conversationSummary != null && conversationSummary.isNotEmpty)
        'conversationSummary': conversationSummary,
      'platform': 'Candidate App',
    });
    final data = _asMap(result.data);
    return SupportTicketModel.fromMap(_asMap(data['ticket']));
  }

  Future<List<SupportTicketModel>> fetchMySupportTickets() async {
    final callable = _functions.httpsCallable('getMySupportTickets');
    final result = await callable.call(<String, dynamic>{});
    final data = _asMap(result.data);
    final rawList = data['tickets'] is List ? data['tickets'] as List : const [];
    return rawList
        .whereType<Map>()
        .map((m) => SupportTicketModel.fromMap(_asMap(m)))
        .toList();
  }
}
