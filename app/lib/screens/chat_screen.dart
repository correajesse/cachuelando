import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';

/// Chat dentro de la app. Los mensajes con teléfonos, correos o redes
/// se bloquean y el servidor aplica la sanción correspondiente.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.otherId, required this.otherName});
  final int otherId;
  final String otherName;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<ChatMessage> messages = [];
  final input = TextEditingController();
  final scroll = ScrollController();
  Timer? poll;
  bool sending = false;

  int get me => Api.instance.user!.id;

  @override
  void initState() {
    super.initState();
    fetch();
    // En producción: Firebase Firestore en tiempo real. Aquí: consulta cada 3 s.
    poll = Timer.periodic(const Duration(seconds: 3), (_) => fetch());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> fetch() async {
    try {
      final after = messages.isEmpty ? 0 : messages.last.id;
      final fresh = await Api.instance.messages(widget.otherId, after: after);
      if (fresh.isEmpty || !mounted) return;
      setState(() => messages.addAll(fresh.where((m) => !messages.any((x) => x.id == m.id))));
      _toBottom();
    } catch (_) {}
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty) return;
    setState(() => sending = true);
    try {
      final r = await Api.instance.sendMessage(widget.otherId, text);
      input.clear();
      setState(() {
        if (!messages.any((m) => m.id == r.message.id)) messages.add(r.message);
      });
      _toBottom();
      if (r.sanction != null) {
        await Api.instance.refreshMe();
        if (mounted) await _showSanction(r.sanction!);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => sending = false);
  }

  Future<void> _showSanction(Map<String, dynamic> s) => showDialog(
        context: context,
        builder: (_) => AlertDialog(
          icon: const Icon(Icons.gpp_maybe, color: Brand.red, size: 40),
          title: Text(s['label']),
          content: Text(switch (s['action']) {
            'advertencia' =>
              'Detectamos ${s['reason']}. No se pueden compartir números ni redes: cuadren aquí para que tu plata esté segura.\n\nLa próxima vez tu cuenta se suspende 7 días.',
            'suspension' => 'Segundo intento de negociar por fuera. Tu cuenta queda suspendida 7 días.',
            _ => 'Tercer intento. Tu cuenta ha sido bloqueada.',
          }),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendido'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Los mensajes bloqueados del otro usuario nunca se muestran
    final visible = messages.where((m) => !(m.blocked && m.senderId != me)).toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.otherName, style: const TextStyle(fontWeight: FontWeight.bold)),
          const Text('Chat protegido por Cachuelando', style: TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
      ),
      body: Column(children: [
        const SuspensionBanner(),
        Expanded(
          child: ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.all(12),
            itemCount: visible.length,
            itemBuilder: (_, i) => _Bubble(visible[i], mine: visible[i].senderId == me),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => send(),
                  decoration: const InputDecoration(hintText: 'Escribe un mensaje…'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: sending ? null : send,
                icon: const Icon(Icons.send),
                style: IconButton.styleFrom(backgroundColor: Brand.navy),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.mine});
  final ChatMessage m;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    if (m.blocked) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFDE3E3),
          border: Border.all(color: Brand.red),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Mensaje bloqueado', style: TextStyle(color: Brand.red, fontWeight: FontWeight.bold)),
          Text('"${m.body}"', style: const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.black54)),
          Text('No se pueden compartir números ni redes (${m.blockReason}). '
              'Cuadren aquí para que tu plata esté segura.'),
        ]),
      );
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .75),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: mine ? Brand.blue : Brand.tile,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(m.body ?? '', style: TextStyle(color: mine ? Colors.white : Colors.black87)),
      ),
    );
  }
}
