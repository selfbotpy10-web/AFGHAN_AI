import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_markdown/flutter_markdown.dart';

const purple = Color(0xFF9B72FF);
const bg = Color(0xFF090911);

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
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: purple,
          surface: const Color(0xFF171725),
        ),
      ),
      home: const ChatPage(),
    );
  }
}

class ChatMessage {
  String role;
  String text;

  ChatMessage(this.role, this.text);

  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) =>
      ChatMessage(json['role'], json['text']);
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

  List<ChatMessage> messages = [];
  XFile? selectedImage;

  bool loading = false;
  bool listening = false;

  String apiKey = '';
  String model = 'openrouter/free';

  @override
  void initState() {
    super.initState();
    loadSettings();
  }

  Future<void> loadSettings() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      apiKey = p.getString('api_key') ?? '';
      model = p.getString('model') ?? 'openrouter/free';

      final saved = p.getString('messages');
      if (saved != null) {
        try {
          messages = (jsonDecode(saved) as List)
              .map((e) => ChatMessage.fromJson(e))
              .toList();
        } catch (_) {}
      }
    });
  }

  Future<void> saveMessages() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      'messages',
      jsonEncode(messages.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> settings() async {
    final keyController = TextEditingController(text: apiKey);
    final modelController = TextEditingController(text: model);

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF191927),
        title: const Text('تنظیمات AFGHAN AI'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: keyController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'OpenRouter API Key',
                hintText: 'sk-...',
              ),
            ),
            const SizedBox(height: 15),
            TextField(
              controller: modelController,
              decoration: const InputDecoration(
                labelText: 'AI Model',
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'کلید فقط برای آزمایش روی همین دستگاه ذخیره می‌شود.',
              style: TextStyle(color: Colors.orange, fontSize: 11),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('لغو'),
          ),
          ElevatedButton(
            onPressed: () async {
              final p = await SharedPreferences.getInstance();
              await p.setString('api_key', keyController.text.trim());
              await p.setString('model', modelController.text.trim());
              setState(() {
                apiKey = keyController.text.trim();
                model = modelController.text.trim();
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
  }

  Future<void> chooseImage() async {
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 75,
      maxWidth: 1600,
    );

    if (image != null) {
      setState(() => selectedImage = image);
    }
  }

  Future<void> voiceInput() async {
    if (listening) {
      await speech.stop();
      setState(() => listening = false);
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
      onResult: (result) {
        setState(() {
          controller.text = result.recognizedWords;
          controller.selection = TextSelection.fromPosition(
            TextPosition(offset: controller.text.length),
          );
        });
      },
    );
  }

  void showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> sendMessage() async {
    final text = controller.text.trim();
    final image = selectedImage;

    if (text.isEmpty && image == null) return;

    if (apiKey.isEmpty) {
      showError('ابتدا API Key را از تنظیمات وارد کن.');
      await settings();
      return;
    }

    if (loading) return;

    controller.clear();
    setState(() {
      messages.add(ChatMessage('user', text.isEmpty ? 'این تصویر را بررسی کن.' : text));
      selectedImage = null;
      loading = true;
    });

    await saveMessages();

    try {
      final input = <Map<String, dynamic>>[];

      final previous = messages.length > 12
          ? messages.sublist(messages.length - 12)
          : messages;

      for (int i = 0; i < previous.length; i++) {
        final msg = previous[i];

        if (i == previous.length - 1 && image != null) {
          final bytes = await image.readAsBytes();
          final ext = image.name.toLowerCase().endsWith('.png')
              ? 'png'
              : 'jpeg';

          final data = base64Encode(bytes);

          input.add({
            'role': 'user',
            'content': [
              {'type': 'text', 'text': msg.text},
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/$ext;base64,$data'
                }
              }
            ]
          });
        } else {
          input.add({
            'role': msg.role,
            'content': msg.text,
          });
        }
      }

      final response = await http.post(
        Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $apiKey',
          'HTTP-Referer': 'https://afghan-ai.app',
          'X-Title': 'AFGHAN AI',
        },
        body: jsonEncode({
          'model': model,
          'messages': [
            {
              'role': 'system',
              'content':
                  'You are AFGHAN AI. Answer helpfully in the language used by the user. Support Dari, Persian, Pashto and English.',
            },
            ...input,
          ],
        }),
      ).timeout(const Duration(seconds: 120));

      final data = jsonDecode(response.body);

      if (response.statusCode != 200) {
        throw Exception(
          data['error']?['message'] ?? 'خطای ارتباط با API',
        );
      }

      String answer = '';
      final choices = data['choices'];

      if (choices is List && choices.isNotEmpty) {
        final content = choices[0]['message']?['content'];

        if (content is String) {
          answer = content;
        } else if (content is List) {
          for (final part in content) {
            if (part is Map && part['type'] == 'text') {
              answer += part['text']?.toString() ?? '';
            }
          }
        }
      }

      if (answer.trim().isEmpty) {
        answer = 'پاسخی دریافت نشد. دوباره تلاش کن.';
      }

      setState(() {
        messages.add(ChatMessage('assistant', answer));
      });

      await saveMessages();
    } catch (e) {
      showError('خطا: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() => loading = false);
        scrollToBottom();
      }
    }
  }

  void scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void newChat() {
    setState(() {
      messages.clear();
      selectedImage = null;
    });
    saveMessages();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: bg,
          title: const Row(
            children: [
              Icon(Icons.auto_awesome, color: purple),
              SizedBox(width: 9),
              Text(
                'AFGHAN AI',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              onPressed: newChat,
              icon: const Icon(Icons.add_comment_outlined),
              tooltip: 'گفتگوی جدید',
            ),
            IconButton(
              onPressed: settings,
              icon: const Icon(Icons.settings_outlined),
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
                      padding: const EdgeInsets.all(15),
                      itemCount: messages.length + (loading ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == messages.length) {
                          return const Padding(
                            padding: EdgeInsets.all(15),
                            child: Row(
                              children: [
                                CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: purple,
                                ),
                                SizedBox(width: 12),
                                Text('AFGHAN AI در حال فکر کردن است...'),
                              ],
                            ),
                          );
                        }

                        final msg = messages[index];
                        final user = msg.role == 'user';

                        return Align(
                          alignment: user
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 7),
                            padding: const EdgeInsets.all(14),
                            constraints: const BoxConstraints(maxWidth: 340),
                            decoration: BoxDecoration(
                              color: user
                                  ? const Color(0xFF29203F)
                                  : const Color(0xFF191925),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: user
                                    ? purple.withValues(alpha: 0.35)
                                    : Colors.white10,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!user)
                                  const Row(
                                    children: [
                                      Icon(Icons.auto_awesome,
                                          color: purple, size: 17),
                                      SizedBox(width: 7),
                                      Text(
                                        'AFGHAN AI',
                                        style: TextStyle(
                                          color: purple,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (!user) const SizedBox(height: 8),
                                if (user)
                                  SelectableText(msg.text)
                                else
                                  MarkdownBody(
                                    data: msg.text,
                                    selectable: true,
                                    styleSheet: MarkdownStyleSheet(
                                      p: const TextStyle(
                                        fontSize: 14,
                                        height: 1.7,
                                        color: Colors.white,
                                      ),
                                      code: const TextStyle(
                                        color: Color(0xFFD6B8FF),
                                      ),
                                    ),
                                  ),
                                if (!user)
                                  Align(
                                    alignment: Alignment.bottomLeft,
                                    child: IconButton(
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: msg.text),
                                        );
                                        showError('متن کپی شد.');
                                      },
                                      icon: const Icon(
                                        Icons.copy,
                                        size: 17,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (selectedImage != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Icon(Icons.image, color: purple),
                    const SizedBox(width: 8),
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

  Widget welcomeScreen() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 95,
              height: 95,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [purple, Color(0xFF4231B5), Color(0xFF15152A)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: purple.withValues(alpha: 0.4),
                    blurRadius: 35,
                  ),
                ],
              ),
              child: const Icon(
                Icons.auto_awesome,
                size: 48,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 25),
            const Text(
              'به AFGHAN AI خوش آمدی',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'هر سؤالی داری بپرس؛ من اینجا هستم تا کمکت کنم.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, height: 1.8),
            ),
            const SizedBox(height: 25),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 9,
              runSpacing: 9,
              children: [
                suggestion('برنامه‌نویسی'),
                suggestion('ترجمه متن'),
                suggestion('آموزش هوش مصنوعی'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget suggestion(String text) {
    return ActionChip(
      backgroundColor: const Color(0xFF1C1A2C),
      side: const BorderSide(color: Colors.white12),
      label: Text(text),
      onPressed: () {
        controller.text = text;
        sendMessage();
      },
    );
  }

  Widget composer() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: const BoxDecoration(
          color: Color(0xFF10101A),
          border: Border(top: BorderSide(color: Colors.white10)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              onPressed: chooseImage,
              icon: const Icon(Icons.image_outlined, color: purple),
            ),
            IconButton(
              onPressed: voiceInput,
              icon: Icon(
                listening ? Icons.mic : Icons.mic_none,
                color: listening ? Colors.redAccent : purple,
              ),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'پیامت را بنویس...',
                  filled: true,
                  fillColor: const Color(0xFF20202D),
                  contentPadding: const EdgeInsets.all(14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [purple, Color(0xFF5936C9)],
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: purple.withValues(alpha: 0.3),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: IconButton(
                onPressed: loading ? null : sendMessage,
                icon: Icon(
                  loading ? Icons.hourglass_top : Icons.arrow_upward,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    scroll.dispose();
    super.dispose();
  }
}
