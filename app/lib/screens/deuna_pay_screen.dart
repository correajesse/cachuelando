import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';

/// Pago con DeUna: se muestra un QR (o el botón para abrir DeUna en el celular),
/// la app consulta el estado cada 3 s y se cierra sola cuando el pago queda retenido.
/// Devuelve `true` si el pago se aprobó.
class DeunaPayScreen extends StatefulWidget {
  const DeunaPayScreen({super.key, required this.order});
  final Order order;
  @override
  State<DeunaPayScreen> createState() => _DeunaPayScreenState();
}

class _DeunaPayScreenState extends State<DeunaPayScreen> {
  DeunaIntent? intent;
  Timer? poll;
  Timer? clock;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    create();
    clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    poll?.cancel();
    clock?.cancel();
    super.dispose();
  }

  Future<void> create() async {
    poll?.cancel();
    setState(() => intent = null);
    try {
      final i = await Api.instance.deunaCreate(widget.order.id);
      if (!mounted) return;
      setState(() => intent = i);
      poll = Timer.periodic(const Duration(seconds: 3), (_) => check());
    } catch (e) {
      if (mounted) {
        showError(context, e);
        Navigator.pop(context, false);
      }
    }
  }

  Future<void> check() async {
    final i = intent;
    if (i == null) return;
    try {
      final fresh = await Api.instance.deunaStatus(widget.order.id, i.ref);
      if (!mounted) return;
      setState(() => intent = fresh);
      if (fresh.status == 'aprobado') {
        poll?.cancel();
        showOk(context, '¡Pago con DeUna aprobado! Tu plata está retenida.');
        Navigator.pop(context, true);
      } else if (fresh.status != 'pendiente') {
        poll?.cancel();
      }
    } catch (_) {}
  }

  Future<void> openApp() async {
    final ok = await launchUrl(Uri.parse(intent!.deeplink), mode: LaunchMode.externalApplication);
    if (!ok && mounted) showError(context, 'No se pudo abrir DeUna');
  }

  Future<void> simulate() async {
    setState(() => busy = true);
    try {
      await Api.instance.deunaSimulate(widget.order.id, intent!.ref);
      await check();
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final i = intent;
    return Scaffold(
      appBar: AppBar(title: const Text('Pagar con DeUna')),
      body: i == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(24), children: [
              Text(widget.order.title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
              Text(money(i.amountCents),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: Brand.navy)),
              const SizedBox(height: 16),
              if (i.status == 'pendiente') ..._pending(i) else ..._ended(i),
            ]),
    );
  }

  List<Widget> _pending(DeunaIntent i) {
    final left = i.expiresAt.difference(DateTime.now());
    final mm = left.inMinutes.clamp(0, 99).toString().padLeft(2, '0');
    final ss = (left.inSeconds % 60).clamp(0, 59).toString().padLeft(2, '0');
    return [
      const Text('Escanea el código con tu app DeUna',
          textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy, fontSize: 16)),
      const SizedBox(height: 12),
      Center(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Brand.tile, width: 2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: QrImageView(data: i.qrPayload, size: 220, backgroundColor: Colors.white),
        ),
      ),
      const SizedBox(height: 8),
      Text('Código ${i.ref} · vence en $mm:$ss', textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 16),
      FilledButton.icon(
        icon: const Icon(Icons.open_in_new),
        label: const Text('Abrir DeUna en este celular'),
        onPressed: openApp,
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Brand.tile, borderRadius: BorderRadius.circular(10)),
        child: const Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Expanded(child: Text('Esperando la confirmación de DeUna… Apenas apruebes, tu plata queda retenida hasta que digas "¡Ya quedó!".')),
        ]),
      ),
      if (i.simulated) ...[
        const SizedBox(height: 20),
        const Divider(),
        const Text('Modo demostración: no hay cobro real.',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12)),
        TextButton.icon(
          icon: const Icon(Icons.science_outlined),
          label: const Text('Simular pago aprobado en DeUna'),
          onPressed: busy ? null : simulate,
        ),
      ],
    ];
  }

  List<Widget> _ended(DeunaIntent i) => [
        Icon(i.status == 'aprobado' ? Icons.check_circle : Icons.timer_off,
            size: 64, color: i.status == 'aprobado' ? Brand.green : Brand.red),
        const SizedBox(height: 8),
        Text(i.status == 'aprobado' ? '¡Pago aprobado!' : 'Este código ya no es válido',
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        if (i.status != 'aprobado') FilledButton(onPressed: create, child: const Text('Generar un código nuevo')),
      ];
}
