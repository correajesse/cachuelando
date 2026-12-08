import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import 'bank_account_screen.dart';

/// Tarjeta del perfil del trabajador: su cuenta bancaria y las transferencias recibidas
class PayoutsCard extends StatefulWidget {
  const PayoutsCard({super.key});
  @override
  State<PayoutsCard> createState() => _PayoutsCardState();
}

class _PayoutsCardState extends State<PayoutsCard> {
  BankAccount? bank;
  WorkerPayouts? data;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await Future.wait([Api.instance.bank(), Api.instance.myPayouts()]);
      if (!mounted) return;
      setState(() {
        bank = r[0] as BankAccount?;
        data = r[1] as WorkerPayouts;
        loaded = true;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> edit() async {
    final saved = await Navigator.push<BankAccount>(
        context, MaterialPageRoute(builder: (_) => BankAccountScreen(current: bank)));
    if (saved != null) setState(() => bank = saved);
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    final b = bank;
    final d = data!;
    return Card(
      elevation: 0,
      color: Brand.tile,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Mis pagos', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
          const SizedBox(height: 8),
          if (b == null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                const Icon(Icons.warning_amber, color: Colors.orange),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(d.pendingCents > 0
                      ? 'Tienes ${money(d.pendingCents)} esperando. Registra tu cuenta para que te transfiramos.'
                      : 'Registra tu cuenta bancaria para recibir tus pagos.'),
                ),
              ]),
            )
          else
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_balance, color: Brand.navy),
              title: Text('${b.bankName} · ${b.accountType == 'ahorros' ? 'Ahorros' : 'Corriente'} ${b.masked}'),
              subtitle: Text(b.holderName),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: edit,
              icon: Icon(b == null ? Icons.add : Icons.edit),
              label: Text(b == null ? 'Registrar cuenta bancaria' : 'Cambiar cuenta'),
            ),
          ),
          Text('Por transferir: ${money(d.pendingCents)} · Ya transferido: ${money(d.paidCents)}'),
          if (d.payouts.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Últimas transferencias', style: TextStyle(fontWeight: FontWeight.w600)),
            for (final p in d.payouts.take(5))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(
                    child: Text('${dateShort(p.at)} · ${p.ordersCount} trabajo(s)\n${p.bankName} ${p.masked ?? ''} · ${p.reference}',
                        style: const TextStyle(fontSize: 13)),
                  ),
                  Text(money(p.amountCents), style: const TextStyle(fontWeight: FontWeight.bold, color: Brand.green)),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}
