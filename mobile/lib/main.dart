import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_markdown/flutter_markdown.dart';

const bg = Color(0xFF080914);
const panel = Color(0xFF111426);
const purple = Color(0xFF9B72FF);
const blue = Color(0xFF55B9FF);
const muted = Color(0xFF9298B2);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AfghanAI());
}

class AfghanAI extends StatelessWidget {
  const AfghanAI({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AFGHAN AI',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: purple,
          surface: panel,
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const ChatPage(),
    );
  }
}

class ChatMessage {
  String role;
  String text;
  bool saved;
  int time;

  ChatMessage(this.role, this.text, {this.saved = false, int? time})
      : time = time ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
    'saved': saved,
    'time': time,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    j['role'] ?? 'user',
    j['text'] ?? '',
    saved: j['saved'] == true,
    time: j['time'],
  );
}

class ChatSession {
  String id;
  String title;
  int updated;
  List<ChatMessage> messages;

  ChatSession({
    required this.id,
    required this.title,
    required this.updated,
    List<ChatMessage>? messages,
  }) : messages = messages ?? [];

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'updated': updated,
    'messages': messages.map((m) => m.toJson()).toList(),
  };

  factory ChatSession.fromJson(Map<String, dynamic> j) => ChatSession(
    id: j['id'],
    title: j['title'] ?? 'گفتگوی جدید',
    updated: j['updated'] ?? 0,
    messages: (j['messages'] as List? ?? [])
        .map((m) => ChatMessage.fromJson(m))
        .toList(),
  );
}

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final controller = TextEditingController();
  final scroll = ScrollController();
  final picker = ImagePicker();
  final speech = stt.SpeechToText();

  List<ChatSession> sessions = [];
  String currentId = '';
  String apiKey = '';
  String model = 'openrouter/free';

  XFile? selectedImage;
  bool loading = false;
  bool listening = false;
  bool ready = false;
  bool stopRequested = false;
  http.Client? activeClient;

  ChatSession? get current {
    for (final s in sessions) {
      if (s.id == currentId) return s;
    }
    return null;
  }

  List<ChatMessage> get messages => current?.messages ?? [];

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    final p = await SharedPreferences.getInstance();
    apiKey = p.getString('api_key') ?? '';
    model = p.getString('model') ?? 'openrouter/free';

    final raw = p.getString('chat_sessions');
    if (raw != null) {
      try {
        sessions = (jsonDecode(raw) as List)
            .map((e) => ChatSession.fromJson(e))
            .toList();
      } catch (_) {}
    }

    // انتقال تاریخچه نسخه قدیمی بدون پاک‌کردن پیام‌ها
    if (sessions.isEmpty) {
      final old = p.getString('messages');
      if (old != null) {
        try {
          final oldMessages = (jsonDecode(old) as List)
              .map((e) => ChatMessage.fromJson(e))
              .toList();
          if (oldMessages.isNotEmpty) {
            sessions.add(ChatSession(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              title: 'گفتگوی قبلی',
              updated: DateTime.now().millisecondsSinceEpoch,
              messages: oldMessages,
            ));
          }
        } catch (_) {}
      }
    }

    if (sessions.isEmpty) createSession(save: false);
    currentId = sessions.first.id;
    sessions.sort((a, b) => b.updated.compareTo(a.updated));

    if (mounted) {
      setState(() => ready = true);
      await saveData();
    }
  }

  Future<void> saveData() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      'chat_sessions',
      jsonEncode(sessions.map((s) => s.toJson()).toList()),
    );
  }

  void createSession({bool save = true}) {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final s = ChatSession(
      id: id,
      title: 'گفتگوی جدید',
      updated: DateTime.now().millisecondsSinceEpoch,
    );
    sessions.insert(0, s);
    currentId = id;
    selectedImage = null;
    if (mounted) setState(() {});
    if (save) saveData();
  }

  void selectSession(ChatSession s) {
    setState(() {
      currentId = s.id;
      selectedImage = null;
    });
    Navigator.pop(context);
    scrollToBottom();
  }

  void touchSession() {
    final s = current;
    if (s == null) return;
    s.updated = DateTime.now().millisecondsSinceEpoch;
    sessions.sort((a, b) => b.updated.compareTo(a.updated));
  }

  Future<void> renameSession(ChatSession s) async {
    final c = TextEditingController(text: s.title);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: const Text('تغییر نام گفتگو'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'نام گفتگو'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('لغو'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    if (value != null && value.isNotEmpty) {
      setState(() => s.title = value);
      await saveData();
    }
  }

  Future<void> deleteSession(ChatSession s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panel,
        title: const Text('حذف گفتگو؟'),
        content: const Text('این گفتگو و پیام‌های آن حذف می‌شوند.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لغو'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    setState(() {
      sessions.removeWhere((x) => x.id == s.id);
      if (sessions.isEmpty) {
        createSession(save: false);
      } else if (currentId == s.id) {
        currentId = sessions.first.id;
      }
    });
    await saveData();
  }

  Future<void> settings() async {
    final keyController = TextEditingController();
    final modelController = TextEditingController(text: model);
    bool changingKey = apiKey.isEmpty;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          backgroundColor: panel,
          title: const Text('تنظیمات AFGHAN AI'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFF192B29),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user, color: Colors.greenAccent),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          apiKey.isEmpty
                              ? 'کلید API ثبت نشده است'
                              : 'کلید API ذخیره شده و مخفی است',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (changingKey) ...[
                  TextField(
                    controller: keyController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'کلید جدید OpenRouter',
                      hintText: 'کلید را وارد کن',
                    ),
                  ),
                ] else ...[
                  OutlinedButton.icon(
                    onPressed: () => refresh(() => changingKey = true),
                    icon: const Icon(Icons.key),
                    label: const Text('تغییر کلید API'),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: modelController,
                  decoration: const InputDecoration(
                    labelText: 'مدل هوش مصنوعی',
                    hintText: 'openrouter/free',
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'کلید در صفحه برنامه نمایش داده نمی‌شود. برای امنیت بیشتر نسخه عمومی به سرور واسط نیاز دارد.',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('بستن'),
            ),
            FilledButton(
              onPressed: () async {
                final newKey = keyController.text.trim();
                if (changingKey && newKey.isEmpty && apiKey.isEmpty) {
                  return;
                }
                final p = await SharedPreferences.getInstance();
                if (changingKey && newKey.isNotEmpty) {
                  apiKey = newKey;
                  await p.setString('api_key', apiKey);
                }
                model = modelController.text.trim().isEmpty
                    ? 'openrouter/free'
                    : modelController.text.trim();
                await p.setString('model', model);
                if (mounted) setState(() {});
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );
  }

  void showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF28263B),
      ),
    );
  }

  Future<void> chooseImage() async {
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
      maxWidth: 1600,
    );
    if (image != null && mounted) {
      setState(() => selectedImage = image);
    }
  }

  Future<void> voiceInput() async {
    if (listening) {
      await speech.stop();
      if (mounted) setState(() => listening = false);
      return;
    }
    final available = await speech.initialize();
    if (!available) {
      showError('تشخیص صدا در این دستگاه فعال نیست.');
      return;
    }
    setState(() => listening = true);
    await speech.listen(
      localeId: 'fa-IR',
      onResult: (r) {
        if (!mounted) return;
        setState(() {
          controller.text = r.recognizedWords;
          controller.selection = TextSelection.collapsed(
            offset: controller.text.length,
          );
        });
      },
    );
  }

  Future<void> sendMessage() async {
    final text = controller.text.trim();
    final image = selectedImage;
    if ((text.isEmpty && image == null) || loading) return;

    if (apiKey.isEmpty) {
      showError('ابتدا کلید API را در تنظیمات وارد کن.');
      await settings();
      return;
    }

    if (current == null) createSession(save: false);

    controller.clear();
    final s = current!;
    final userText = text.isEmpty ? 'این تصویر را بررسی کن.' : text;

    setState(() {
      s.messages.add(ChatMessage('user', userText));
      s.messages.add(ChatMessage('assistant', ''));
      selectedImage = null;
      loading = true;
      stopRequested = false;
    });

    if (s.messages.where((m) => m.role == 'user').length == 1) {
      s.title = userText.length > 34
          ? '${userText.substring(0, 34)}...'
          : userText;
    }
    touchSession();
    await saveData();
    scrollToBottom();

    final answerIndex = s.messages.length - 1;
    final client = http.Client();
    activeClient = client;

    try {
      final history = s.messages
          .where((m) => m.text.isNotEmpty && m.role != 'system')
          .toList();
      final recent = history.length > 21
          ? history.sublist(history.length - 21)
          : history;

      final input = <Map<String, dynamic>>[];
      for (int i = 0; i < recent.length; i++) {
        final m = recent[i];
        if (i == recent.length - 1 && image != null) {
          final bytes = await image.readAsBytes();
          final ext = image.name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
          input.add({
            'role': 'user',
            'content': [
              {'type': 'text', 'text': m.text},
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/$ext;base64,${base64Encode(bytes)}'
                }
              }
            ]
          });
        } else {
          input.add({'role': m.role, 'content': m.text});
        }
      }

      final request = http.Request(
        'POST',
        Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
      );
      request.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
        'HTTP-Referer': 'https://afghan-ai.app',
        'X-Title': 'AFGHAN AI',
      });
      request.body = jsonEncode({
        'model': model,
        'stream': true,
        'messages': [
          {
            'role': 'system',
            'content': 'You are AFGHAN AI. Answer accurately and helpfully in the language used by the user. Support Dari, Persian, Pashto and English. Format answers clearly.',
          },
          ...input,
        ],
      });

      final response = await client.send(request).timeout(
        const Duration(seconds: 120),
      );

      if (response.statusCode != 200) {
        final errorBody = await response.stream.bytesToString();
        String message = 'خطای ارتباط با API (${response.statusCode})';
        try {
          message = jsonDecode(errorBody)['error']?['message'] ?? message;
        } catch (_) {}
        throw Exception(message);
      }

      await for (final line in response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (stopRequested) break;
        if (!line.startsWith('data:')) continue;
        final raw = line.substring(5).trim();
        if (raw == '[DONE]') break;
        if (raw.isEmpty) continue;

        try {
          final event = jsonDecode(raw);
          final choices = event['choices'];
          if (choices is! List || choices.isEmpty) continue;
          final delta = choices[0]['delta'];
          final piece = delta?['content'];

          String addition = '';
          if (piece is String) {
            addition = piece;
          } else if (piece is List) {
            for (final part in piece) {
              if (part is Map && part['type'] == 'text') {
                addition += part['text']?.toString() ?? '';
              }
            }
          }

          if (addition.isNotEmpty && mounted) {
            setState(() {
              s.messages[answerIndex].text += addition;
            });
            scrollToBottom();
          }
        } catch (_) {}
      }

      if (s.messages[answerIndex].text.trim().isEmpty &&
          !stopRequested) {
        s.messages[answerIndex].text = 'پاسخی دریافت نشد. دوباره تلاش کن.';
      }
    } catch (e) {
      if (!stopRequested && mounted) {
        s.messages[answerIndex].text =
            'خطا در دریافت پاسخ:\n${e.toString()}';
      }
    } finally {
      client.close();
      activeClient = null;
      if (mounted) {
        setState(() => loading = false);
        touchSession();
        await saveData();
        scrollToBottom();
      }
    }
  }

  void stopResponse() {
    stopRequested = true;
    activeClient?.close();
    if (mounted) setState(() => loading = false);
    saveData();
  }

  void scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> toggleSaved(ChatMessage m) async {
    setState(() => m.saved = !m.saved);
    await saveData();
    showError(m.saved ? 'پیام ذخیره شد.' : 'از ذخیره‌ها حذف شد.');
  }

  void showSaved() {
    final saved = <ChatMessage>[];
    for (final s in sessions) {
      saved.addAll(s.messages.where((m) => m.saved));
    }
    showModalBottomSheet(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .7,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(18),
                child: Row(
                  children: [
                    Icon(Icons.bookmark, color: purple),
                    SizedBox(width: 10),
                    Text('پیام‌های ذخیره‌شده',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              Expanded(
                child: saved.isEmpty
                    ? const Center(
                        child: Text('هنوز پیامی ذخیره نکرده‌ای.',
                            style: TextStyle(color: muted)),
                      )
                    : ListView.builder(
                        itemCount: saved.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text(saved[i].text,
                              maxLines: 4, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(
                            icon: const Icon(Icons.bookmark_remove, color: purple),
                            onPressed: () {
                              toggleSaved(saved[i]);
                              Navigator.pop(ctx);
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void openHistory() {
    showModalBottomSheet(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .82,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('گفتگوهای شما',
                          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() => createSession());
                      },
                      icon: const Icon(Icons.add_circle, color: purple),
                      tooltip: 'گفتگوی جدید',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: sessions.length,
                  itemBuilder: (_, i) {
                    final s = sessions[i];
                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF29213F),
                        child: Icon(Icons.chat_bubble_outline, color: purple),
                      ),
                      title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${s.messages.length} پیام',
                          style: const TextStyle(color: muted, fontSize: 11)),
                      onTap: () => selectSession(s),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'rename') renameSession(s);
                          if (v == 'delete') deleteSession(s);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                          PopupMenuItem(value: 'delete', child: Text('حذف گفتگو')),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: purple)),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: bg,
          elevation: 0,
          titleSpacing: 4,
          title: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  gradient: const LinearGradient(colors: [purple, blue]),
                ),
                child: const Icon(Icons.auto_awesome, color: Colors.white),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AFGHAN AI',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1)),
                  Text('YOUR INTELLIGENT ASSISTANT',
                      style: TextStyle(fontSize: 8, color: muted, letterSpacing: 1)),
                ],
              ),
            ],
          ),
          actions: [
            IconButton(
              onPressed: openHistory,
              icon: const Icon(Icons.history_rounded),
              tooltip: 'گفتگوها',
            ),
            IconButton(
              onPressed: showSaved,
              icon: const Icon(Icons.bookmark_border_rounded),
              tooltip: 'پیام‌های ذخیره‌شده',
            ),
            IconButton(
              onPressed: settings,
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'تنظیمات',
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: messages.isEmpty
                  ? welcomeScreen()
                  : ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
                      itemCount: messages.length,
                      itemBuilder: (_, i) => messageBubble(messages[i]),
                    ),
            ),
            if (selectedImage != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.image, color: purple),
                    const SizedBox(width: 9),
                    Expanded(child: Text(selectedImage!.name)),
                    IconButton(
                      onPressed: () => setState(() => selectedImage = null),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            composer(),
          ],
        ),
      ),
    );
  }

  Widget messageBubble(ChatMessage m) {
    final user = m.role == 'user';
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * .88,
        ),
        margin: const EdgeInsets.symmetric(vertical: 7),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 5),
        decoration: BoxDecoration(
          gradient: user
              ? const LinearGradient(
                  colors: [Color(0xFF30244D), Color(0xFF211E38)],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                )
              : null,
          color: user ? null : panel,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(19),
            topRight: const Radius.circular(19),
            bottomLeft: Radius.circular(user ? 5 : 19),
            bottomRight: Radius.circular(user ? 19 : 5),
          ),
          border: Border.all(
            color: user ? purple.withValues(alpha: .25) : Colors.white10,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!user)
              const Row(
                children: [
                  Icon(Icons.auto_awesome, color: purple, size: 16),
                  SizedBox(width: 7),
                  Text('AFGHAN AI',
                      style: TextStyle(color: purple, fontSize: 11, fontWeight: FontWeight.bold)),
                ],
              ),
            if (!user) const SizedBox(height: 8),
            if (m.text.isEmpty && loading && !user)
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2, color: purple),
                  ),
                  SizedBox(width: 10),
                  Text('در حال فکر کردن...', style: TextStyle(color: muted, fontSize: 12)),
                ],
              )
            else if (user)
              SelectableText(m.text,
                  style: const TextStyle(fontSize: 14, height: 1.7, color: Colors.white))
            else
              MarkdownBody(
                data: m.text,
                selectable: true,
                styleSheet: MarkdownStyleSheet(
                  p: const TextStyle(color: Colors.white, height: 1.75, fontSize: 14),
                  code: const TextStyle(color: Color(0xFFD6B8FF)),
                  codeblockDecoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  blockquoteDecoration: const BoxDecoration(
                    border: Border(right: BorderSide(color: purple, width: 3)),
                  ),
                ),
              ),
            if (!user && m.text.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'کپی پاسخ',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: m.text));
                      showError('متن کپی شد.');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16, color: muted),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'ذخیره پیام',
                    onPressed: () => toggleSaved(m),
                    icon: Icon(
                      m.saved ? Icons.bookmark : Icons.bookmark_border,
                      size: 17,
                      color: m.saved ? purple : muted,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget welcomeScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 94,
              height: 94,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [purple, Color(0xFF5540B9), blue],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                ),
                boxShadow: [
                  BoxShadow(color: purple.withValues(alpha: .3), blurRadius: 40, spreadRadius: 3),
                ],
              ),
              child: const Icon(Icons.auto_awesome, size: 45, color: Colors.white),
            ),
            const SizedBox(height: 27),
            const Text(
              'سلام! خوش آمدی',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 9),
            const Text(
              'من AFGHAN AI هستم.\nچه کاری می‌توانم برایت انجام بدهم؟',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, height: 1.8, fontSize: 13),
            ),
            const SizedBox(height: 28),
            suggestionCard(Icons.code, 'برنامه‌نویسی', 'در نوشتن کد کمکت می‌کنم'),
            suggestionCard(Icons.translate, 'ترجمه متن', 'ترجمه به زبان‌های مختلف'),
            suggestionCard(Icons.lightbulb_outline, 'ایده‌پردازی', 'ایده‌های تازه پیدا کنیم'),
          ],
        ),
      ),
    );
  }

  Widget suggestionCard(IconData icon, String title, String subtitle) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: purple.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: purple),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        subtitle: Text(subtitle, style: const TextStyle(color: muted, fontSize: 11)),
        trailing: const Icon(Icons.arrow_back_ios_new, size: 14, color: muted),
        onTap: () {
          controller.text = title;
          sendMessage();
        },
      ),
    );
  }

  Widget composer() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: bg,
          border: Border(top: BorderSide(color: Colors.white.withValues(alpha: .07))),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: purple.withValues(alpha: .2)),
            boxShadow: [
              BoxShadow(color: purple.withValues(alpha: .07), blurRadius: 20),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                onPressed: chooseImage,
                icon: const Icon(Icons.add_photo_alternate_outlined, color: purple),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  style: const TextStyle(fontSize: 14),
                  decoration: const InputDecoration(
                    hintText: 'پیامت را بنویس...',
                    hintStyle: TextStyle(color: muted, fontSize: 13),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 13, horizontal: 5),
                  ),
                ),
              ),
              IconButton(
                onPressed: voiceInput,
                icon: Icon(
                  listening ? Icons.mic : Icons.mic_none_rounded,
                  color: listening ? Colors.redAccent : blue,
                ),
              ),
              const SizedBox(width: 3),
              Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [purple, blue]),
                ),
                child: IconButton(
                  onPressed: loading ? stopResponse : sendMessage,
                  icon: Icon(
                    loading ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                    color: Colors.white,
                  ),
                  tooltip: loading ? 'توقف پاسخ' : 'ارسال پیام',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    activeClient?.close();
    controller.dispose();
    scroll.dispose();
    speech.stop();
    super.dispose();
  }
}
