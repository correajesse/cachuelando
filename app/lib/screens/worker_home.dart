import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../notifications.dart';
import 'chats_screen.dart';
import 'notifications_screen.dart';
import 'orders_screen.dart';
import 'profile_screen.dart';

/// App Trabajador: publica servicios y precio, atiende trabajos y cobra
class WorkerHome extends StatefulWidget {
  const WorkerHome({super.key});
  @override
  State<WorkerHome> createState() => _WorkerHomeState();
}

class _WorkerHomeState extends State<WorkerHome> {
  int tab = 0;

  @override
  void initState() {
    super.initState();
    Notifications.instance.start();
  }

  @override
  void dispose() {
    Notifications.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [const OrdersScreen(), const _ServicesTab(), const ChatsScreen(), const ProfileScreen()];
    return Scaffold(
      body: Column(children: [const SuspensionBanner(), Expanded(child: pages[tab])]),
      bottomNavigationBar: ListenableBuilder(
        listenable: Notifications.instance,
        builder: (context, _) => NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: badgeIcon(Icons.work_outline), label: 'Trabajos'),
          NavigationDestination(icon: const Icon(Icons.sell_outlined), label: 'Mis servicios'),
          NavigationDestination(icon: const Icon(Icons.chat_bubble_outline), label: 'Chats'),
          NavigationDestination(icon: const Icon(Icons.person_outline), label: 'Perfil'),
        ],
        ),
      ),
    );
  }
}

class _ServicesTab extends StatefulWidget {
  const _ServicesTab();
  @override
  State<_ServicesTab> createState() => _ServicesTabState();
}

class _ServicesTabState extends State<_ServicesTab> {
  List<MyService>? services;
  List<Trade> trades = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      trades = trades.isEmpty ? await Api.instance.trades() : trades;
      final r = await Api.instance.myServices();
      if (mounted) setState(() => services = r.where((s) => s.active).toList());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> add() async {
    final title = TextEditingController();
    final price = TextEditingController();
    String trade = trades.first.slug;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final cents = ((double.tryParse(price.text.replaceAll(',', '.')) ?? 0) * 100).round();
          final rate = cents < 10000 ? 10 : 5;
          final commission = (cents * rate / 100).round();
          return AlertDialog(
            title: const Text('Nuevo servicio'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: trade,
                decoration: const InputDecoration(labelText: 'Oficio'),
                items: [for (final t in trades) DropdownMenuItem(value: t.slug, child: Text(t.name))],
                onChanged: (v) => setD(() => trade = v!),
              ),
              const SizedBox(height: 10),
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Ej: Cambio de llave de agua')),
              const SizedBox(height: 10),
              TextField(
                controller: price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Precio fijo', prefixText: '\$ '),
                onChanged: (_) => setD(() {}),
              ),
              if (cents > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('Comisión $rate%: ${money(commission)} · Tú recibes ${money(cents - commission)}',
                      style: const TextStyle(color: Brand.green, fontWeight: FontWeight.w600)),
                ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Publicar'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    try {
      final cents = ((double.tryParse(price.text.replaceAll(',', '.')) ?? 0) * 100).round();
      await Api.instance.addService(trade, title.text, cents);
      if (mounted) showOk(context, 'Servicio publicado');
      load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = services;
    return Scaffold(
      appBar: AppBar(title: const Text('Mis servicios y precios')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: trades.isEmpty ? null : add,
        backgroundColor: Brand.green,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Publicar servicio'),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
              const Padding(
                padding: EdgeInsets.all(4),
                child: Text('Precio fijo, sin regateos. Comisión: 10% en trabajos menores a \$100, 5% desde \$100.',
                    style: TextStyle(color: Colors.black54)),
              ),
              for (final s in list)
                Card(
                  elevation: 0,
                  color: Brand.tile,
                  child: ListTile(
                    title: Text(s.title),
                    subtitle: Text(s.trade),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(moneyShort(s.priceCents), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await Api.instance.removeService(s.id);
                          load();
                        },
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
