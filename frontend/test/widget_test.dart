import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orderflow/api.dart';
import 'package:orderflow/main.dart';

import 'api_test.dart' show orderJson;

void main() {
  testWidgets('dashboard loads fictional order, filter and detail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? statusQuery;
    final api = OrderApi(
      client: MockClient((request) async {
        if (request.url.path == '/api/dashboard') {
          return http.Response(
            jsonEncode({
              'total': 1,
              'overdue': 0,
              'byStatus': {'Confirmed': 1},
            }),
            200,
          );
        }
        if (request.url.path == '/api/orders') {
          statusQuery = request.url.queryParameters['status'];
          return http.Response(jsonEncode([orderJson()]), 200);
        }
        return http.Response(jsonEncode(orderJson()), 200);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(OrderFlowApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('Order management'), findsWidgets);
    expect(find.text('OF-2007'), findsWidgets);
    expect(find.text('Atlas Assembly'), findsWidgets);
    expect(find.text('Move to In production'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Confirmed'));
    await tester.pumpAndSettle();
    expect(statusQuery, 'Confirmed');
  });
  testWidgets(
    'a stale transition reloads the latest order and displays the conflict',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var conflicted = false;
      final api = OrderApi(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            expect(jsonDecode(request.body), {
              'targetStatus': 'InProduction',
              'expectedVersion': 4,
            });
            conflicted = true;
            return http.Response(
              jsonEncode({'status': 409, 'detail': 'Order version changed.'}),
              409,
            );
          }
          if (request.url.path == '/api/dashboard') {
            return http.Response(
              jsonEncode({
                'total': 1,
                'overdue': 0,
                'byStatus': {'Confirmed': 1},
              }),
              200,
            );
          }
          final record = orderJson(
            status: conflicted ? 'InProduction' : 'Confirmed',
            version: conflicted ? 5 : 4,
          );
          if (conflicted) record['allowedTransitions'] = ['ReadyToShip'];
          return http.Response(
            jsonEncode(request.url.path == '/api/orders' ? [record] : record),
            200,
          );
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(OrderFlowApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to In production'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Latest state loaded'), findsOneWidget);
      expect(find.text('Move to Ready to ship'), findsOneWidget);
    },
  );
  testWidgets(
      'compact header keeps the complete brand within its available width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = OrderApi(
      client: MockClient((request) async {
        if (request.url.path == '/api/dashboard') {
          return http.Response(
            jsonEncode({'total': 0, 'overdue': 0, 'byStatus': {}}),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(OrderFlowApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('OrderFlow'), findsOneWidget);
    expect(find.byTooltip('Refresh dashboard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
