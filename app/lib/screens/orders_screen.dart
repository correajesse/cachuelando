import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../notifications.dart';
import 'notifications_screen.dart';
import 'order_screen.dart';

/// Lista de cachuelos (pedidos) del cliente o del trabajador
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Order>? orders;

  @override
  void initState() {
    super.initState();
    load();
    // Cuando llega un aviso (solicitud nueva, pago, etc.) se recarga la lista
    Notifications.instance.addListener(_onNotification);
  }

  int? _seen;
  void _onNotification() {
    final id = Notifications.instance.latest?.id;
    if (id != null && id != _seen) {
      _seen = id;
      load();
    }
  }

  @override
  void dispose() {
    Notifications.instance.removeListener(_onNotification);
    super.dispose();
  }

  Future<void> toggleAvailable(bool v) async {
    try {
      await Api.instance.setAvailable(v);
      if (mounted) {
        setState(() {});
        showOk(context, v ? 'Estás disponible: te llegarán trabajos nuevos' : 'No recibirás trabajos nuevos por ahora');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> load() async {
    try {
      final r = await Api.instance.orders();
      if (mounted) setState(() => orders = r);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final worker = Api.instance.user!.isWorker;
    final list = orders;
    return Scaffold(
      appBar: AppBar(
        title: Text(worker ? 'Mis trabajos' : 'Mis cachuelos'),
        actions: const [NotificationsBell()],
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: list.isEmpty
                  ? ListView(children: [
                      if (worker) Padding(padding: const EdgeInsets.all(12), child: _availability()),
                      Padding(
                        padding: const EdgeInsets.all(40),
                        child: Text(
                          worker
                              ? 'Aún no tienes trabajos. Publica tus servicios con precio para que te encuentren.'
                              : 'Aún no has contratado a nadie. ¡Busca un maestro cerca de ti!',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ])
                  : ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        if (worker) _availability(),
                        if (worker) _Earnings(list),
                        if (list.any((o) => o.status == 'solicitado' && worker))
                          const Padding(
                            padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
                            child: Text('Tienes solicitudes nuevas: acéptalas antes de que venzan',
                                style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
                          ),
                        for (final o in list)
                          Card(
                            elevation: 0,
                            color: Brand.tile,
                            child: ListTile(
                              title: Text(o.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Row(children: [
                                    StatusChip(o.status, worker: worker),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(worker ? o.clientName : o.workerName,
                                          overflow: TextOverflow.ellipsis),
                                    ),
                                  ]),
                                  if (o.isOpen)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text('📅 ${dateTimeShort(o.scheduledFor)} · ${o.addressSector}',
                                          style: const TextStyle(fontSize: 12)),
                                    ),
                                ]),
                              ),
                              trailing: Text(money(worker ? o.workerPayoutCents : o.priceCents),
                                  style: const TextStyle(fontWeight: FontWeight.bold)),
                              onTap: () async {
                                await Navigator.push(context,
                                    MaterialPageRoute(builder: (_) => OrderScreen(orderId: o.id)));
                                load();
                              },
                            ),
                          ),
                      ],
                    ),
            ),
    );
  }
}

extension on _OrdersScreenState {
  /// El maestro decide si recibe solicitudes nuevas
  Widget _availability() {
    final u = Api.instance.user!;
    if (u.jobsPaused) {
      return Card(
        elevation: 0,
        color: Colors.red.shade50,
        child: ListTile(
          leading: const Icon(Icons.timer_off_outlined, color: Brand.red),
          title: const Text('Sin trabajos nuevos por ahora', style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('No llegaste a un trabajo. Podrás aceptar trabajos nuevos desde el '
              '${dateTimeShort(u.jobsPausedUntil!)}. Los que ya tienes, sí los puedes hacer.'),
        ),
      );
    }
    final on = u.available;
    return Card(
      elevation: 0,
      color: on ? Colors.green.shade50 : Colors.grey.shade200,
      child: SwitchListTile(
        value: on,
        onChanged: toggleAvailable,
        title: Text(on ? 'Disponible para trabajos nuevos' : 'No disponible',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(on ? 'Los clientes te ven en las búsquedas' : 'No apareces en las búsquedas'),
      ),
    );
  }
}

class _Earnings extends StatelessWidget {
  const _Earnings(this.orders);
  final List<Order> orders;
  @override
  Widget build(BuildContext context) {
    int sum(bool Function(Order) f) => orders.where(f).fold(0, (a, o) => a + o.workerPayoutCents);
    final held = sum((o) => o.paymentStatus == 'retenido');
    final toTransfer = sum((o) => o.awaitingTransfer);
    final paid = sum((o) => o.payoutId != null);
    Widget box(String label, String value, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              FittedBox(
                child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        box('Retenido', money(held), Brand.navy),
        const SizedBox(width: 8),
        box('Por transferir', money(toTransfer), Brand.blue),
        const SizedBox(width: 8),
        box('Transferido', money(paid), Brand.green),
      ]),
    );
  }
}
