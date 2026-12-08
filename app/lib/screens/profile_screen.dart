import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';
import 'address_screen.dart';
import 'ads_card.dart';
import 'work_zone_card.dart';
import 'payouts_card.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Api.instance, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final u = Api.instance.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(child: Avatar(initialsOf(u.name), radius: 40)),
        const SizedBox(height: 10),
        Text(u.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        Text(u.email, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 6),
        Center(
          child: Chip(
            label: Text(u.isWorker ? (u.verified ? 'Maestro verificado ✓' : 'Verificación pendiente') : 'Cliente'),
            backgroundColor: u.isWorker && !u.verified ? Colors.orange.shade100 : Brand.tile,
          ),
        ),
        if (u.isWorker) ...[const SizedBox(height: 16), const _VerificationCard()],
        if (!u.isWorker) ...[
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: Brand.tile,
            child: ListTile(
              leading: const Icon(Icons.home_outlined, color: Brand.navy),
              title: Text(u.address == null ? 'Agrega tu dirección' : u.address!.line),
              subtitle: Text(u.address == null
                  ? 'El maestro solo la ve durante la visita'
                  : '${u.address!.sector}${u.address!.reference != null ? ' · ${u.address!.reference}' : ''}'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressScreen())),
            ),
          ),
          const _SafetyTips(),
        ],
        if (u.isWorker) ...[const SizedBox(height: 16), const WorkZoneCard()],
        if (u.isWorker) ...[const SizedBox(height: 16), const AdsCard()],
        if (u.isWorker) ...[const SizedBox(height: 16), const PayoutsCard()],
        const SizedBox(height: 20),
        Card(
          elevation: 0,
          color: Brand.tile,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Reglas del chat', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
              const SizedBox(height: 6),
              const Text('Negociar fuera de la app (teléfonos, correos, WhatsApp, redes) se sanciona:'),
              const Text('• 1.ª vez: advertencia\n• 2.ª vez: suspensión de 7 días\n• 3.ª vez: cuenta bloqueada'),
              const SizedBox(height: 8),
              Text('Tus advertencias: ${u.strikes}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: u.strikes > 0 ? Brand.red : Brand.green)),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => Api.instance.logout(),
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
        ),
      ]),
    );
  }
}

/// Estado de la verificación del maestro: cédula + certificado de antecedentes (se renueva cada 6 meses)
class _VerificationCard extends StatelessWidget {
  const _VerificationCard();

  Future<void> send(BuildContext context) async {
    final code = TextEditingController(text: Api.instance.user!.backgroundCode);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Certificado de antecedentes'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Sácalo gratis en la página del Ministerio del Interior y escribe aquí su número. '
              'Lo revisamos antes de activarte.'),
          const SizedBox(height: 12),
          TextField(
              controller: code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'N.º de certificado')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.sendBackgroundCode(code.text);
      if (context.mounted) showOk(context, 'Enviado. Te avisamos cuando lo revisemos.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = Api.instance.user!;
    final expires = u.backgroundExpiresAt;
    final expired = expires != null && expires.isBefore(DateTime.now());
    final (text, color) = switch ((u.verified, u.backgroundCode != null, expired)) {
      (true, _, false) => ('Antecedentes al día. Renuévalos antes del ${dateShort(expires!)}.', Brand.green),
      (true, _, true) => ('Tu certificado venció: no apareces en las búsquedas. Envía uno nuevo.', Brand.red),
      (false, true, _) => ('Estamos revisando tu cédula y tu certificado de antecedentes.', Colors.orange.shade800),
      _ => ('Envía tu certificado de antecedentes para que los clientes puedan encontrarte.', Colors.orange.shade800),
    };
    return Card(
      elevation: 0,
      color: Brand.tile,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Verificación', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          const SizedBox(height: 6),
          Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          if (u.backgroundCode != null)
            Text('Certificado n.º ${u.backgroundCode}', style: const TextStyle(color: Colors.black54, fontSize: 13)),
          if (!u.verified || expires == null || expired || expires.difference(DateTime.now()).inDays < 30)
            TextButton.icon(
              onPressed: () => send(context),
              icon: const Icon(Icons.upload_file),
              label: Text(u.backgroundCode == null ? 'Enviar certificado' : 'Enviar uno nuevo'),
            ),
        ]),
      ),
    );
  }
}

/// Consejos de seguridad para recibir a un maestro en casa
class _SafetyTips extends StatelessWidget {
  const _SafetyTips();
  @override
  Widget build(BuildContext context) => const Card(
        elevation: 0,
        color: Brand.tile,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Tu seguridad en cada visita', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
            SizedBox(height: 6),
            Text('• Antes de abrir, revisa en la app quién va y pídele tu código de llegada.\n'
                '• Comparte la visita con un familiar desde el pedido.\n'
                '• Prefiere visitas de día y no estar solo/a en casa.\n'
                '• Nunca pagues en efectivo: tu plata queda retenida en la app.\n'
                '• Si algo no está bien, toca "Necesito ayuda".'),
          ]),
        ),
      );
}
