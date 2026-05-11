import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final supabase = Supabase.instance.client;

String newId() {
  final r = Random();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(16, (_) => chars[r.nextInt(chars.length)]).join();
}

class UserSession {
  static final UserSession instance = UserSession._create();

  final String id;
  final String username;

  UserSession._(this.id, this.username);

  factory UserSession._create() {
    const adjectives = ['Swift', 'Brave', 'Clever', 'Bold', 'Calm', 'Bright', 'Wild', 'Cool', 'Sharp', 'Quiet'];
    const animals = ['Fox', 'Eagle', 'Wolf', 'Bear', 'Hawk', 'Lynx', 'Deer', 'Crow', 'Otter', 'Raven'];
    final r = Random();
    final name =
        '${adjectives[r.nextInt(adjectives.length)]}${animals[r.nextInt(animals.length)]}';
    return UserSession._(newId(), name);
  }
}

class ChatMessage {
  final String id;
  final String content;
  final String username;
  final String userId;
  final DateTime time;

  const ChatMessage({
    required this.id,
    required this.content,
    required this.username,
    required this.userId,
    required this.time,
  });
}

class OnlineUser {
  final String id;
  final String username;

  const OnlineUser({required this.id, required this.username});
}

/// Subscribes to this user's personal inbox channel at app start so DMs
/// are buffered in memory even before the DM chat page is opened.
/// Sending uses an unsubscribed channel → falls back to the REST broadcast
/// API automatically (no subscription needed on the sender side).
class InboxService extends ChangeNotifier {
  static final InboxService instance = InboxService._init();

  final _session = UserSession.instance;
  late final RealtimeChannel _myChannel;

  // DM threads keyed by the OTHER user's ID
  final _threads = <String, List<ChatMessage>>{};
  // IDs of users who sent messages not yet seen in DmChatPage
  final _unreadSenders = <String>{};

  InboxService._init() {
    _myChannel = supabase.channel('inbox:${_session.id}');
    _myChannel
        .onBroadcast(
          event: 'dm',
          callback: (payload) {
            // REST broadcast (unsubscribed sender) wraps our data one level
            // deeper under a 'payload' key; WebSocket broadcast keeps it flat.
            final data = payload['payload'] is Map<String, dynamic>
                ? payload['payload'] as Map<String, dynamic>
                : payload;
            final msg = ChatMessage(
              id: data['id'] as String,
              content: data['content'] as String,
              username: data['username'] as String,
              userId: data['user_id'] as String,
              time: DateTime.parse(data['time'] as String),
            );
            _threads.putIfAbsent(msg.userId, () => []).add(msg);
            _unreadSenders.add(msg.userId);
            notifyListeners();
          },
        )
        .subscribe();
  }

  /// All messages exchanged with [userId] this session.
  List<ChatMessage> thread(String userId) =>
      List.unmodifiable(_threads[userId] ?? []);

  /// Number of distinct senders with unread messages.
  int get unreadCount => _unreadSenders.length;

  Set<String> get unreadSenders => Set.unmodifiable(_unreadSenders);

  bool hasUnread(String userId) => _unreadSenders.contains(userId);

  /// Call when the DM chat with [userId] is opened.
  void markRead(String userId) {
    if (_unreadSenders.remove(userId)) notifyListeners();
  }

  /// Send a DM to [targetId]. Stores it locally and broadcasts via REST.
  Future<void> sendTo(String targetId, String content) async {
    final msg = ChatMessage(
      id: newId(),
      content: content,
      username: _session.username,
      userId: _session.id,
      time: DateTime.now(),
    );
    _threads.putIfAbsent(targetId, () => []).add(msg);
    notifyListeners();

    final payload = {
      'id': msg.id,
      'content': msg.content,
      'username': msg.username,
      'user_id': msg.userId,
      'time': msg.time.toIso8601String(),
    };
    // Unsubscribed channel → sendBroadcastMessage falls back to REST API
    await supabase
        .channel('inbox:$targetId')
        .sendBroadcastMessage(event: 'dm', payload: payload);
  }

  void cleanup() => supabase.removeChannel(_myChannel);
}
