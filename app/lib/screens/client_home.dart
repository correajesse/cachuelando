import 'package:flutter/material.dart';

import '../api.dart';
import '../location.dart';
import '../models.dart';
import '../theme.dart';
import '../notifications.dart';
import 'address_screen.dart';
import 'chats_screen.dart';
import 'notifications_screen.dart';
import 'orders_screen.dart';
import 'profile_screen.dart';
import 'worker_profile_screen.dart';

/// App Cliente: busca, contrata y paga
class ClientHome extends StatefulWidget {
  const ClientHome({super.key});
  @override
  State<ClientHome> createState() => _ClientHomeState();
}

class _ClientHomeState extends State<ClientHome> {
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
    final pages = [const _SearchTab(), const OrdersScreen(), const ChatsScreen(), const ProfileScreen()];
    return Scaffold(
      body: Column(children: [const SuspensionBanner(), Expanded(child: pages[tab])]),
      bottomNavigationBar: ListenableBuilder(
        listenable: Notifications.instance,
        builder: (context, _) => NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.search), label: 'Buscar'),
          NavigationDestination(icon: badgeIcon(Icons.receipt_long), label: 'Cachuelos'),
          NavigationDestination(icon: const Icon(Icons.chat_bubble_outline), label: 'Chats'),
          NavigationDestination(icon: const Icon(Icons.person_outline), label: 'Perfil'),
        ],
        ),
      ),
    );
  }
}

const _tradeIcons = {
  'gasfiteria': Icons.plumbing,
  'electricidad': Icons.electrical_services,
  'cerrajeria': Icons.key,
  'pintura': Icons.format_paint,
  'carpinteria': Icons.carpenter,
};

class _SearchTab extends StatefulWidget {
  const _SearchTab();
  @override
  State<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<_SearchTab> {
  List<Trade> trades = [];
  List<WorkerSummary> workers = [];
  Trade? selected;
  final search = TextEditingController();
  bool loading = true;

  @override
  void initState() {
    super.initState();
    locateAndLoad();
  }

  /// Pide la ubicación del celular y recarga los maestros ordenados por cercanía real
  Future<void> locateAndLoad() async {
    setState(() => loading = true);
    if (await Here.locate()) checkAddress();
    await load();
  }

  /// Si el GPS dice que el cliente está en otro sector que el de su dirección, se lo avisamos
  String? gpsSector;
  Future<void> checkAddress() async {
    final a = Api.instance.user?.address;
    if (a == null) return;
    try {
      final (name, km) = await Api.instance.nearSector(Here.lat!, Here.lng!);
      if (mounted) setState(() => gpsSector = (km <= 3 && name != a.sector) ? name : null);
    } catch (_) {}
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      trades = trades.isEmpty ? await Api.instance.trades() : trades;
      workers = await Api.instance.workers(trade: selected?.slug, q: search.text.trim());
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final name = Api.instance.user!.name.split(' ').first;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('¿Hola, $name?', style: const TextStyle(fontWeight: FontWeight.bold)),
          const Text('¿En qué te podemos ayudar hoy?', style: TextStyle(fontSize: 13, color: Colors.white70)),
        ]),
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => load(),
              decoration: InputDecoration(
                hintText: 'Buscar: gasfitero, electricista…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          search.clear();
                          load();
                        }),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.25,
              children: [
                for (final t in trades)
                  _TradeTile(
                    trade: t,
                    selected: selected?.id == t.id,
                    onTap: () {
                      setState(() => selected = selected?.id == t.id ? null : t);
                      load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: Brand.green, borderRadius: BorderRadius.circular(12)),
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('¡De una!', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                Text('Maestros verificados cerca de tu casa · Pagas por la app y tu plata queda segura',
                    style: TextStyle(color: Colors.white)),
              ]),
            ),
            const SizedBox(height: 18),
            if (gpsSector != null && Api.instance.user?.address?.sector != gpsSector)
              Card(
                elevation: 0,
                color: Colors.amber.shade50,
                child: ListTile(
                  leading: const Icon(Icons.my_location, color: Brand.navy),
                  title: Text('Estás en $gpsSector'),
                  subtitle: Text('Tu dirección dice ${Api.instance.user!.address!.sector}. ¿La actualizamos?'),
                  trailing: TextButton(
                    onPressed: () async {
                      await Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const AddressScreen(useLocation: true)));
                      if (mounted) setState(() {});
                      load();
                    },
                    child: const Text('Actualizar'),
                  ),
                ),
              ),
            Text(selected == null ? 'Cerca de ti' : '${selected!.name} cerca de ti',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Brand.navy)),
            Row(children: [
              Icon(Here.active ? Icons.my_location : Icons.location_off_outlined,
                  size: 16, color: Here.active ? Brand.green : Colors.black45),
              const SizedBox(width: 4),
              Expanded(
                child: Text(Here.status,
                    style: TextStyle(fontSize: 12, color: Here.active ? Brand.green : Colors.black54)),
              ),
              if (!Here.active)
                TextButton(
                  onPressed: loading ? null : locateAndLoad,
                  child: const Text('Usar mi ubicación', style: TextStyle(fontSize: 12)),
                ),
            ]),
            const SizedBox(height: 6),
            if (loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (workers.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No encontramos maestros para esa búsqueda.', textAlign: TextAlign.center),
              )
            else
              for (final w in workers) WorkerTile(w),
          ],
        ),
      ),
    );
  }
}

class _TradeTile extends StatelessWidget {
  const _TradeTile({required this.trade, required this.selected, required this.onTap});
  final Trade trade;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : Brand.navy;
    return Material(
      color: selected ? Brand.navy : Brand.tile,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(_tradeIcons[trade.slug] ?? Icons.build, color: fg),
          const SizedBox(height: 4),
          Text(trade.name, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13)),
        ]),
      ),
    );
  }
}

class WorkerTile extends StatelessWidget {
  const WorkerTile(this.w, {super.key});
  final WorkerSummary w;
  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Brand.tile,
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: ListTile(
        leading: Avatar(w.initials),
        title: Row(children: [
          Flexible(child: Text(w.name, style: const TextStyle(fontWeight: FontWeight.bold))),
          const SizedBox(width: 4),
          const Icon(Icons.verified, size: 16, color: Brand.green),
          if (w.featured) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(6)),
              child: const Text('Destacado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ],
        ]),
        subtitle: Text('${w.trades.join(', ')} · ${w.distanceKm?.toStringAsFixed(1).replaceAll('.', ',')} km\n'
            '★ ${w.rating.toStringAsFixed(1).replaceAll('.', ',')} · ${w.jobsDone} cachuelos hechos'),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => WorkerProfileScreen(workerId: w.id))),
      ),
    );
  }
}
