import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';

/// "Ofertas para tu oficio": publicidad de ferreterías en el perfil del maestro.
/// Las ferreterías pagan una tarifa mensual; al tocar la oferta el maestro ve el cupón.
class AdsCard extends StatefulWidget {
  const AdsCard({super.key});
  @override
  State<AdsCard> createState() => _AdsCardState();
}

class _AdsCardState extends State<AdsCard> {
  List<Ad>? ads;

  @override
  void initState() {
    super.initState();
    Api.instance.ads().then((a) {
      if (mounted) setState(() => ads = a);
    }).catchError((_) {
      if (mounted) setState(() => ads = []);
    });
  }

  Future<void> open(Ad a) async {
    Api.instance.adClicked(a.id).catchError((_) {});
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(a.advertiser),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Brand.navy)),
          if (a.body.isNotEmpty) ...[const SizedBox(height: 6), Text(a.body)],
          if (a.coupon != null) ...[
            const SizedBox(height: 16),
            const Text('Muestra este código en caja:', style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: Brand.tile,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Brand.green, width: 2),
              ),
              child: Text(a.coupon!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, letterSpacing: 3, color: Brand.green)),
            ),
          ],
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Listo'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ads;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    return Card(
      elevation: 0,
      color: Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.storefront_outlined, color: Brand.navy),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Ofertas para tu oficio', style: TextStyle(fontWeight: FontWeight.bold, color: Brand.navy)),
            ),
            Text('Patrocinado', style: TextStyle(fontSize: 12, color: Colors.brown.shade400)),
          ]),
          const SizedBox(height: 8),
          for (final a in list)
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Brand.green,
                  child: Icon(Icons.local_offer_outlined, color: Colors.white, size: 20),
                ),
                title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(a.advertiser),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(a),
              ),
            ),
        ]),
      ),
    );
  }
}
