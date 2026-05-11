import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_state.dart';
import 'chat_widgets.dart';
import 'dm_chat_page.dart';

class GlobalChatPage extends StatefulWidget {
  const GlobalChatPage({super.key});

  @override
  State<GlobalChatPage> createState() => _GlobalChatPageState();
}

class _GlobalChatPageState extends State<GlobalChatPage> {
  late final RealtimeChannel _lobbyChannel;
  late final RealtimeChannel _chatChannel;

  final _messages = <ChatMessage>[];
  final _onlineUsers = <String, OnlineUser>{};
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  final _session = UserSession.instance;
  final _inbox = InboxService.instance;

  @override
  void initState() {
    super.initState();
    _inbox.addListener(_onInboxChange);
    _setupPresence();
    _setupChat();
  }

  void _onInboxChange() {
    if (mounted) setState(() {});
  }

  void _setupPresence() {
    _lobbyChannel = supabase.channel('lobby');
    _lobbyChannel
        .onPresenceSync((_) => _syncUsers())
        .subscribe((status, _) async {
      if (status == RealtimeSubscribeStatus.subscribed) {
        await _lobbyChannel.track({
          'user_id': _session.id,
          'username': _session.username,
        });
      }
    });
  }

  void _syncUsers() {
    final state = _lobbyChannel.presenceState();
    final users = <String, OnlineUser>{};
    for (final entry in state) {
      for (final presence in entry.presences) {
        final data = presence.payload;
        final id = data['user_id'] as String?;
        final username = data['username'] as String?;
        if (id != null && username != null) {
          users[id] = OnlineUser(id: id, username: username);
        }
      }
    }
    if (mounted) setState(() => _onlineUsers..clear()..addAll(users));
  }

  void _setupChat() {
    _chatChannel = supabase.channel('room:global');
    _chatChannel
        .onBroadcast(
          event: 'message',
          callback: (payload) {
            if (payload['user_id'] == _session.id) return;
            _addMessage(payload);
          },
        )
        .subscribe();
  }

  void _addMessage(Map<String, dynamic> payload) {
    final msg = ChatMessage(
      id: payload['id'] as String,
      content: payload['content'] as String,
      username: payload['username'] as String,
      userId: payload['user_id'] as String,
      time: DateTime.parse(payload['time'] as String),
    );
    if (mounted) setState(() => _messages.add(msg));
    _scrollToBottom();
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    final payload = {
      'id': newId(),
      'content': text,
      'username': _session.username,
      'user_id': _session.id,
      'time': DateTime.now().toIso8601String(),
    };
    _addMessage(payload);
    await _chatChannel.sendBroadcastMessage(event: 'message', payload: payload);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openDm(OnlineUser user) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DmChatPage(otherUser: user)),
    );
  }

  @override
  void dispose() {
    _inbox.removeListener(_onInboxChange);
    supabase.removeChannel(_lobbyChannel);
    supabase.removeChannel(_chatChannel);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final otherUsers =
        _onlineUsers.values.where((u) => u.id != _session.id).toList();
    final unreadCount = _inbox.unreadCount;

    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Global Chat',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text('${_onlineUsers.length} online',
                style: const TextStyle(fontSize: 11)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Online users',
            icon: Badge(
              label: Text('$unreadCount'),
              isLabelVisible: unreadCount > 0,
              child: const Icon(Icons.people),
            ),
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
          ),
        ],
      ),
      endDrawer: _buildUserDrawer(colorScheme, otherUsers),
      body: Column(
        children: [
          ColoredBox(
            color: colorScheme.primaryContainer.withValues(alpha: 0.35),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(
                  'Chatting as: ${_session.username}',
                  style: TextStyle(
                      fontSize: 12, color: colorScheme.onPrimaryContainer),
                ),
              ),
            ),
          ),
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chat_bubble_outline,
                            size: 64, color: colorScheme.outlineVariant),
                        const SizedBox(height: 12),
                        Text('No messages yet',
                            style: TextStyle(color: colorScheme.outline)),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      return MessageBubble(
                        content: msg.content,
                        username: msg.username,
                        time: msg.time,
                        isMe: msg.userId == _session.id,
                      );
                    },
                  ),
          ),
          InputBar(controller: _controller, onSend: _sendMessage),
        ],
      ),
    );
  }

  Widget _buildUserDrawer(ColorScheme colorScheme, List<OnlineUser> otherUsers) {
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Online Users',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            const Divider(height: 1),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: colorScheme.primaryContainer,
                child: Text(_session.username[0],
                    style:
                        TextStyle(color: colorScheme.onPrimaryContainer)),
              ),
              title: Text(_session.username),
              subtitle: const Text('You'),
            ),
            const Divider(height: 1),
            if (otherUsers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Text(
                  'Others — tap to DM',
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(color: colorScheme.outline),
                ),
              ),
            Expanded(
              child: otherUsers.isEmpty
                  ? Center(
                      child: Text('No other users online',
                          style: TextStyle(color: colorScheme.outline)),
                    )
                  : ListView.builder(
                      itemCount: otherUsers.length,
                      itemBuilder: (context, i) {
                        final user = otherUsers[i];
                        final hasUnread = _inbox.hasUnread(user.id);
                        return ListTile(
                          leading: Badge(
                            isLabelVisible: hasUnread,
                            child: CircleAvatar(
                              backgroundColor: colorScheme.secondaryContainer,
                              child: Text(user.username[0],
                                  style: TextStyle(
                                      color:
                                          colorScheme.onSecondaryContainer)),
                            ),
                          ),
                          title: Text(
                            user.username,
                            style: TextStyle(
                              fontWeight: hasUnread
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          subtitle: hasUnread
                              ? Text('New message',
                                  style: TextStyle(
                                      color: colorScheme.primary,
                                      fontSize: 12))
                              : null,
                          trailing: const Icon(Icons.chat_bubble_outline,
                              size: 18),
                          onTap: () => _openDm(user),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
