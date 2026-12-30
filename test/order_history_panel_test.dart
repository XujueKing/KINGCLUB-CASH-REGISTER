import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kingclub_cash_register/src/live/order_history_panel.dart';
import 'package:kingclub_cash_register/src/strings.dart';

import 'live_tables_panel_test.dart' show TableAuth;

class HistoryAuth extends TableAuth {
  HistoryAuth() : super(permissions: ['workbench.read', 'orders.read']);
  final queries = <Map<String, dynamic>>[];
  int cutoff = 360;
  @override
  Future<Map<String, dynamic>> readOrderHistory({
    required String from,
    required String to,
    String search = '',
    String status = 'all',
    int page = 0,
  }) async {
    queries.add({
      'from': from,
      'to': to,
      'search': search,
      'status': status,
      'page': page,
    });
    if (this.fail) throw StateError('Query failed');
    return {
      'storeName': 'Test store',
      'businessDayStartMinutes': cutoff,
      'totalCount': 21,
      'totalCents': 231000,
      'paidCents': 210000,
      'dueCents': 21000,
      'refundCents': 500,
      'orders': [
        for (final i in page == 0 ? List.generate(20, (n) => n + 1) : [21])
          {
            'orderRef': 'D0000000000$i',
            'tableName': 'V$i',
            'totalCents': i * 1000,
            'paidCents': i == 21 ? 0 : i * 1000,
            'dueCents': i == 21 ? 21000 : 0,
            'refundCents': i == 3 ? 500 : 0,
            'status': i == 21 ? 'pending' : 'paid',
            'origin': 'app',
            'cashierName': '',
            'partySize': 2,
            'paymentMethod': i == 21 ? '' : 'wechat',
            'createdAt': '2026-10-06T02:00:00Z',
            'paidAt': i == 21 ? null : '2026-10-06T02:01:00Z',
            'items': [
              {
                'quantity': 2,
                'servedQuantity': i == 1 ? 1 : 2,
                'priceCents': i * 500,
                'subtotalCents': i * 1000,
                'snapshot': {
                  'names': {'zh-CN': '测试商品$i'},
                  'specifications': {'zh-CN': '500ML'},
                },
              },
            ],
          },
      ],
    };
  }
}

void main() {
  testWidgets(
    'switching historical rows is local and read-only at cashier resolution',
    (tester) async {
      tester.view.physicalSize = const Size(1274, 710);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = HistoryAuth();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderHistoryPanel(auth: auth, language: UiLanguage.zh),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('测试商品1'), findsOneWidget);
      expect(find.text('已上 1/2'), findsOneWidget);
      expect(find.text('共 21 笔'), findsOneWidget);
      expect(find.text('¥ 2310.00'), findsOneWidget);
      expect(find.text('¥ 2100.00'), findsOneWidget);
      expect(find.text('¥ 210.00'), findsOneWidget);
      expect(find.text('¥ 5.00'), findsOneWidget);
      expect(auth.queries.length, 1);
      await tester.tap(find.text('V2'));
      await tester.pumpAndSettle();
      expect(find.text('测试商品2'), findsOneWidget);
      expect(find.text('已上 2/2'), findsOneWidget);
      expect(find.text('测试商品1'), findsNothing);
      expect(auth.queries.length, 1);
      expect(find.text('补打小票'), findsOneWidget);
      expect(find.text('整桌结账'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(auth.queries.last['page'], 1);
      expect(find.text('测试商品21'), findsOneWidget);
      expect(find.text('¥ 2310.00'), findsOneWidget);
      auth.fail = true;
      await tester.tap(find.text('昨日'));
      await tester.pumpAndSettle();
      expect(auth.queries.length, 3);
      expect(auth.queries.last['from'], auth.queries.last['to']);
      expect(auth.queries.last['page'], 0);
      expect(find.text('测试商品21'), findsNothing);
      expect(find.text('补打小票'), findsNothing);
      expect(find.text('¥ 2310.00'), findsNothing);
      expect(find.text('该时段没有符合条件的订单'), findsNothing);
      auth.fail = false;
      auth.cutoff = 390;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.textContaining('06:30'), findsOneWidget);
      expect(find.text('¥ 2310.00'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'V1');
      await tester.pump();
      expect(find.text('¥ 2310.00'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(auth.queries.last['search'], 'V1');
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('自选日期'));
      await tester.pumpAndSettle();
      expect(find.text('确定'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
