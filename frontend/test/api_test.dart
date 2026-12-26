import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orderflow/api.dart';

Map<String, dynamic> orderJson({
  String status = 'Confirmed',
  int version = 4,
}) => {
  'id': 7,
  'orderNumber': 'OF-2007',
  'customer': 'Atlas Assembly',
  'product': 'Mounting plate',
  'quantity': 32,
  'priority': 'Normal',
  'status': status,
  'dueDate': '2027-01-01',
  'createdAt': '2026-12-01T10:00:00Z',
  'updatedAt': '2026-12-02T10:00:00Z',
  'version': version,
  'timeline': [
    {
      'fromStatus': 'Draft',
      'toStatus': 'Confirmed',
      'occurredAt': '2026-12-02T10:00:00Z',
    },
  ],
  'allowedTransitions': ['InProduction', 'Cancelled'],
};
http.Response jsonResponse(dynamic body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('filter and search are encoded safely; order fields parse', () async {
    final api = OrderApi(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/orders');
        expect(request.url.queryParameters, {
          'status': 'Confirmed',
          'q': 'A&B plate',
        });
        return jsonResponse([orderJson()]);
      }),
    );
    addTearDown(api.close);
    final orders = await api.orders(status: 'Confirmed', q: ' A&B plate ');
    expect(orders.single.orderNumber, 'OF-2007');
    expect(orders.single.version, 4);
  });

  test(
    'transition carries optimistic version and parses returned detail',
    () async {
      final api = OrderApi(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/orders/7/transitions');
          expect(jsonDecode(request.body), {
            'expectedVersion': 4,
            'targetStatus': 'InProduction',
          });
          return jsonResponse(orderJson(status: 'InProduction', version: 5));
        }),
      );
      addTearDown(api.close);
      final result = await api.transition(
        Order.fromJson(orderJson()),
        'InProduction',
      );
      expect(result.status, 'InProduction');
      expect(result.version, 5);
      expect(result.timeline.single.fromStatus, 'Draft');
    },
  );

  test('HTTP 409 becomes ApiException with exact server detail', () async {
    final api = OrderApi(
      client: MockClient(
        (request) async => jsonResponse({
          'status': 409,
          'title': 'Conflict',
          'detail': 'Version changed.',
        }, 409),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      api.transition(Order.fromJson(orderJson()), 'InProduction'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.message, 'message', 'Version changed.'),
      ),
    );
  });

  test('dashboard active count excludes both terminal statuses', () {
    final counts = DashboardCounts.fromJson({
      'total': 12,
      'overdue': 2,
      'byStatus': {'Draft': 2, 'Shipped': 3, 'Cancelled': 1},
    });
    expect(counts.active, 8);
    expect(counts.overdue, 2);
  });
}
