import 'package:flutter/material.dart';

import '../api.dart';
import '../location.dart';
import '../theme.dart';

/// "Mi zona de trabajo": el maestro guarda su ubicación actual para que los clientes
/// vean la distancia real hasta él en "Cerca de ti".
class WorkZoneCard extends StatefulWidget {
  const WorkZoneCard({super.key});
  @override
  State<WorkZoneCard> createState() => _WorkZoneCardState();
}

class _WorkZoneCardState extends State<WorkZoneCard> {
  Map<String, dynamic>? loc;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Api.instance.myLocation().then((l) {
      if (mounted) setState(() => loc = l);
    }).catchError((_) {});
  }

  Future<void> update() async {
    setState(() => busy = true);
    if (!await Here.locate()) {
      if (mounted) {
        showError(context, Here.status);
        setState(() => busy = false);
      }
      return;
    }
    try {
      final l = await Api.instance.saveMyLocation(Here.lat!, Here.lng!);
      if (mounted) {
        setState(() => loc = l);
        showOk(context, 'Listo: los clientes ven la distancia desde aquí');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final near = loc?['near'] as Map<String, dynamic>?;
    final text = near == null
        ? 'Todavía no registras desde dónde trabajas.'
        : (near['km'] as num) <= 3
            ? 'Tu zona: ${near['name']} (Ibarra)'
            : 'Tu ubicación está a ${near['km']} km de ${near['name']} (Ibarra)';
    return Card(
      elevation: 0,
      color: Brand.tile,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.location_on_outlined, color: Brand.navy),
            SizedBox(width: 8),
            Text('Mi zona de trabajo', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          ]),
          const SizedBox(height: 6),
          Text(text),
          const Text('Los clientes ven la distancia desde este punto en "Cerca de ti".',
              style: TextStyle(color: Colors.black54, fontSize: 13)),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: busy ? null : update,
            icon: busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
            label: const Text('Usar mi ubicación actual'),
          ),
        ]),
      ),
    );
  }
}
