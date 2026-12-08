import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';

/// Dirección del cliente. El maestro solo ve el sector hasta que el cliente paga;
/// la dirección exacta se le muestra durante la visita y se vuelve a ocultar al terminar.
/// Devuelve `true` si se guardó.
class AddressScreen extends StatefulWidget {
  const AddressScreen({super.key});
  @override
  State<AddressScreen> createState() => _AddressScreenState();
}

class _AddressScreenState extends State<AddressScreen> {
  List<String> sectors = [];
  String? sector;
  late final main = TextEditingController(text: _a?.mainStreet);
  late final cross = TextEditingController(text: _a?.crossStreet);
  late final number = TextEditingController(text: _a?.houseNumber);
  late final reference = TextEditingController(text: _a?.reference);
  bool saving = false;

  Address? get _a => Api.instance.user?.address;

  @override
  void initState() {
    super.initState();
    sector = _a?.sector;
    Api.instance.sectors().then((s) {
      if (mounted) setState(() => sectors = s);
    }).catchError((e) {
      if (mounted) showError(context, e);
    });
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      await Api.instance.saveAddress(Address(
        sector: sector ?? '',
        mainStreet: main.text,
        crossStreet: cross.text,
        houseNumber: number.text,
        reference: reference.text,
      ));
      if (!mounted) return;
      showOk(context, 'Dirección guardada');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi dirección')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Brand.tile, borderRadius: BorderRadius.circular(10)),
          child: const Row(children: [
            Icon(Icons.lock_outline, color: Brand.navy),
            SizedBox(width: 10),
            Expanded(
              child: Text('El maestro solo ve tu sector hasta que pagas. La dirección exacta se le muestra '
                  'durante la visita y se oculta cuando termina.'),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: sectors.contains(sector) ? sector : null,
          decoration: const InputDecoration(labelText: 'Sector (Ibarra)'),
          items: [for (final s in sectors) DropdownMenuItem(value: s, child: Text(s))],
          onChanged: (v) => setState(() => sector = v),
        ),
        const SizedBox(height: 12),
        TextField(controller: main, decoration: const InputDecoration(labelText: 'Calle principal', hintText: 'Bolívar')),
        const SizedBox(height: 12),
        TextField(controller: cross, decoration: const InputDecoration(labelText: 'Calle secundaria', hintText: 'Oviedo')),
        const SizedBox(height: 12),
        TextField(controller: number, decoration: const InputDecoration(labelText: 'Número de casa', hintText: '7-45 o S/N')),
        const SizedBox(height: 12),
        TextField(
          controller: reference,
          decoration: const InputDecoration(
              labelText: 'Referencia (opcional)', hintText: 'Casa blanca de dos pisos, portón verde'),
        ),
        const SizedBox(height: 6),
        const Text('No pongas números de teléfono: el chat de la app es para eso.',
            style: TextStyle(color: Colors.black54, fontSize: 12)),
        const SizedBox(height: 20),
        FilledButton(onPressed: saving ? null : save, child: const Text('Guardar dirección')),
      ]),
    );
  }
}
