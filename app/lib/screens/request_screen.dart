import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import 'address_screen.dart';
import 'order_screen.dart';

/// Solicitud al maestro: día y hora, qué pasó y dónde. El maestro tiene 15 min para aceptar;
/// recién entonces el cliente paga.
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, required this.worker, required this.service});
  final WorkerProfile worker;
  final Service service;
  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  late DateTime when = _defaultTime();
  final notes = TextEditingController();
  bool sending = false;

  static DateTime _defaultTime() {
    // Dentro de 2 horas, redondeado a la siguiente media hora
    // (si cae de noche, mañana a las 9:00: es más seguro recibir visitas de día)
    final n = DateTime.now().add(const Duration(hours: 2));
    final t = DateTime(n.year, n.month, n.day, n.hour).add(Duration(minutes: n.minute <= 30 ? 30 : 60));
    if (t.hour >= 20 || t.hour < 7) {
      final day = t.hour < 7 ? t : t.add(const Duration(days: 1));
      return DateTime(day.year, day.month, day.day, 9);
    }
    return t;
  }

  Future<void> pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: when,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 14)),
    );
    if (d != null) setState(() => when = DateTime(d.year, d.month, d.day, when.hour, when.minute));
  }

  Future<void> pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(when));
    if (t != null) setState(() => when = DateTime(when.year, when.month, when.day, t.hour, t.minute));
  }

  Future<void> send() async {
    if (Api.instance.user?.address == null) {
      final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AddressScreen()));
      if (ok != true) return;
    }
    setState(() => sending = true);
    try {
      final o = await Api.instance.hire(widget.service.id, scheduledFor: when, notes: notes.text.trim());
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => OrderScreen(orderId: o.id)));
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = Api.instance.user?.address;
    final night = when.hour >= 20 || when.hour < 7;
    return Scaffold(
      appBar: AppBar(title: const Text('Pedir el servicio')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Card(
          elevation: 0,
          color: Brand.tile,
          child: ListTile(
            leading: Avatar(widget.worker.initials),
            title: Text(widget.service.title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(widget.worker.name),
            trailing: Text(moneyShort(widget.service.priceCents),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Brand.navy)),
          ),
        ),
        const SizedBox(height: 18),
        const Text('¿Cuándo?', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
                onPressed: pickDay, icon: const Icon(Icons.event), label: Text(dateShort(when))),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: pickTime,
              icon: const Icon(Icons.schedule),
              label: Text('${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}'),
            ),
          ),
        ]),
        if (night)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('🌙 Para tu seguridad, te recomendamos pedir visitas de día y no estar solo/a en casa.',
                style: TextStyle(color: Colors.black54, fontSize: 13)),
          ),
        const SizedBox(height: 18),
        const Text('¿Qué pasó?', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
        const SizedBox(height: 6),
        TextField(
          controller: notes,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'Ej: gotea la llave del lavabo del baño'),
        ),
        const SizedBox(height: 8),
        const Text('¿Dónde?', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
        Card(
          elevation: 0,
          color: Brand.tile,
          child: ListTile(
            leading: const Icon(Icons.home_outlined),
            title: Text(a == null ? 'Agrega tu dirección' : a.line),
            subtitle: Text(a == null ? 'La necesitamos para mandarte al maestro' : '${a.sector} · ${a.reference ?? ''}'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressScreen()));
              setState(() {});
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('🔒 El maestro solo ve tu sector hasta que pagas.',
              style: TextStyle(color: Colors.black54, fontSize: 13)),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: sending ? null : send,
          child: Text(a == null ? 'Agregar dirección y enviar' : 'Enviar solicitud a ${widget.worker.name}'),
        ),
        const SizedBox(height: 8),
        const Text('El maestro tiene 15 minutos para aceptar. Pagas recién cuando acepta.',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 13)),
      ]),
    );
  }
}
