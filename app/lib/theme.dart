import 'package:flutter/material.dart';

import 'api.dart';

/// Colores de la marca (los mismos de la presentación)
class Brand {
  static const navy = Color(0xFF0B2160);
  static const blue = Color(0xFF3AAEE2);
  static const green = Color(0xFF4C8C3F);
  static const red = Color(0xFFC62828);
  static const tile = Color(0xFFEFF2F8);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.navy, primary: Brand.navy, secondary: Brand.blue);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.navy,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.navy,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.tile,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    ),
  );
}

String money(int cents) => '\$${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}';

String dateShort(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String moneyShort(int cents) =>
    cents % 100 == 0 ? '\$${cents ~/ 100}' : money(cents);

const statusLabels = {
  'solicitado': 'Esperando al maestro',
  'rechazado': 'No aceptado',
  'expirado': 'Venció',
  'pendiente_pago': 'Aceptado · falta pagar',
  'pagado': 'Pagado · plata retenida',
  'en_camino': 'Maestro en camino',
  'en_progreso': 'Trabajando',
  'terminado': 'Terminado · confirma',
  'completado': 'Completado',
  'en_disputa': 'En disputa',
  'reembolsado': 'Reembolsado',
  'cancelado': 'Cancelado',
};

/// Algunos estados se leen distinto para el maestro
const _workerStatusLabels = {
  'solicitado': 'Nueva solicitud',
  'pendiente_pago': 'Esperando el pago',
  'en_camino': 'Vas en camino',
  'terminado': 'Esperando confirmación',
};

String statusLabel(String s, {bool worker = false}) =>
    (worker ? _workerStatusLabels[s] : null) ?? statusLabels[s] ?? s;

Color statusColor(String s) => switch (s) {
      'completado' => Brand.green,
      'en_disputa' || 'cancelado' || 'rechazado' || 'expirado' || 'reembolsado' => Brand.red,
      'solicitado' || 'pendiente_pago' || 'terminado' => Colors.orange.shade800,
      _ => Brand.blue,
    };

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

/// "mié 09/12 · 15:30"
String dateTimeShort(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}'
    ' · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Tiempo que falta: "12 min", "1 h 5 min", "ya venció"
String timeLeft(DateTime until) {
  final d = until.difference(DateTime.now());
  if (d.isNegative) return 'ya venció';
  if (d.inHours >= 1) return '${d.inHours} h ${d.inMinutes % 60} min';
  return '${d.inMinutes.clamp(1, 59)} min';
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.worker = false});
  final String status;
  final bool worker;
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
      child: Text(statusLabel(status, worker: worker),
          style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.initials, {super.key, this.radius = 24});
  final String initials;
  final double radius;
  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: radius,
        backgroundColor: Brand.blue,
        child: Text(initials,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: radius * .7)),
      );
}

/// Muestra un error de la API como SnackBar
void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(e is ApiException ? e.message : 'No se pudo conectar con el servidor'),
    backgroundColor: Brand.red,
  ));
}

void showOk(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Brand.green));
}

String initialsOf(String name) =>
    name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();

/// Banner cuando la cuenta está suspendida
class SuspensionBanner extends StatelessWidget {
  const SuspensionBanner({super.key});
  @override
  Widget build(BuildContext context) {
    final u = Api.instance.user;
    if (u == null || !u.isSuspended) return const SizedBox.shrink();
    final d = u.suspendedUntil!;
    return Container(
      width: double.infinity,
      color: Brand.red,
      padding: const EdgeInsets.all(10),
      child: Text(
        'Cuenta suspendida hasta el ${d.day}/${d.month}/${d.year} por intentar negociar fuera de la app.',
        style: const TextStyle(color: Colors.white),
      ),
    );
  }
}
