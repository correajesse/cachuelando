// Modelos de datos que devuelve la API.

double _d(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.parse('$v'));
DateTime? _dt(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();

class AppUser {
  AppUser.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        role = j['role'],
        name = j['name'],
        email = j['email'],
        verified = j['verified'] ?? false,
        strikes = j['strikes'] ?? 0,
        suspendedUntil = _dt(j['suspended_until']),
        available = j['available'] ?? true,
        jobsPausedUntil = _dt(j['jobs_paused_until']),
        backgroundCode = j['background_code'],
        backgroundCheckedAt = _dt(j['background_checked_at']),
        address = j['address'] == null ? null : Address.fromJson(j['address']);
  final int id;
  final String role; // cliente | trabajador | admin
  final String name;
  final String email;
  final bool verified;
  final int strikes;
  final DateTime? suspendedUntil;
  final bool available; // el maestro recibe solicitudes nuevas
  final DateTime? jobsPausedUntil; // sanción por no llegar: sin trabajos nuevos hasta esta fecha
  final String? backgroundCode; // n.º del certificado de antecedentes penales
  final DateTime? backgroundCheckedAt;
  final Address? address; // dirección del cliente

  bool get isWorker => role == 'trabajador';
  bool get jobsPaused => jobsPausedUntil != null && jobsPausedUntil!.isAfter(DateTime.now());
  bool get isSuspended => suspendedUntil != null && suspendedUntil!.isAfter(DateTime.now());

  /// El certificado de antecedentes vale 6 meses desde que lo revisó Cachuelando
  DateTime? get backgroundExpiresAt => backgroundCheckedAt == null
      ? null
      : DateTime(backgroundCheckedAt!.year, backgroundCheckedAt!.month + 6, backgroundCheckedAt!.day);
}

/// Dirección al estilo ecuatoriano: calle principal y secundaria, número y referencia
class Address {
  Address({required this.sector, required this.mainStreet, required this.crossStreet,
      required this.houseNumber, this.reference});
  Address.fromJson(Map<String, dynamic> j)
      : sector = j['sector'],
        mainStreet = j['main_street'],
        crossStreet = j['cross_street'],
        houseNumber = j['house_number'],
        reference = j['reference'];
  final String sector, mainStreet, crossStreet, houseNumber;
  final String? reference;

  Map<String, dynamic> toJson() => {
        'sector': sector, 'main_street': mainStreet, 'cross_street': crossStreet,
        'house_number': houseNumber, 'reference': reference,
      };

  String get line => '$mainStreet y $crossStreet N.º $houseNumber';
}

class Trade {
  Trade(this.id, this.slug, this.name);
  final int id;
  final String slug;
  final String name;
  factory Trade.fromJson(Map<String, dynamic> j) => Trade(j['id'], j['slug'], j['name']);
}

class WorkerSummary {
  WorkerSummary({
    required this.id,
    required this.name,
    required this.rating,
    required this.jobsDone,
    required this.trades,
    required this.distanceKm,
    required this.featured,
  });
  final int id;
  final String name;
  final double rating;
  final int jobsDone;
  final List<String> trades;
  final double? distanceKm;
  final bool featured;

  String get initials =>
      name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();

  factory WorkerSummary.fromJson(Map<String, dynamic> j) => WorkerSummary(
        id: j['id'],
        name: j['name'],
        rating: _d(j['rating']),
        jobsDone: j['jobs_done'] ?? 0,
        trades: ((j['trades'] as List?) ?? []).cast<String>(),
        distanceKm: j['distance_km'] == null ? null : _d(j['distance_km']),
        featured: j['featured'] ?? false,
      );
}

class Service {
  Service(this.id, this.title, this.priceCents, this.trade);
  final int id;
  final String title;
  final int priceCents;
  final String trade;
  factory Service.fromJson(Map<String, dynamic> j) =>
      Service(j['id'], j['title'], j['price_cents'], j['trade'] ?? '');
}

class Review {
  Review(this.stars, this.comment, this.author);
  final int stars;
  final String? comment;
  final String author;
  factory Review.fromJson(Map<String, dynamic> j) => Review(j['stars'], j['comment'], j['author']);
}

class WorkerProfile extends WorkerSummary {
  WorkerProfile.fromJson(Map<String, dynamic> j)
      : services = (j['services'] as List).map((e) => Service.fromJson(e)).toList(),
        reviews = (j['reviews'] as List).map((e) => Review.fromJson(e)).toList(),
        super(
          id: j['id'],
          name: j['name'],
          rating: _d(j['rating']),
          jobsDone: j['jobs_done'] ?? 0,
          trades: ((j['trades'] as List?) ?? []).cast<String>(),
          distanceKm: j['distance_km'] == null ? null : _d(j['distance_km']),
          featured: j['featured'] ?? false,
        );
  final List<Service> services;
  final List<Review> reviews;
}

class Order {
  Order.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        clientId = j['client_id'],
        workerId = j['worker_id'],
        clientName = j['client_name'],
        workerName = j['worker_name'],
        title = j['title'],
        priceCents = j['price_cents'],
        commissionRate = _d(j['commission_rate']),
        commissionCents = j['commission_cents'],
        workerPayoutCents = j['worker_payout_cents'],
        status = j['status'],
        paymentStatus = j['payment_status'],
        paymentMethod = j['payment_method'],
        clientRating = j['client_rating'],
        workerRating = j['worker_rating'],
        payoutId = j['payout_id'],
        paidOutAt = _dt(j['paid_out_at']),
        createdAt = _dt(j['created_at'])!,
        scheduledFor = _dt(j['scheduled_for'])!,
        notes = j['notes'],
        addressSector = j['address_sector'],
        addressDetail = j['address_detail'],
        addressHidden = j['address_hidden'] ?? false,
        arrivalCode = j['arrival_code'],
        shareToken = j['share_token'],
        workerCedulaMasked = j['worker_cedula_masked'],
        workerBackgroundAt = _dt(j['worker_background_at']),
        workerAvg = j['worker_avg'] == null ? null : _d(j['worker_avg']),
        workerJobs = j['worker_jobs'] ?? 0,
        clientVerified = j['client_verified'] ?? false,
        clientAvg = j['client_avg'] == null ? null : _d(j['client_avg']),
        clientJobs = j['client_jobs'] ?? 0,
        acceptDeadline = _dt(j['accept_deadline']),
        payDeadline = _dt(j['pay_deadline']),
        autoReleaseAt = _dt(j['auto_release_at']),
        autoReleased = j['auto_released'] ?? false,
        noShow = j['no_show'] ?? false,
        noShowAt = _dt(j['no_show_at']),
        cancelledBy = j['cancelled_by'],
        paidAt = _dt(j['paid_at']),
        departedAt = _dt(j['departed_at']),
        arrivedAt = _dt(j['arrived_at']),
        finishedAt = _dt(j['finished_at']);

  final int id, clientId, workerId, priceCents, commissionCents, workerPayoutCents;
  final String clientName, workerName, title, status;
  final double commissionRate;
  final String? paymentStatus, paymentMethod;
  final int? clientRating, workerRating, payoutId, cancelledBy;
  final DateTime? paidOutAt;
  final DateTime createdAt, scheduledFor;
  final String? notes;
  // Dirección: el maestro solo la ve cuando el trabajo está pagado y activo
  final String addressSector;
  final String? addressDetail;
  final bool addressHidden;
  // Seguridad de la visita
  final String? arrivalCode, shareToken, workerCedulaMasked;
  final DateTime? workerBackgroundAt;
  final double? workerAvg, clientAvg;
  final int workerJobs, clientJobs;
  final bool clientVerified;
  // Plazos y tiempos
  final DateTime? acceptDeadline, payDeadline, autoReleaseAt, paidAt, departedAt, arrivedAt, finishedAt;
  final bool autoReleased;
  // El maestro no llegó: desde `noShowAt` el cliente puede pedir su reembolso con un toque
  final bool noShow;
  final DateTime? noShowAt;
  bool get canReportNoShow => noShowAt != null && DateTime.now().isAfter(noShowAt!);

  /// Liberado por el cliente pero Cachuelando aún no le transfiere al trabajador
  bool get awaitingTransfer => paymentStatus == 'liberado' && payoutId == null;

  bool get isOpen => !['completado', 'reembolsado', 'cancelado', 'rechazado', 'expirado'].contains(status);

  /// La visita está en marcha (se puede pedir ayuda y compartir)
  bool get visitActive => ['pagado', 'en_camino', 'en_progreso', 'terminado'].contains(status);
}

/// Aviso para el usuario (trabajo nuevo, pago, maestro en camino…)
class AppNotification {
  AppNotification.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        kind = j['kind'],
        title = j['title'],
        body = j['body'],
        orderId = j['order_id'],
        read = j['read_at'] != null,
        at = _dt(j['created_at'])!;
  final int id;
  final String kind, title, body;
  final int? orderId;
  final bool read;
  final DateTime at;
}

class Conversation {
  Conversation.fromJson(Map<String, dynamic> j)
      : otherId = j['other_id'],
        otherName = j['other_name'],
        lastBody = j['last_body'],
        lastBlocked = j['last_blocked'] ?? false,
        at = _dt(j['created_at'])!;
  final int otherId;
  final String otherName;
  final String? lastBody;
  final bool lastBlocked;
  final DateTime at;
}

class ChatMessage {
  ChatMessage.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        senderId = j['sender_id'],
        body = j['body'],
        blocked = j['blocked'] ?? false,
        blockReason = j['block_reason'],
        at = _dt(j['created_at'])!;
  final int id, senderId;
  final String? body;
  final bool blocked;
  final String? blockReason;
  final DateTime at;
}

class SendResult {
  SendResult(this.message, this.sanction);
  final ChatMessage message;
  final Map<String, dynamic>? sanction;
}

class MyService {
  MyService.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        title = j['title'],
        priceCents = j['price_cents'],
        active = j['active'],
        trade = j['trade'];
  final int id, priceCents;
  final String title, trade;
  final bool active;
}

/// Cobro DeUna: QR que el cliente escanea/aprueba en su app DeUna
class DeunaIntent {
  DeunaIntent.fromJson(Map<String, dynamic> j)
      : ref = j['ref'],
        amountCents = j['amount_cents'],
        qrPayload = j['qr_payload'],
        deeplink = j['deeplink'],
        status = j['status'],
        expiresAt = DateTime.parse(j['expires_at']).toLocal(),
        simulated = j['simulated'] ?? false;
  final String ref, qrPayload, deeplink, status;
  final int amountCents;
  final DateTime expiresAt;
  final bool simulated;
}

/// Cuenta bancaria donde el trabajador recibe sus pagos
class BankAccount {
  BankAccount.fromJson(Map<String, dynamic> j)
      : bankName = j['bank_name'],
        accountType = j['bank_account_type'],
        accountNumber = j['bank_account_number'],
        holderName = j['bank_holder_name'],
        holderId = j['bank_holder_id'],
        masked = j['masked'];
  final String bankName, accountType, accountNumber, holderName, holderId, masked;
}

class PayoutItem {
  PayoutItem.fromJson(Map<String, dynamic> j)
      : amountCents = j['amount_cents'],
        ordersCount = j['orders_count'],
        reference = j['reference'],
        bankName = j['bank_name'],
        masked = j['masked'],
        at = _dt(j['created_at'])!;
  final int amountCents, ordersCount;
  final String reference, bankName;
  final String? masked;
  final DateTime at;
}

class WorkerPayouts {
  WorkerPayouts.fromJson(Map<String, dynamic> j)
      : heldCents = j['held_cents'],
        pendingCents = j['pending_cents'],
        paidCents = j['paid_cents'],
        payouts = (j['payouts'] as List).map((e) => PayoutItem.fromJson(e)).toList();
  final int heldCents, pendingCents, paidCents;
  final List<PayoutItem> payouts;
}

/// Oferta de una ferretería para el maestro (publicidad)
class Ad {
  Ad.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        advertiser = j['advertiser'],
        title = j['title'],
        body = j['body'] ?? '',
        coupon = j['coupon'];
  final int id;
  final String advertiser, title, body;
  final String? coupon;
}
