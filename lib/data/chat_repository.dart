import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// A chat message as stored in public.messages. A typed view over the row, so
/// screens can move from raw maps to fields one step at a time.
class ChatMessage {
  const ChatMessage(this.row);
  final Map<String, dynamic> row;

  String get id => row['id'] as String;
  String get senderId => row['sender_id'] as String;
  String get body => row['body'] as String? ?? '';
  DateTime? get createdAt => DateTime.tryParse('${row['created_at'] ?? ''}');
  String? get replyToId => row['reply_to_id'] as String?;
  String? get imagePath => row['image_path'] as String?;
  List<Map<String, dynamic>> get reactions => [
    for (final r in row['message_reactions'] as List? ?? const []) Map<String, dynamic>.from(r as Map),
  ];
}

/// An appointment proposed inside a conversation (public.appointments).
class Appointment {
  const Appointment(this.row);
  final Map<String, dynamic> row;

  String get id => row['id'] as String;
  String get status => row['status'] as String? ?? 'proposed';
  String? get proposerId => row['proposer_id'] as String?;
  DateTime? get meetAt => DateTime.tryParse('${row['meet_at'] ?? ''}');
  DateTime? get completedAt => DateTime.tryParse('${row['completed_at'] ?? ''}');

  /// Chat closes 24 hours after a completed handover.
  bool endedBefore(DateTime now) {
    final ended = completedAt;
    return ended != null && !ended.add(const Duration(hours: 24)).isAfter(now);
  }
}

/// Every database and storage call the chat screen makes. Screens call this
/// class instead of building Supabase queries themselves.
class ChatRepository {
  ChatRepository(this._client);
  final SupabaseClient _client;

  static const attachmentsBucket = 'chat-attachments';
  static const fullFields =
      'id,sender_id,body,created_at,reply_to_id,image_path,message_reactions(emoji,user_id)';
  static const basicFields = 'id,sender_id,body,created_at';

  Future<String?> profileName(String userId) async {
    final profile = await _client.from('profiles').select('name').eq('id', userId).maybeSingle();
    return (profile?['name'] as String?)?.trim();
  }

  /// Newest messages first, at most [limit].
  Future<List<Map<String, dynamic>>> messages(String thread, {bool full = true, int limit = 100}) =>
      _client.from('messages').select(full ? fullFields : basicFields)
          .eq('conversation_id', thread)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .limit(limit);

  Future<List<Map<String, dynamic>>> quotedMessages(String thread, List<String> ids) =>
      _client.from('messages').select('id,sender_id,body,image_path')
          .eq('conversation_id', thread).inFilter('id', ids);

  Future<Map<String, dynamic>> insertMessage(Map<String, dynamic> row) =>
      _client.from('messages').insert(row).select().single();

  Future<Map<String, dynamic>?> messageById(String thread, String id) =>
      _client.from('messages').select().eq('conversation_id', thread).eq('id', id).maybeSingle();

  Future<List<Map<String, dynamic>>> appointments(String thread) =>
      _client.from('appointments').select()
          .eq('conversation_id', thread).order('created_at', ascending: false);

  Future<bool> chatLocked(String thread) async =>
      await _client.rpc('conversation_chat_locked', params: {'target': thread}) == true;

  Future<Map<String, dynamic>?> reopenRequest(String thread) =>
      _client.from('chat_reopen_requests').select('approved,decided_at')
          .eq('conversation_id', thread).maybeSingle();

  Future<void> requestReopen(String thread, String explanation) =>
      _client.rpc('request_chat_reopen', params: {'target': thread, 'explanation': explanation});

  Future<void> proposeMeeting(String thread, String place, DateTime at) =>
      _client.rpc('propose_meeting', params: {
        'thread': thread, 'location': place,
        'meeting_time': at.toUtc().toIso8601String(),
      });

  Future<void> respondMeeting(String meeting, String action) =>
      _client.rpc('respond_meeting', params: {'meeting': meeting, 'action': action});

  Future<void> setReaction(String message, String user, String? emoji) async {
    final table = _client.from('message_reactions');
    if (emoji == null) {
      await table.delete().eq('message_id', message).eq('user_id', user);
    } else {
      await table.upsert({'message_id': message, 'user_id': user, 'emoji': emoji},
          onConflict: 'message_id,user_id');
    }
  }

  Future<void> reportMessage({required String reporter, required Object? listing,
      required String message, required String reason}) =>
      _client.from('reports').insert({
        'reporter_id': reporter, 'listing_id': listing,
        'message_id': message, 'reason': reason,
      });

  Future<void> uploadAttachment(String path, Uint8List bytes, FileOptions options) =>
      _client.storage.from(attachmentsBucket).uploadBinary(path, bytes, fileOptions: options);

  Future<void> removeAttachment(String path) => _client.storage.from(attachmentsBucket).remove([path]);

  Future<Uint8List> downloadAttachment(String path) => _client.storage.from(attachmentsBucket).download(path);
}
