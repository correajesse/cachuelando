import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'location.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// Cliente de la API REST de Cachuelando (Node.js + Express, autenticación JWT).
class Api extends ChangeNotifier {
  Api._();
  static final Api instance = Api._();

  /// En web la app se sirve desde el mismo servidor que la API.
  /// En Android la dirección del servidor se puede cambiar desde la pantalla de inicio
  /// (botón "Servidor") y queda guardada en el celular. Valor por defecto:
  /// --dart-define=API_URL=http://192.168.1.10:3000, o 10.0.2.2 (el localhost de la PC en el emulador).
  static const defaultServer =
      String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000');
  static String? _server;

  static String get baseUrl {
    if (kIsWeb) return Uri.base.origin;
    return _server ?? defaultServer;
  }

  /// Guarda una nueva dirección del servidor (solo en la app de Android).
  Future<void> setServer(String url) async {
    var u = url.trim();
    if (u.isEmpty) u = defaultServer;
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'http://$u';
    if (Uri.tryParse(u)?.host.isEmpty ?? true) throw ApiException(0, 'Dirección inválida');
    if (u.endsWith('/')) u = u.substring(0, u.length - 1);
    _server = u;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server', u);
  }

  String? _token;
  AppUser? user;
  bool get loggedIn => _token != null && user != null;

  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _server = prefs.getString('server');
    _token = prefs.getString('token');
    if (_token == null) return;
    try {
      user = AppUser.fromJson((await get('/api/auth/me'))['user']);
    } catch (_) {
      await logout();
    }
  }

  Future<void> login(String email, String password) =>
      _auth('/api/auth/login', {'email': email, 'password': password});

  Future<void> register(Map<String, dynamic> data) => _auth('/api/auth/register', data);

  Future<void> _auth(String path, Map<String, dynamic> body) async {
    final data = await post(path, body);
    _token = data['token'];
    user = AppUser.fromJson(data['user']);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', _token!);
    notifyListeners();
  }

  Future<void> refreshMe() async {
    user = AppUser.fromJson((await get('/api/auth/me'))['user']);
    notifyListeners();
  }

  Future<void> logout() async {
    _token = null;
    user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    notifyListeners();
  }

  Map<String, String> get _headers => {
        'content-type': 'application/json',
        if (_token != null) 'authorization': 'Bearer $_token',
      };

  Future<dynamic> get(String path, [Map<String, String>? query]) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    return _handle(await http.get(uri, headers: _headers).timeout(_timeout));
  }

  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    final res = await http.post(Uri.parse('$baseUrl$path'),
        headers: _headers, body: jsonEncode(body ?? {})).timeout(_timeout);
    return _handle(res);
  }

  Future<dynamic> put(String path, [Map<String, dynamic>? body]) async {
    final res = await http.put(Uri.parse('$baseUrl$path'),
        headers: _headers, body: jsonEncode(body ?? {})).timeout(_timeout);
    return _handle(res);
  }

  Future<dynamic> delete(String path) async =>
      _handle(await http.delete(Uri.parse('$baseUrl$path'), headers: _headers).timeout(_timeout));

  static const _timeout = Duration(seconds: 12);

  dynamic _handle(http.Response res) {
    final body = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    if (res.statusCode >= 400) {
      final msg = body is Map && body['error'] != null ? body['error'] as String : 'Error ${res.statusCode}';
      if (res.statusCode == 401 || (res.statusCode == 403 && msg.contains('bloqueada'))) {
        logout();
      }
      throw ApiException(res.statusCode, msg);
    }
    return body;
  }

  // ---- Endpoints ----
  Future<List<Trade>> trades() async =>
      (await get('/api/trades') as List).map((e) => Trade.fromJson(e)).toList();

  Future<List<WorkerSummary>> workers({String? trade, String? q}) async {
    final data = await get('/api/workers', {
      ...Here.query,
      'trade': ?trade,
      if (q != null && q.isNotEmpty) 'q': q,
    }) as List;
    return data.map((e) => WorkerSummary.fromJson(e)).toList();
  }

  Future<WorkerProfile> worker(int id) async =>
      WorkerProfile.fromJson(await get('/api/workers/$id', Here.active ? Here.query : null));

  Future<List<Order>> orders() async =>
      (await get('/api/orders') as List).map((e) => Order.fromJson(e)).toList();

  Future<Order> order(int id) async => Order.fromJson(await get('/api/orders/$id'));

  /// Solicitud al maestro: precio fijo, día/hora y descripción del problema
  Future<Order> hire(int serviceId, {required DateTime scheduledFor, String? notes}) async =>
      Order.fromJson(await post('/api/orders', {
        'service_id': serviceId,
        'scheduled_for': scheduledFor.toUtc().toIso8601String(),
        'notes': notes,
      }));

  Future<void> sos(int orderId, {String? note}) => post('/api/orders/$orderId/sos', {'note': note});

  /// Enlace para que un familiar siga la visita
  String shareUrl(String token) => '$baseUrl/v/$token';

  // ---- Perfil: dirección, disponibilidad y verificación ----
  Future<List<String>> sectors() async => (await get('/api/sectors') as List).cast<String>();

  Future<void> _setUser(dynamic data) async {
    user = AppUser.fromJson(data['user']);
    notifyListeners();
  }

  /// Guarda la dirección; si viene la ubicación del GPS, el servidor guarda ese punto exacto.
  Future<void> saveAddress(Address a, {double? lat, double? lng}) async =>
      _setUser(await put('/api/me/address', {...a.toJson(), 'lat': ?lat, 'lng': ?lng}));

  /// Sector de Ibarra más cercano a un punto: (nombre, km)
  Future<(String, double)> nearSector(double lat, double lng) async {
    final d = await get('/api/sectors/near', {'lat': '$lat', 'lng': '$lng'});
    return (d['name'] as String, (d['km'] as num).toDouble());
  }

  Future<void> setAvailable(bool available) async =>
      _setUser(await put('/api/me/availability', {'available': available}));

  Future<void> sendBackgroundCode(String code) async =>
      _setUser(await put('/api/me/verification', {'background_code': code}));

  // ---- Zona de trabajo del maestro ----
  Future<Map<String, dynamic>?> myLocation() async => await get('/api/me/location') as Map<String, dynamic>?;

  Future<Map<String, dynamic>> saveMyLocation(double lat, double lng) async =>
      await put('/api/me/location', {'lat': lat, 'lng': lng}) as Map<String, dynamic>;

  // ---- Publicidad de ferreterías (maestros) ----
  Future<List<Ad>> ads() async => (await get('/api/me/ads') as List).map((e) => Ad.fromJson(e)).toList();

  Future<void> adClicked(int id) => post('/api/me/ads/$id/click');

  // ---- Avisos ----
  Future<(int, List<AppNotification>)> notifications({int after = 0}) async {
    final data = await get('/api/me/notifications', {'after': '$after'});
    return (
      data['unread'] as int,
      (data['items'] as List).map((e) => AppNotification.fromJson(e)).toList(),
    );
  }

  Future<void> markNotificationsRead() => post('/api/me/notifications/read');

  Future<Order> orderAction(int id, String action, [Map<String, dynamic>? body]) async =>
      Order.fromJson(await post('/api/orders/$id/$action', body));

  // DeUna: generar QR, consultar estado y (solo modo simulado) aprobarlo
  Future<DeunaIntent> deunaCreate(int orderId) async =>
      DeunaIntent.fromJson(await post('/api/orders/$orderId/deuna'));

  Future<DeunaIntent> deunaStatus(int orderId, String ref) async =>
      DeunaIntent.fromJson(await get('/api/orders/$orderId/deuna/$ref'));

  Future<void> deunaSimulate(int orderId, String ref) => post('/api/orders/$orderId/deuna/$ref/simulate');

  Future<List<Conversation>> conversations() async =>
      (await get('/api/chats') as List).map((e) => Conversation.fromJson(e)).toList();

  Future<List<ChatMessage>> messages(int otherId, {int after = 0}) async {
    final data = await get('/api/chats/$otherId/messages', {'after': '$after'});
    return (data['messages'] as List).map((e) => ChatMessage.fromJson(e)).toList();
  }

  Future<SendResult> sendMessage(int otherId, String body) async {
    final data = await post('/api/chats/$otherId/messages', {'body': body});
    return SendResult(ChatMessage.fromJson(data['message']), data['sanction']);
  }

  // Cuenta bancaria y transferencias del trabajador
  Future<List<String>> banks() async => (await get('/api/banks') as List).cast<String>();

  Future<BankAccount?> bank() async {
    final data = await get('/api/me/bank');
    return data == null ? null : BankAccount.fromJson(data);
  }

  Future<BankAccount> saveBank(Map<String, dynamic> body) async {
    return BankAccount.fromJson(await put('/api/me/bank', body));
  }

  Future<WorkerPayouts> myPayouts() async => WorkerPayouts.fromJson(await get('/api/me/payouts'));

  Future<List<MyService>> myServices() async =>
      (await get('/api/me/services') as List).map((e) => MyService.fromJson(e)).toList();

  Future<void> addService(String tradeSlug, String title, int priceCents) =>
      post('/api/me/services', {'trade_slug': tradeSlug, 'title': title, 'price_cents': priceCents});

  Future<void> removeService(int id) => delete('/api/me/services/$id');
}
