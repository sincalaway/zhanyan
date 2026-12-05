/// 对话消息模型（与 OpenAI Chat Completions 的 messages 一致）。
library;

enum ChatRole { system, user, assistant }

class ChatMessage {
  const ChatMessage({required this.role, required this.content, this.createdAt});

  const ChatMessage.system(this.content)
      : role = ChatRole.system,
        createdAt = null;
  const ChatMessage.user(this.content)
      : role = ChatRole.user,
        createdAt = null;
  const ChatMessage.assistant(this.content)
      : role = ChatRole.assistant,
        createdAt = null;

  final ChatRole role;
  final String content;
  final DateTime? createdAt;

  ChatMessage copyWith({String? content}) => ChatMessage(role: role, content: content ?? this.content, createdAt: createdAt);

  Map<String, dynamic> toOpenAI() => {'role': role.name, 'content': content};

  Map<String, dynamic> toJson() => {'role': role.name, 'content': content, 'at': createdAt?.toIso8601String()};
  factory ChatMessage.fromJson(Map<dynamic, dynamic> j) => ChatMessage(
        role: ChatRole.values.firstWhere((r) => r.name == j['role'], orElse: () => ChatRole.user),
        content: '${j['content'] ?? ''}',
        createdAt: j['at'] == null ? null : DateTime.tryParse('${j['at']}'),
      );
}
