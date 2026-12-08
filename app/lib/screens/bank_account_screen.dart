import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';

/// El trabajador registra la cuenta donde Cachuelando le transfiere sus ganancias.
/// Devuelve la cuenta guardada.
class BankAccountScreen extends StatefulWidget {
  const BankAccountScreen({super.key, this.current});
  final BankAccount? current;
  @override
  State<BankAccountScreen> createState() => _BankAccountScreenState();
}

class _BankAccountScreenState extends State<BankAccountScreen> {
  List<String> banks = [];
  String? bank;
  String type = 'ahorros';
  late final number = TextEditingController(text: widget.current?.accountNumber);
  late final holder = TextEditingController(text: widget.current?.holderName ?? Api.instance.user!.name);
  late final holderId = TextEditingController(text: widget.current?.holderId);
  bool busy = false;

  @override
  void initState() {
    super.initState();
    bank = widget.current?.bankName;
    type = widget.current?.accountType ?? 'ahorros';
    Api.instance.banks().then((b) => mounted ? setState(() => banks = b) : null).catchError((_) => null);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final saved = await Api.instance.saveBank({
        'bank_name': bank,
        'bank_account_type': type,
        'bank_account_number': number.text,
        'bank_holder_name': holder.text,
        'bank_holder_id': holderId.text,
      });
      if (!mounted) return;
      showOk(context, 'Cuenta guardada. Ahí te transferimos tus cachuelos.');
      Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Cuenta para recibir pagos')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Brand.tile, borderRadius: BorderRadius.circular(10)),
            child: const Text(
                'Cuando el cliente dice "¡Ya quedó!", tu parte se libera y te la transferimos a esta cuenta '
                'una vez por semana. Solo tú y el equipo de Cachuelando la pueden ver.'),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            initialValue: banks.contains(bank) ? bank : null,
            items: [for (final b in banks) DropdownMenuItem(value: b, child: Text(b))],
            onChanged: (v) => setState(() => bank = v),
            decoration: const InputDecoration(labelText: 'Banco o cooperativa'),
          ),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ahorros', label: Text('Ahorros')),
              ButtonSegment(value: 'corriente', label: Text('Corriente')),
            ],
            selected: {type},
            onSelectionChanged: (s) => setState(() => type = s.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: number,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Número de cuenta'),
          ),
          const SizedBox(height: 14),
          TextField(controller: holder, decoration: const InputDecoration(labelText: 'Nombre del titular')),
          const SizedBox(height: 14),
          TextField(
            controller: holderId,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Cédula o RUC del titular'),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: busy ? null : save, child: const Text('Guardar cuenta')),
        ]),
      );
}
