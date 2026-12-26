import 'dart:convert';

import 'package:http/http.dart' as http;

const statuses = [
  'Draft',
  'Confirmed',
  'InProduction',
  'ReadyToShip',
  'Shipped',
  'Cancelled',
];

String statusLabel(String value) => switch (value) {
  'InProduction' => 'In production',
  'ReadyToShip' => 'Ready to ship',
  _ => value,
};

class Order {
  final int id;
  final String orderNumber, customer, product, priority, status, dueDate;
  final int quantity, version;
  final DateTime createdAt, updatedAt;
  final List<TimelineEvent> timeline;
  final List<String> allowedTransitions;
  const Order({
    required this.id,
    required this.orderNumber,
    required this.customer,
    required this.product,
    required this.quantity,
    required this.priority,
    required this.status,
    required this.dueDate,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.timeline = const [],
    this.allowedTransitions = const [],
  });

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as int,
    orderNumber: json['orderNumber'] as String,
    customer: json['customer'] as String,
    product: json['product'] as String,
    quantity: json['quantity'] as int,
    priority: json['priority'] as String,
    status: json['status'] as String,
    dueDate: json['dueDate'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    version: json['version'] as int,
    timeline: (json['timeline'] as List<dynamic>? ?? [])
        .map((item) => TimelineEvent.fromJson(item as Map<String, dynamic>))
        .toList(),
    allowedTransitions: (json['allowedTransitions'] as List<dynamic>? ?? [])
        .cast<String>(),
  );
}

class TimelineEvent {
  final String? fromStatus;
  final String toStatus;
  final DateTime occurredAt;
  const TimelineEvent(this.fromStatus, this.toStatus, this.occurredAt);
  factory TimelineEvent.fromJson(Map<String, dynamic> json) => TimelineEvent(
    json['fromStatus'] as String?,
    json['toStatus'] as String,
    DateTime.parse(json['occurredAt'] as String),
  );
}

class DashboardCounts {
  final int total, overdue;
  final Map<String, int> byStatus;
  const DashboardCounts({
    required this.total,
    required this.overdue,
    required this.byStatus,
  });
  factory DashboardCounts.fromJson(Map<String, dynamic> json) =>
      DashboardCounts(
        total: json['total'] as int,
        overdue: json['overdue'] as int,
        byStatus: (json['byStatus'] as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v as int),
        ),
      );
  int get active =>
      total - (byStatus['Shipped'] ?? 0) - (byStatus['Cancelled'] ?? 0);
}

class ApiException implements Exception {
  final int status;
  final String message;
  const ApiException(this.status, this.message);
  @override
  String toString() => message;
}

class OrderApi {
  final http.Client client;
  final String baseUrl;
  OrderApi({
    http.Client? client,
    this.baseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://localhost:5080',
    ),
  }) : client = client ?? http.Client();

  Uri _url(String path, [Map<String, String>? query]) =>
      Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path')
          .replace(queryParameters: query);

  Future<dynamic> _decode(Future<http.Response> request) async {
    try {
      final response = await request.timeout(const Duration(seconds: 12));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return jsonDecode(response.body);
      }
      String message = 'Request failed (HTTP ${response.statusCode}).';
      try {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        message = (data['detail'] ?? data['title'] ?? message).toString();
      } catch (_) {
        /* Non-JSON errors still have a useful HTTP status. */
      }
      throw ApiException(response.statusCode, message);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(
        0,
        'Could not reach the order service. Check that the API is running.',
      );
    }
  }

  Future<List<Order>> orders({String? status, String q = ''}) async {
    final result = await _decode(
      client.get(
        _url('/api/orders', {
          if (status != null) 'status': status,
          if (q.trim().isNotEmpty) 'q': q.trim(),
        }),
      ),
    );
    return (result as List<dynamic>)
        .map((e) => Order.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Order> detail(int id) async => Order.fromJson(
    await _decode(client.get(_url('/api/orders/$id'))) as Map<String, dynamic>,
  );
  Future<DashboardCounts> dashboard() async => DashboardCounts.fromJson(
    await _decode(client.get(_url('/api/dashboard'))) as Map<String, dynamic>,
  );
  Future<Order> transition(Order order, String target) async => Order.fromJson(
    await _decode(
      client.post(
        _url('/api/orders/${order.id}/transitions'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'targetStatus': target,
          'expectedVersion': order.version,
        }),
      ),
    ) as Map<String, dynamic>,
  );
  void close() => client.close();
}
