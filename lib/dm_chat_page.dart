import 'package:flutter/material.dart';
import 'app_state.dart';
import 'chat_widgets.dart';

class DmChatPage extends StatefulWidget {
  final OnlineUser otherUser;

  const DmChatPage({super.key, required this.otherUser});

  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _session = UserSession.instance;
  final _inbox = InboxService.instance;

  @override
  void initState() {
    super.initState();
    _inbox.addListener(_onInboxUpdate);
    // Mark existing messages as read immediately on open
    _inbox.markRead(widget.otherUser.id);
    _scrollToBottom();
  }

  void _onInboxUpdate() {
    if (!mounted) return;
    setState(() {});
    // Keep marking read as new messages arrive while the page is open
    _inbox.markRead(widget.otherUser.id);
    _scrollToBottom();
  }

  @override
  void dispose() {
    _inbox.removeListener(_onInboxUpdate);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    await _inbox.sendTo(widget.otherUser.id, text);
    _scrollToBottom();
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final messages = _inbox.thread(widget.otherUser.id);
    final other = widget.otherUser;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: colorScheme.primaryContainer,
              child: Text(other.username[0],
                  style: TextStyle(
                      color: colorScheme.onPrimaryContainer, fontSize: 14)),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(other.username,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const Text('Private message', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_outline,
                            size: 48, color: colorScheme.outlineVariant),
                        const SizedBox(height: 12),
                        Text('Private chat with ${other.username}',
                            style: TextStyle(color: colorScheme.outline)),
                        const SizedBox(height: 4),
                        Text('Messages disappear when you leave the app',
                            style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.outlineVariant)),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 16),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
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
}
