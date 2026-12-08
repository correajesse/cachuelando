import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import 'chat_screen.dart';
import 'request_screen.dart';

class WorkerProfileScreen extends StatefulWidget {
  const WorkerProfileScreen({super.key, required this.workerId});
  final int workerId;
  @override
  State<WorkerProfileScreen> createState() => _WorkerProfileScreenState();
}

class _WorkerProfileScreenState extends State<WorkerProfileScreen> {
  WorkerProfile? w;
  Service? chosen;

  @override
  void initState() {
    super.initState();
    Api.instance.worker(widget.workerId).then((p) {
      if (mounted) setState(() => w = p);
    }).catchError((e) {
      if (mounted) showError(context, e);
    });
  }

  void hire() => Navigator.push(
      context, MaterialPageRoute(builder: (_) => RequestScreen(worker: w!, service: chosen!)));

  @override
  Widget build(BuildContext context) {
    final p = w;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil del maestro')),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(child: Avatar(p.initials, radius: 42)),
                const SizedBox(height: 10),
                Text(p.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Brand.navy)),
                Text('${p.trades.join(', ')} · Cédula y antecedentes verificados ✓',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Brand.green, fontWeight: FontWeight.w600)),
                Text(
                  '★ ${p.rating.toStringAsFixed(1).replaceAll('.', ',')} · ${p.jobsDone} cachuelos hechos'
                  '${p.distanceKm != null ? ' · ${p.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km' : ''}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                const Text('Elige el servicio', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
                const SizedBox(height: 6),
                for (final s in p.services)
                  Card(
                    elevation: 0,
                    color: chosen?.id == s.id ? Brand.blue.withValues(alpha: .15) : Brand.tile,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(color: chosen?.id == s.id ? Brand.blue : Colors.transparent, width: 2),
                    ),
                    child: ListTile(
                      title: Text(s.title),
                      trailing: Text(moneyShort(s.priceCents),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      onTap: () => setState(() => chosen = s),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: chosen == null ? null : hire,
                  child: Text(chosen == null ? 'Elige un servicio' : '¡Pedir de una! · ${moneyShort(chosen!.priceCents)}'),
                ),
                const SizedBox(height: 6),
                const Text('Precio fijo, sin regateos. Pagas por la app cuando el maestro acepta.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontStyle: FontStyle.italic, color: Colors.black54, fontSize: 12)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('Escribirle por el chat'),
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => ChatScreen(otherId: p.id, otherName: p.name))),
                ),
                if (p.reviews.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text('Reseñas', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
                  for (final r in p.reviews)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${'★' * r.stars}${'☆' * (5 - r.stars)}  ${r.author}',
                          style: const TextStyle(color: Colors.amber, fontSize: 14)),
                      subtitle: r.comment == null ? null : Text(r.comment!),
                    ),
                ],
              ],
            ),
    );
  }
}
