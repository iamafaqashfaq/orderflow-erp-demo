import 'package:orderflow/api.dart';

Future<void> main() async {
  final api = OrderApi();
  try {
    final dashboard = await api.dashboard();
    if (dashboard.total != 12) throw StateError('Expected 12 seeded orders');
    final drafts = await api.orders(status: 'Draft');
    if (drafts.length != 2) throw StateError('Expected two drafts');
    final original = await api.detail(4);
    if (original.status != 'Draft' ||
        original.version != 1 ||
        !original.allowedTransitions.contains('Confirmed'))
      throw StateError('Incorrect initial lifecycle detail');
    final updated = await api.transition(original, 'Confirmed');
    if (updated.status != 'Confirmed' ||
        updated.version != 2 ||
        updated.timeline.length < 2)
      throw StateError('Transition did not persist');
    var conflict = false;
    try {
      await api.transition(original, 'Confirmed');
    } on ApiException catch (error) {
      conflict = error.status == 409;
    }
    if (!conflict) throw StateError('Expected stale-version API conflict');
    print(
        'PASS: real API dashboard (12 records), Draft filter (2), detail id 4 Draft/v1, successful transition Confirmed/v2 with timeline, stale version 409.');
  } finally {
    api.close();
  }
}
