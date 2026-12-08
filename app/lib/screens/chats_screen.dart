import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import 'chat_screen.dart';

class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key});
  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  List<Conversation>? chats;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Api.instance.conversations();
      if (mounted) setState(() => chats = r);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = chats;
    return Scaffold(
      appBar: AppBar(title: const Text('Chats')),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: list.isEmpty
                  ? ListView(children: const [
                      Padding(padding: EdgeInsets.all(40), child: Text('Aún no tienes conversaciones.', textAlign: TextAlign.center)),
                    ])
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final c = list[i];
                        return ListTile(
                          leading: Avatar(initialsOf(c.otherName)),
                          title: Text(c.otherName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            c.lastBlocked ? (c.lastBody == null ? '' : '🚫 Mensaje bloqueado') : (c.lastBody ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () async {
                            await Navigator.push(context,
                                MaterialPageRoute(builder: (_) => ChatScreen(otherId: c.otherId, otherName: c.otherName)));
                            load();
                          },
                        );
                      },
                    ),
            ),
    );
  }
}
