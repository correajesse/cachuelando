import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../models.dart';
import '../notifications.dart';
import '../theme.dart';
import 'chat_screen.dart';
import 'deuna_pay_screen.dart';

/// Detalle del cachuelo:
/// solicitud → el maestro acepta → pago retenido → sale → código en la puerta → trabaja → "¡Ya quedó!" → pago liberado
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.orderId});
  final int orderId;
  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Order? o;
  bool busy = false;
  String method = 'deuna';
  int stars = 5;
  final comment = TextEditingController();
  Timer? clock;

  bool get isClient => Api.instance.user!.id == o?.clientId;

  @override
  void initState() {
    super.initState();
    load();
    // Recarga cuando llega un aviso de este pedido (el maestro aceptó, llegó, etc.)
    Notifications.instance.addListener(_onNotification);
    // Refresca los "vence en…" cada 30 s
    clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    Notifications.instance.removeListener(_onNotification);
    clock?.cancel();
    super.dispose();
  }

  void _onNotification() {
    if (Notifications.instance.latest?.orderId == widget.orderId) load();
  }

  Future<void> load() async {
    try {
      final r = await Api.instance.order(widget.orderId);
      if (mounted) setState(() => o = r);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<bool> act(String action, [Map<String, dynamic>? body, String? ok]) async {
    setState(() => busy = true);
    var done = false;
    try {
      final r = await Api.instance.orderAction(o!.id, action, body);
      setState(() => o = r);
      done = true;
      if (ok != null && mounted) showOk(context, ok);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => busy = false);
    return done;
  }

  Future<bool> confirmDialog(String title, String text, String yes, {Color? color}) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('No')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40), backgroundColor: color ?? Brand.navy),
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> dispute() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reportar un problema'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('La plata sigue retenida hasta que nuestro equipo revise el caso.'),
          const SizedBox(height: 12),
          TextField(controller: reason, maxLines: 3, decoration: const InputDecoration(hintText: '¿Qué pasó?')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40), backgroundColor: Brand.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Abrir reclamo'),
          ),
        ],
      ),
    );
    if (ok == true) await act('dispute', {'reason': reason.text}, 'Reclamo abierto. Te contactaremos pronto.');
  }

  /// Botón de ayuda: llama al 911 y/o avisa al equipo de Cachuelando
  Future<void> help() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('¿Necesitas ayuda?',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Brand.red)),
          ),
          ListTile(
            leading: const Icon(Icons.local_phone, color: Brand.red),
            title: const Text('Llamar al 911'),
            subtitle: const Text('Emergencia: también avisamos a Cachuelando'),
            onTap: () => Navigator.pop(context, '911'),
          ),
          ListTile(
            leading: const Icon(Icons.support_agent, color: Brand.navy),
            title: const Text('Avisar a Cachuelando'),
            subtitle: const Text('Algo no está bien y quieres que te contactemos'),
            onTap: () => Navigator.pop(context, 'equipo'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null) return;
    try {
      await Api.instance.sos(o!.id, note: choice == '911' ? 'Llamó al 911 desde la app' : null);
      if (mounted) showOk(context, 'Avisamos a nuestro equipo de seguridad');
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (choice == '911') await launchUrl(Uri.parse('tel:911'));
  }

  Future<void> shareVisit() async {
    final url = Api.instance.shareUrl(o!.shareToken!);
    final text = 'Te comparto la visita de ${o!.workerName} (${o!.title}) de Cachuelando. '
        'Aquí ves en qué va: $url';
    try {
      await SharePlus.instance.share(ShareParams(text: text, subject: 'Visita de Cachuelando'));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) showOk(context, 'Enlace copiado');
    }
  }

  /// El maestro escribe el código que le dice el cliente en la puerta
  Future<void> enterCode() async {
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Código de llegada'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Pídele al cliente el código de 4 dígitos que le sale en su app.'),
          const SizedBox(height: 12),
          TextField(
            controller: code,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.bold),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (ok == true) await act('arrive', {'code': code.text}, '¡Listo! El cliente sabe que llegaste.');
  }

  @override
  Widget build(BuildContext context) {
    final o = this.o;
    final done = o?.status == 'completado';
    return Scaffold(
      appBar: AppBar(
        backgroundColor: done ? Brand.green : Brand.navy,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Tu cachuelo', style: TextStyle(fontWeight: FontWeight.bold)),
          if (o != null) Text(o.title, style: const TextStyle(fontSize: 13, color: Colors.white70)),
        ]),
        actions: [
          if (o != null && o.visitActive)
            IconButton(
              tooltip: 'Ayuda',
              onPressed: help,
              icon: const Icon(Icons.sos, color: Color(0xFFFF8A80)),
            ),
        ],
      ),
      body: o == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: load,
              child: ListView(padding: const EdgeInsets.all(20), children: [
                Center(child: StatusChip(o.status, worker: !isClient)),
                const SizedBox(height: 12),
                Text(isClient ? 'Maestro: ${o.workerName}' : 'Cliente: ${o.clientName}',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
                Text('📅 ${dateTimeShort(o.scheduledFor)}',
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 8),
                Text(
                    isClient
                        ? (o.paymentStatus == null ? 'Total a pagar' : 'Total pagado')
                        : 'Tú recibes',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
                Text(money(isClient ? o.priceCents : o.workerPayoutCents),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 38, fontWeight: FontWeight.bold, color: Brand.navy)),
                const SizedBox(height: 12),
                if (isClient) ..._clientSafety(o) else ..._workerInfo(o),
                ..._actions(o),
                const SizedBox(height: 12),
                if (o.visitActive && isClient && o.shareToken != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Compartir la visita con un familiar'),
                    onPressed: shareVisit,
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text('Chatear con ${isClient ? o.workerName : o.clientName}'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ChatScreen(
                        otherId: isClient ? o.workerId : o.clientId,
                        otherName: isClient ? o.workerName : o.clientName,
                      ),
                    ),
                  ),
                ),
                if (o.visitActive) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: help,
                    icon: const Icon(Icons.sos, color: Brand.red),
                    label: const Text('Necesito ayuda', style: TextStyle(color: Brand.red)),
                  ),
                ],
                const SizedBox(height: 12),
                _Breakdown(o, isClient: isClient),
              ]),
            ),
    );
  }

  /// Lo que el cliente necesita para recibir al maestro con seguridad
  List<Widget> _clientSafety(Order o) {
    if (!['pagado', 'en_camino', 'en_progreso', 'terminado'].contains(o.status)) return [];
    return [
      _IdentityCard(o),
      const SizedBox(height: 12),
      if (o.arrivalCode != null) ...[_CodeCard(o), const SizedBox(height: 12)],
    ];
  }

  /// Lo que el maestro ve: quién es el cliente, qué pidió y dónde (la dirección exacta solo cuando ya pagó)
  List<Widget> _workerInfo(Order o) {
    return [
      Card(
        elevation: 0,
        color: Brand.tile,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Avatar(initialsOf(o.clientName), radius: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.clientName, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    '${o.clientVerified ? 'Cliente verificado ✓' : 'Sin verificar'}'
                    '${o.clientAvg != null ? ' · ★ ${o.clientAvg!.toStringAsFixed(1).replaceAll('.', ',')}' : ''}'
                    ' · ${o.clientJobs} cachuelos',
                    style: TextStyle(color: o.clientVerified ? Brand.green : Colors.orange.shade800, fontSize: 13),
                  ),
                ]),
              ),
            ]),
            if (o.notes != null) ...[
              const Divider(height: 20),
              Text('"${o.notes}"', style: const TextStyle(fontStyle: FontStyle.italic)),
            ],
            const Divider(height: 20),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(o.addressHidden ? Icons.lock_outline : Icons.location_on, color: Brand.navy),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.addressSector, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    o.addressDetail ??
                        (o.isOpen
                            ? 'La dirección exacta aparece cuando el cliente paga.'
                            : 'La dirección se ocultó porque el trabajo terminó.'),
                    style: TextStyle(color: o.addressDetail == null ? Colors.black54 : null),
                  ),
                ]),
              ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget info(String t, {Color? color}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color ?? Brand.tile, borderRadius: BorderRadius.circular(10)),
        child: Text(t, textAlign: TextAlign.center),
      );

  /// "El maestro no llegó": después de 45 min de la hora agendada, reembolso inmediato
  List<Widget> _noShow(Order o) {
    if (o.noShowAt == null) return [];
    final at = o.noShowAt!;
    final hora = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    if (!o.canReportNoShow) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Si ${o.workerName} no llega hasta las $hora, aquí podrás pedir que te devolvamos tu plata.',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 13)),
        ),
      ];
    }
    return [
      const SizedBox(height: 12),
      FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: Brand.red),
        icon: const Icon(Icons.undo),
        label: const Text('El maestro no llegó: devuélvanme mi plata'),
        onPressed: busy
            ? null
            : () async {
                if (await confirmDialog(
                    '¿${o.workerName} no llegó?',
                    'Te devolvemos ${money(o.priceCents)} completos ahora mismo y el maestro recibe una falta. '
                        'Si sí llegó, no lo marques: dile que escriba tu código.',
                    'Sí, no llegó',
                    color: Brand.red)) {
                  await act('no_show', null, 'Te devolvimos tu plata. Sentimos lo que pasó.');
                }
              },
      ),
    ];
  }

  List<Widget> _actions(Order o) {
    final warn = Colors.orange.shade50;
    switch ((o.status, isClient)) {
      // ---- 1. Solicitud ----
      case ('solicitado', true):
        return [
          info('Le avisamos a ${o.workerName}. Tiene ${timeLeft(o.acceptDeadline!)} para aceptar. '
              'Todavía no se te cobra nada.', color: warn),
          TextButton(
            onPressed: busy ? null : () => act('cancel', null, 'Solicitud cancelada'),
            child: const Text('Cancelar solicitud'),
          ),
        ];
      case ('solicitado', false):
        return [
          info('¿Puedes ir el ${dateTimeShort(o.scheduledFor)}? Responde en ${timeLeft(o.acceptDeadline!)}.',
              color: warn),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.green),
            onPressed: busy || Api.instance.user!.jobsPaused
                ? null
                : () => act('accept', null, '¡De una! Le avisamos al cliente para que pague.'),
            child: const Text('Aceptar trabajo'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (await confirmDialog('¿No puedes ir?', 'Le avisaremos al cliente para que busque otro maestro.',
                        'No puedo ir')) {
                      await act('reject');
                    }
                  },
            child: const Text('No puedo ir', style: TextStyle(color: Brand.red)),
          ),
        ];
      case ('rechazado', _):
        return [
          info(isClient
              ? '${o.workerName} no puede esta vez. Busca otro maestro: no se te cobró nada.'
              : 'No aceptaste este trabajo.'),
        ];
      case ('expirado', _):
        return [info(isClient ? 'Este pedido venció. No se te cobró nada.' : 'Este pedido venció.')];

      // ---- 2. Pago ----
      case ('pendiente_pago', true):
        return [
          info('¡${o.workerName} aceptó! Paga en los próximos ${timeLeft(o.payDeadline!)} para confirmar.',
              color: Colors.green.shade50),
          const SizedBox(height: 12),
          const Text('¿Cómo quieres pagar?', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          RadioGroup<String>(
            groupValue: method,
            onChanged: (v) => setState(() => method = v!),
            child: const Column(children: [
              RadioListTile(value: 'deuna', title: Text('DeUna'), subtitle: Text('Pagas escaneando un código QR')),
              RadioListTile(value: 'tarjeta', title: Text('Tarjeta (Payphone)')),
              RadioListTile(value: 'transferencia', title: Text('Transferencia (Kushki)')),
            ]),
          ),
          info('Tu plata queda guardadita hasta que confirmes que el trabajo quedó bien.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy
                ? null
                : method == 'deuna'
                    ? () async {
                        await Navigator.push<bool>(
                            context, MaterialPageRoute(builder: (_) => DeunaPayScreen(order: o)));
                        await load();
                      }
                    : () => act('pay', {'method': method}, '¡Pagado! Tu plata está retenida.'),
            child: Text(method == 'deuna' ? 'Pagar ${money(o.priceCents)} con DeUna' : 'Pagar ${money(o.priceCents)}'),
          ),
          TextButton(onPressed: busy ? null : () => act('cancel'), child: const Text('Cancelar pedido')),
        ];
      case ('pendiente_pago', false):
        return [info('Esperando que el cliente pague (tiene ${timeLeft(o.payDeadline!)}). '
            'Cuando pague verás la dirección exacta.')];

      // ---- 3. Visita ----
      case ('pagado', true):
        return [
          info('Tu plata está retenida. ${o.workerName} te avisa cuando salga para allá.'),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (await confirmDialog('¿Cancelar el cachuelo?',
                        'Todavía no sale el maestro: te devolvemos ${money(o.priceCents)} completos.', 'Sí, cancelar',
                        color: Brand.red)) {
                      await act('cancel', null, 'Cancelado. Te devolvimos tu plata.');
                    }
                  },
            child: const Text('Cancelar y recibir reembolso'),
          ),
          ..._noShow(o),
        ];
      case ('pagado', false):
        return [
          info('El cliente ya pagó y la plata está retenida. Sal a tiempo para llegar el ${dateTimeShort(o.scheduledFor)}.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : () => act('depart', null, '¡De una! El cliente sabe que vas en camino.'),
            child: const Text('¡Voy en camino!'),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    if (await confirmDialog('¿No vas a poder ir?',
                        'Le devolvemos la plata al cliente. Cancelar seguido baja tu posición en las búsquedas.',
                        'Cancelar trabajo',
                        color: Brand.red)) {
                      await act('cancel', null, 'Trabajo cancelado');
                    }
                  },
            child: const Text('No voy a poder ir', style: TextStyle(color: Brand.red)),
          ),
        ];
      case ('en_camino', true):
        return [
          info('${o.workerName} va en camino. Antes de abrir, pídele que escriba tu código de llegada.'),
          ..._noShow(o),
          TextButton(onPressed: busy ? null : dispute, child: const Text('Hubo un problema', style: TextStyle(color: Brand.red))),
        ];
      case ('en_camino', false):
        return [
          info('Cuando llegues, pídele al cliente su código de llegada y escríbelo aquí. '
              'Así sabe que eres tú.'),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Brand.green),
            onPressed: busy ? null : enterCode,
            icon: const Icon(Icons.pin_outlined),
            label: const Text('Llegué: escribir código'),
          ),
          TextButton(onPressed: busy ? null : dispute, child: const Text('Reportar problema')),
        ];

      // ---- 4. Trabajo y confirmación ----
      case ('en_progreso' || 'terminado', true):
        return [
          info(o.status == 'terminado'
              ? '${o.workerName} dice que ya terminó. Revisa y confirma. '
                  'Si no respondes en ${timeLeft(o.autoReleaseAt!)}, el pago se libera solo.'
              : 'Tu plata está guardadita hasta que confirmes que el trabajo quedó bien.',
              color: o.status == 'terminado' ? warn : null),
          const SizedBox(height: 16),
          const Text('¿Qué tal el maestro?',
              textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          _Stars(stars, (s) => setState(() => stars = s)),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.green),
            onPressed: busy
                ? null
                : () async {
                    if (await act('confirm', null, '¡Listo! Pago liberado a ${o.workerName}.')) {
                      await act('rate', {'stars': stars});
                    }
                  },
            child: const Text('¡Ya quedó! Liberar pago'),
          ),
          const SizedBox(height: 6),
          Text('${o.workerName} recibe ${money(o.workerPayoutCents)}\n'
              '(comisión Cachuelando ${(o.commissionRate * 100).round()}%: ${money(o.commissionCents)})',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 13)),
          TextButton(
            onPressed: busy ? null : dispute,
            child: const Text('Hubo un problema', style: TextStyle(color: Brand.red)),
          ),
        ];
      case ('en_progreso', false):
        return [
          info('Cuando termines, avísale al cliente para que revise y confirme "¡Ya quedó!".'),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.green),
            onPressed: busy ? null : () => act('finish', null, 'Le avisamos al cliente para que confirme.'),
            child: const Text('Terminé el trabajo'),
          ),
          TextButton(onPressed: busy ? null : dispute, child: const Text('Reportar problema')),
        ];
      case ('terminado', false):
        return [
          info('Esperando que el cliente confirme. Si no reclama, tu pago se libera solo en ${timeLeft(o.autoReleaseAt!)}.'),
        ];
      case ('completado', _):
        final myRating = isClient ? o.clientRating : o.workerRating;
        return [
          info(isClient
              ? 'Pago liberado a ${o.workerName}. ¡Gracias por cachuelear!'
              : o.payoutId != null
                  ? 'Ya te transferimos ${money(o.workerPayoutCents)} a tu cuenta.'
                  : 'Pago liberado: recibes ${money(o.workerPayoutCents)}. '
                      'Te lo transferimos en el próximo pago semanal.'),
          if (o.autoReleased)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Se liberó automáticamente (48 h sin reclamos).',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12)),
            ),
          const SizedBox(height: 16),
          if (myRating != null)
            Text('Tu calificación: ${'★' * myRating}',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.amber, fontSize: 20))
          else ...[
            Text(isClient ? '¿Qué tal el maestro?' : '¿Qué tal el cliente?',
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
            _Stars(stars, (s) => setState(() => stars = s)),
            TextField(controller: comment, decoration: const InputDecoration(hintText: 'Comentario (opcional)')),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => act('rate', {'stars': stars, 'comment': comment.text.isEmpty ? null : comment.text},
                      '¡Gracias por calificar!'),
              child: const Text('Calificar'),
            ),
          ],
        ];
      case ('en_disputa', _):
        return [info('Caso en revisión. La plata sigue retenida hasta que el equipo de Cachuelando decida.')];
      case ('reembolsado', _):
        final byWorker = o.cancelledBy == o.workerId;
        final byClient = o.cancelledBy == o.clientId;
        return [
          info(switch ((byWorker, byClient, isClient)) {
            _ when o.noShow && isClient => '${o.workerName} no llegó. Te devolvimos ${money(o.priceCents)} completos.',
            _ when o.noShow => 'No llegaste a este trabajo: le devolvimos la plata al cliente y se te registró una falta. '
                'Si no puedes ir, cancela antes de salir.',
            (true, _, true) => '${o.workerName} no pudo ir. Te devolvimos ${money(o.priceCents)}.',
            (true, _, false) => 'Cancelaste este trabajo. Le devolvimos la plata al cliente.',
            (_, true, true) => 'Cancelaste. Te devolvimos ${money(o.priceCents)}.',
            (_, true, false) => 'El cliente canceló antes de que salieras.',
            _ => 'Después de revisar el caso, el dinero se devolvió al cliente.',
          }),
        ];
      default:
        return [info('Pedido cancelado.')];
    }
  }
}

/// "¿Quién va a tu casa?": para que el cliente compruebe en la puerta que es la persona correcta
class _IdentityCard extends StatelessWidget {
  const _IdentityCard(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Brand.green, width: 1.5)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('¿Quién va a tu casa?', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          const SizedBox(height: 10),
          Row(children: [
            Avatar(initialsOf(o.workerName), radius: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.workerName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text('★ ${o.workerAvg?.toStringAsFixed(1).replaceAll('.', ',') ?? '—'} · ${o.workerJobs} cachuelos',
                    style: const TextStyle(color: Colors.black54)),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          _check('Cédula verificada (${o.workerCedulaMasked ?? '—'})'),
          _check(o.workerBackgroundAt != null
              ? 'Antecedentes penales revisados el ${dateShort(o.workerBackgroundAt!)}'
              : 'Antecedentes penales revisados'),
          _check('Pago por la app: no le des plata en mano'),
        ]),
      ),
    );
  }

  Widget _check(String t) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          const Icon(Icons.check_circle, size: 18, color: Brand.green),
          const SizedBox(width: 6),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 13))),
        ]),
      );
}

/// Código de llegada: el maestro debe escribirlo en su app antes de que le abran
class _CodeCard extends StatelessWidget {
  const _CodeCard(this.o);
  final Order o;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Brand.navy, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        const Text('Tu código de llegada', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 4),
        Text(o.arrivalCode!,
            style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.bold, letterSpacing: 14)),
        const SizedBox(height: 4),
        const Text(
          'Cuando llegue, díselo y que lo escriba en su app. Si no le aparece tu pedido, '
          'no es el maestro de Cachuelando: no abras.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 13),
        ),
      ]),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown(this.o, {required this.isClient});
  final Order o;
  final bool isClient;
  @override
  Widget build(BuildContext context) {
    Widget row(String a, String b, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a),
            const SizedBox(width: 12),
            Expanded(
              child: Text(b,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
            ),
          ]),
        );
    final pay = switch (o.paymentStatus) {
      'retenido' => '🔒 Retenido',
      'liberado' => '✅ Liberado',
      'reembolsado' => '↩️ Reembolsado',
      _ => 'Sin pagar',
    };
    return Card(
      elevation: 0,
      color: Brand.tile,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          row('Servicio', o.title),
          row('Precio fijo', money(o.priceCents)),
          row('Comisión Cachuelando (${(o.commissionRate * 100).round()}%)', money(o.commissionCents)),
          row('Maestro recibe', money(o.workerPayoutCents), bold: true),
          const Divider(),
          row('Estado del pago', pay, bold: true),
          if (isClient && o.notes != null) ...[const Divider(), row('Tu pedido', o.notes!)],
          if (isClient && o.addressDetail != null) row('Dirección', '${o.addressSector}\n${o.addressDetail}'),
        ]),
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars(this.value, this.onChanged);
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              onPressed: () => onChanged(i),
              icon: Icon(i <= value ? Icons.star : Icons.star_border, color: Colors.amber, size: 34),
            ),
        ],
      );
}
