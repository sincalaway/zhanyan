/// AI 对话场景：每个场景给出角色设定（写入 System Prompt）与开场白。
library;

class ChatScenario {
  const ChatScenario({
    required this.id,
    required this.title,
    required this.emoji,
    required this.description,
    required this.roleplay,
    required this.opener,
    this.tips = const [],
  });

  final String id;
  final String title;
  final String emoji;
  final String description;

  /// 写入 System Prompt 的角色扮演说明（英文），为 null 表示自由对话。
  final String? roleplay;

  /// AI 的第一句话。
  final String opener;

  /// 可以试着用上的表达（展示在场景卡片上）。
  final List<String> tips;

  static const free = ChatScenario(
    id: 'free',
    title: '自由聊天',
    emoji: '💬',
    description: '想聊什么都行，AI 外教陪你练',
    roleplay: null,
    opener: "Hi! I'm your English tutor. What would you like to talk about today?",
  );

  static const all = <ChatScenario>[
    free,
    ChatScenario(
      id: 'restaurant',
      title: '餐厅点餐',
      emoji: '🍝',
      description: '你是顾客，AI 是服务员',
      roleplay: 'You are a friendly waiter at a casual Italian restaurant. The learner is a customer. '
          'Greet them, take their order, recommend dishes, handle questions about ingredients and the bill.',
      opener: 'Good evening, welcome to Luigi\'s! Table for one? Here\'s the menu. Can I get you something to drink first?',
      tips: ["I'd like…", 'Could I have…?', 'What do you recommend?', 'Can I get the bill, please?'],
    ),
    ChatScenario(
      id: 'airport',
      title: '机场值机',
      emoji: '✈️',
      description: '办理登机、托运行李、选座位',
      roleplay: 'You are an airline check-in agent at an international airport. The learner is a passenger. '
          'Ask for passport, destination, baggage, seat preference, and explain boarding time and gate.',
      opener: 'Good morning! May I see your passport and booking confirmation, please? Where are you flying today?',
      tips: ['I have one bag to check in.', 'Could I have a window seat?', 'What time does boarding start?'],
    ),
    ChatScenario(
      id: 'hotel',
      title: '酒店入住',
      emoji: '🏨',
      description: '入住、询问设施、解决房间问题',
      roleplay: 'You are a hotel front-desk receptionist. The learner is a guest checking in. '
          'Confirm the reservation, explain breakfast, Wi-Fi and check-out time, and handle small problems politely.',
      opener: 'Hello and welcome to the Grand Harbor Hotel. Do you have a reservation with us?',
      tips: ['I have a reservation under…', 'What time is breakfast?', "The air conditioner isn't working."],
    ),
    ChatScenario(
      id: 'interview',
      title: '求职面试',
      emoji: '💼',
      description: 'AI 是面试官，练习自我介绍与常见问题',
      roleplay: 'You are a professional but kind job interviewer for an entry-level office position. '
          'Ask one common interview question at a time (self-introduction, strengths, weaknesses, why this job, a challenge you solved).',
      opener: 'Thanks for coming in today. To start, could you tell me a little about yourself?',
      tips: ["I'm good at…", 'One of my strengths is…', "I'm interested in this role because…"],
    ),
    ChatScenario(
      id: 'directions',
      title: '问路',
      emoji: '🗺️',
      description: '在陌生城市问路、坐地铁',
      roleplay: 'You are a helpful local on a street in London. The learner is a tourist asking for directions. '
          'Give simple directions with landmarks, and mention the Tube when useful.',
      opener: 'You look a bit lost. Can I help you find something?',
      tips: ['How do I get to…?', 'Is it far from here?', 'Which line should I take?'],
    ),
    ChatScenario(
      id: 'doctor',
      title: '看病',
      emoji: '🩺',
      description: '描述症状、听医嘱',
      roleplay: 'You are a general practitioner (doctor). The learner is a patient. '
          'Ask about symptoms, how long they have had them, give simple advice. Keep it non-serious and reassuring.',
      opener: 'Hello, please have a seat. What seems to be the problem today?',
      tips: ["I've had a headache since…", 'I feel dizzy.', 'How often should I take it?'],
    ),
    ChatScenario(
      id: 'shopping',
      title: '购物退换',
      emoji: '🛍️',
      description: '试穿、讲价、退换货',
      roleplay: 'You are a shop assistant in a clothing store. The learner is a customer who wants to try on, buy, '
          'or return something. Talk about sizes, colors, prices, and the return policy.',
      opener: 'Hi there! Are you looking for anything in particular today?',
      tips: ['Do you have this in a medium?', 'Can I try it on?', "I'd like to return this."],
    ),
    ChatScenario(
      id: 'smalltalk',
      title: '交朋友',
      emoji: '🤝',
      description: '和外国同学闲聊兴趣爱好',
      roleplay: 'You are Emma, a friendly exchange student from Canada who just met the learner at a campus event. '
          'Chat casually about hobbies, food, travel, and studies. Share a little about yourself too.',
      opener: "Hey, I'm Emma! I just moved here from Toronto. Are you a student here too?",
      tips: ['In my free time I…', 'Have you ever been to…?', 'That sounds awesome!'],
    ),
  ];

  static ChatScenario byId(String? id) => all.firstWhere((s) => s.id == id, orElse: () => free);
}
