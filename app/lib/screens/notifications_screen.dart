import 'package:flutter/material.dart';

import '../notifications.dart';
import '../theme.dart';
import 'order_screen.dart';

/// Lista de avisos (trabajos nuevos, pagos, maestro en camino…)
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    Notifications.instance.markAllRead();
  }

  static const _icons = {
    'solicitud': Icons.work_outline,
    'aceptado': Icons.thumb_up_alt_outlined,
    'pagado': Icons.lock_outline,
    'en_camino': Icons.directions_walk,
    'llego': Icons.door_front_door_outlined,
    'terminado': Icons.task_alt,
    'liberado': Icons.payments_outlined,
    'alerta': Icons.warning_amber,
    'incidente': Icons.sos,
    'reembolso': Icons.undo,
    'recordatorio': Icons.alarm,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Avisos')),
      body: ListenableBuilder(
        listenable: Notifications.instance,
        builder: (context, _) {
          final items = Notifications.instance.items;
          if (items.isEmpty) {
            return const Center(child: Text('No tienes avisos todavía'));
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final n = items[i];
              final alert = n.kind == 'alerta' || n.kind == 'incidente';
              return ListTile(
                leading: Icon(_icons[n.kind] ?? Icons.notifications_none, color: alert ? Brand.red : Brand.navy),
                title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.bold)),
                subtitle: Text('${n.body}\n${dateTimeShort(n.at)}'),
                isThreeLine: true,
                onTap: n.orderId == null
                    ? null
                    : () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: n.orderId!))),
              );
            },
          );
        },
      ),
    );
  }
}

/// Campanita con el número de avisos sin leer
class NotificationsBell extends StatelessWidget {
  const NotificationsBell({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Notifications.instance,
        builder: (context, _) {
          final n = Notifications.instance.unread;
          return IconButton(
            tooltip: 'Avisos',
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
            icon: Badge(
              isLabelVisible: n > 0,
              label: Text('$n'),
              child: const Icon(Icons.notifications_none),
            ),
          );
        },
      );
}

/// Ícono de pestaña con el número de avisos sin leer
Widget badgeIcon(IconData icon) {
  final n = Notifications.instance.unread;
  return Badge(isLabelVisible: n > 0, label: Text('$n'), child: Icon(icon));
}
