import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'models.dart';

/// Avisos de la app: consulta al servidor cada 10 s mientras la app está abierta y muestra
/// una notificación del celular cuando llega algo nuevo (trabajo nuevo, pago, maestro en camino…).
///
/// Con la app cerrada no llegan: para eso hace falta push con Firebase Cloud Messaging (ver README).
class Notifications extends ChangeNotifier {
  Notifications._();
  static final Notifications instance = Notifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Timer? _timer;
  int _lastId = 0;
  int unread = 0;
  List<AppNotification> items = [];
  bool _ready = false;

  /// Último aviso nuevo (las pantallas lo escuchan para recargar)
  AppNotification? latest;

  Future<void> _init() async {
    if (_ready || kIsWeb) return;
    _ready = true;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  /// Empieza a consultar avisos (al iniciar sesión)
  Future<void> start() async {
    stop();
    _lastId = 0;
    items = [];
    try {
      await _init();
    } catch (_) {}
    await _poll(initial: true);
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _poll());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _poll({bool initial = false}) async {
    if (!Api.instance.loggedIn) return;
    try {
      final (count, fresh) = await Api.instance.notifications(after: _lastId);
      unread = count;
      if (fresh.isNotEmpty) {
        _lastId = fresh.first.id;
        items = [...fresh, ...items].take(50).toList();
        latest = fresh.first;
        // Al abrir la app no se repiten como notificación los avisos que ya estaban
        if (!initial) {
          for (final n in fresh.reversed) {
            await _show(n);
          }
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _show(AppNotification n) async {
    if (kIsWeb || !_ready) return;
    final urgent = n.kind == 'alerta' || n.kind == 'incidente' || n.kind == 'solicitud';
    await _plugin.show(
      id: n.id,
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          urgent ? 'cachuelando_urgente' : 'cachuelando',
          urgent ? 'Trabajos nuevos y alertas' : 'Avisos de tus cachuelos',
          importance: urgent ? Importance.max : Importance.defaultImportance,
          priority: urgent ? Priority.high : Priority.defaultPriority,
        ),
      ),
    );
  }

  Future<void> markAllRead() async {
    if (unread == 0) return;
    unread = 0;
    notifyListeners();
    try {
      await Api.instance.markNotificationsRead();
    } catch (_) {}
  }

  /// Consultar ya (por ejemplo, después de una acción)
  Future<void> refresh() => _poll();
}
