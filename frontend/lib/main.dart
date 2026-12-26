import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';

const ink = Color(0xff142235);
const muted = Color(0xff64748b);
const canvas = Color(0xfff3f6f9);
const teal = Color(0xff147d73);
const line = Color(0xffe1e7ee);

void main() => runApp(OrderFlowApp(api: OrderApi()));

class OrderFlowApp extends StatelessWidget {
  final OrderApi api;
  const OrderFlowApp({super.key, required this.api});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'OrderFlow',
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: canvas,
          colorScheme: ColorScheme.fromSeed(
            seedColor: teal,
            primary: teal,
            surface: Colors.white,
          ),
          fontFamily: 'Arial',
          textTheme: const TextTheme(
            headlineLarge: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 31,
            ),
            titleLarge: TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 20,
            ),
            titleMedium: TextStyle(
              color: ink,
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
            bodyMedium: TextStyle(color: ink, fontSize: 14),
            bodySmall: TextStyle(color: muted, fontSize: 12),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xfff8fafc),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: line),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
          cardTheme: CardThemeData(
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: line),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9)),
            ),
          ),
        ),
        home: OrderDashboard(api: api),
      );
}

class OrderDashboard extends StatefulWidget {
  final OrderApi api;
  const OrderDashboard({super.key, required this.api});
  @override
  State<OrderDashboard> createState() => _OrderDashboardState();
}

class _OrderDashboardState extends State<OrderDashboard> {
  final TextEditingController search = TextEditingController();
  Timer? _debounce;
  int _listRequest = 0, _detailRequest = 0;
  String? status;
  DashboardCounts? counts;
  List<Order> orders = [];
  Order? selected;
  int? selectedId;
  bool listLoading = true, detailLoading = false, updating = false;
  String? error, detailError, dashboardError;
  final GlobalKey _detailKey = GlobalKey();
  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    try {
      final next = await widget.api.dashboard();
      if (mounted) {
        setState(() {
          counts = next;
          dashboardError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => dashboardError = e.toString());
    }
  }

  Future<void> refresh() async {
    await Future.wait([_loadDashboard(), _loadList()]);
  }

  Future<void> _loadList({bool resetSelection = false}) async {
    final token = ++_listRequest;
    setState(() {
      listLoading = true;
      error = null;
    });
    try {
      final next = await widget.api.orders(status: status, q: search.text);
      if (mounted && token == _listRequest) {
        setState(() {
          orders = next;
          listLoading = false;
          if (resetSelection && !next.any((item) => item.id == selectedId)) {
            _detailRequest++;
            selected = null;
            selectedId = null;
            detailLoading = false;
            detailError = null;
          }
        });
        if (selectedId == null && next.isNotEmpty) {
          unawaited(_loadDetail(next.first.id));
        }
      }
    } catch (e) {
      if (mounted && token == _listRequest) {
        setState(() {
          error = e.toString();
          listLoading = false;
        });
      }
    }
  }

  Future<void> _loadDetail(int id) async {
    final token = ++_detailRequest;
    setState(() {
      selectedId = id;
      detailLoading = true;
      detailError = null;
    });
    try {
      final next = await widget.api.detail(id);
      if (mounted && token == _detailRequest) {
        setState(() {
          selected = next;
          detailLoading = false;
        });
      }
    } catch (e) {
      if (mounted && token == _detailRequest) {
        setState(() {
          selected = null;
          detailError = e.toString();
          detailLoading = false;
        });
      }
    }
  }

  void _changeFilter(String? value) {
    setState(() => status = value);
    _debounce?.cancel();
    unawaited(_loadList(resetSelection: true));
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(_loadList(resetSelection: true)),
    );
  }

  Future<void> _transition(Order order, String target) async {
    if (updating || !order.allowedTransitions.contains(target)) return;
    if (target == 'Cancelled') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cancel this order?'),
          content: Text(
            'Order ${order.orderNumber} will be cancelled. This is a terminal state.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep order'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Cancel order'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      updating = true;
      detailError = null;
    });
    try {
      final next = await widget.api.transition(order, target);
      if (!mounted) return;
      if (selectedId == next.id) setState(() => selected = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${next.orderNumber} moved to ${statusLabel(next.status)}.',
          ),
        ),
      );
      await refresh();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 409) {
        await Future.wait([_loadDetail(order.id), refresh()]);
        if (!mounted) return;
        setState(
          () => detailError =
              'The order has changed or this transition is not valid anymore. Latest state loaded. ${e.message}',
        );
      } else {
        setState(() => detailError = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => detailError = e.toString());
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1160;
          final sidebar = constraints.maxWidth >= 900;
          final horizontal = constraints.maxWidth >= 650 ? 28.0 : 14.0;
          return Scaffold(
            body: Row(
              children: [
                if (sidebar) _Sidebar(onAllOrders: () => _changeFilter(null)),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: _Header(compact: !sidebar, onRefresh: refresh),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontal,
                          25,
                          horizontal,
                          22,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const _Eyebrow(
                                          'MANUFACTURING / OPERATIONS'),
                                      const SizedBox(height: 7),
                                      Text(
                                        'Order management',
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineLarge,
                                      ),
                                      const SizedBox(height: 5),
                                      const Text(
                                        'Track production from confirmed demand to shipment.',
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (sidebar) const _LiveTag(),
                              ],
                            ),
                            const SizedBox(height: 22),
                            if (dashboardError != null)
                              _MessageBanner(
                                message: dashboardError!,
                                onRetry: _loadDashboard,
                              ),
                            _DashboardCards(
                              counts: counts,
                              onSelect: _changeFilter,
                            ),
                            const SizedBox(height: 22),
                            if (wide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 6, child: _listPanel(wide)),
                                  const SizedBox(width: 18),
                                  Expanded(flex: 4, child: _detailPanel()),
                                ],
                              )
                            else ...[
                              _listPanel(wide),
                              const SizedBox(height: 18),
                              if (selectedId != null)
                                KeyedSubtree(
                                  key: _detailKey,
                                  child: _detailPanel(),
                                ),
                            ],
                            const SizedBox(height: 24),
                            const Text(
                              'ORDERFLOW  /  Fictional data • Portfolio demonstration',
                              style: TextStyle(
                                color: muted,
                                fontSize: 11,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );

  Widget _listPanel(bool wide) => _Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sales orders',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        '${orders.length} results',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 13),
                  TextField(
                    controller: search,
                    onChanged: _searchChanged,
                    decoration: const InputDecoration(
                      hintText: 'Search orders, customers or products',
                      prefixIcon: Icon(Icons.search, color: muted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: status == null,
                        onSelected: (_) => _changeFilter(null),
                      ),
                      for (final s in statuses)
                        ChoiceChip(
                          label: Text(statusLabel(s)),
                          selected: status == s,
                          onSelected: (_) => _changeFilter(s),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: line),
            if (listLoading) const LinearProgressIndicator(minHeight: 2),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(18),
                child: _MessageBanner(message: error!, onRetry: _loadList),
              ),
            if (!listLoading && error == null && orders.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                  child: Text(
                    'No orders match your filters.',
                    style: TextStyle(color: muted),
                  ),
                ),
              ),
            for (final order in orders)
              _OrderRow(
                order: order,
                selected: selectedId == order.id,
                onTap: () {
                  unawaited(_loadDetail(order.id));
                  if (!wide) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      final detailContext = _detailKey.currentContext;
                      if (mounted && detailContext != null) {
                        unawaited(
                          Scrollable.ensureVisible(
                            detailContext,
                            duration: const Duration(milliseconds: 300),
                          ),
                        );
                      }
                    });
                  }
                },
              ),
          ],
        ),
      );

  Widget _detailPanel() => _Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (detailLoading) const LinearProgressIndicator(minHeight: 2),
            if (selected == null && !detailLoading && detailError == null)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Text(
                  'Select an order to view its lifecycle.',
                  style: TextStyle(color: muted),
                ),
              ),
            if (selected != null && selectedId == selected!.id)
              _DetailContent(
                order: selected!,
                updating: updating,
                error: detailError,
                onTransition: (target) => _transition(selected!, target),
              ),
            if ((selected == null || selectedId != selected!.id) &&
                detailError != null)
              Padding(
                padding: const EdgeInsets.all(15),
                child: _MessageBanner(
                  message: detailError!,
                  onRetry: () => _loadDetail(selectedId!),
                ),
              ),
          ],
        ),
      );
}

class _Sidebar extends StatelessWidget {
  final VoidCallback onAllOrders;
  const _Sidebar({required this.onAllOrders});
  @override
  Widget build(BuildContext context) => Container(
        width: 218,
        color: ink,
        padding: const EdgeInsets.fromLTRB(18, 27, 18, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Logo(light: true),
            const SizedBox(height: 61),
            const Text(
              'WORKSPACE',
              style: TextStyle(
                color: Color(0xff91a6ba),
                fontSize: 10,
                letterSpacing: 1.7,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Material(
              color: const Color(0xff254256),
              borderRadius: BorderRadius.circular(9),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                onTap: onAllOrders,
                leading: const Icon(
                  Icons.inventory_2_outlined,
                  color: Color(0xff80dfcf),
                ),
                title: const Text(
                  'Order management',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            const Spacer(),
            const Divider(color: Color(0xff40516a)),
            const SizedBox(height: 12),
            const Row(
              children: [
                CircleAvatar(
                  backgroundColor: Color(0xff27475a),
                  foregroundColor: Color(0xff80dfcf),
                  radius: 18,
                  child: Icon(Icons.factory_outlined, size: 18),
                ),
                SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Demo workspace',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Synthetic data only',
                        style:
                            TextStyle(color: Color(0xff91a6ba), fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

class _Logo extends StatelessWidget {
  final bool light;
  const _Logo({this.light = false});
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: teal,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.account_tree_outlined,
              color: Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'OrderFlow',
                maxLines: 1,
                style: TextStyle(
                  color: light ? Colors.white : ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
        ],
      );
}

class _Header extends StatelessWidget {
  final bool compact;
  final VoidCallback onRefresh;
  const _Header({required this.compact, required this.onRefresh});
  @override
  Widget build(BuildContext context) => Container(
        color: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: compact
                  ? const Align(
                      alignment: Alignment.centerLeft,
                      child: _Logo(),
                    )
                  : const Text(
                      'Operations overview',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontWeight: FontWeight.w700, color: muted),
                    ),
            ),
            IconButton(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh dashboard',
              color: teal,
            ),
            if (!compact) const SizedBox(width: 9),
            if (!compact)
              const Text(
                'Refresh data',
                style: TextStyle(fontWeight: FontWeight.w600, color: teal),
              ),
          ],
        ),
      );
}

class _Eyebrow extends StatelessWidget {
  final String text;
  const _Eyebrow(this.text);
  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: teal,
          fontWeight: FontWeight.w800,
          fontSize: 11,
          letterSpacing: 1.35,
        ),
      );
}

class _LiveTag extends StatelessWidget {
  const _LiveTag();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xffe5f5ef),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, color: teal, size: 8),
            SizedBox(width: 6),
            Text(
              'DEMO WORKSPACE',
              style: TextStyle(
                color: teal,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
}

class _Surface extends StatelessWidget {
  final Widget child;
  const _Surface({required this.child});
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: line),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}

class _DashboardCards extends StatelessWidget {
  final DashboardCounts? counts;
  final ValueChanged<String?> onSelect;
  const _DashboardCards({required this.counts, required this.onSelect});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final columns = c.maxWidth >= 680 ? 4 : 2;
          final width = (c.maxWidth - (columns - 1) * 10) / columns;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final item
                  in <(String, int?, String, Color, IconData, VoidCallback?)>[
                (
                  'Total orders',
                  counts?.total,
                  'All lifecycle states',
                  ink,
                  Icons.inventory_2_outlined,
                  () => onSelect(null),
                ),
                (
                  'In production',
                  counts?.byStatus['InProduction'],
                  'Work in progress',
                  const Color(0xff3666bb),
                  Icons.construction_outlined,
                  () => onSelect('InProduction'),
                ),
                (
                  'Ready to ship',
                  counts?.byStatus['ReadyToShip'],
                  'Awaiting dispatch',
                  teal,
                  Icons.local_shipping_outlined,
                  () => onSelect('ReadyToShip'),
                ),
                (
                  'Overdue',
                  counts?.overdue,
                  'Past promised date',
                  const Color(0xffb45309),
                  Icons.schedule,
                  null,
                ),
              ])
                SizedBox(
                  width: width,
                  child: _Surface(
                    child: InkWell(
                      onTap: item.$6,
                      child: Padding(
                        padding: const EdgeInsets.all(15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.$1,
                                    style: const TextStyle(
                                      color: muted,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                Icon(item.$5, size: 19, color: item.$4),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              item.$2?.toString() ?? '—',
                              style: TextStyle(
                                color: item.$4,
                                fontSize: 29,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              item.$3,
                              style:
                                  const TextStyle(color: muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

class _OrderRow extends StatelessWidget {
  final Order order;
  final bool selected;
  final VoidCallback onTap;
  const _OrderRow({
    required this.order,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Material(
        color: selected ? const Color(0xffedf8f6) : Colors.white,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                bottom: const BorderSide(color: line),
                left: BorderSide(
                  color: selected ? teal : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.orderNumber,
                        style: TextStyle(
                          color: selected ? teal : ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        order.customer,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${order.product} · ${order.quantity} units',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _StatusBadge(order.status),
                    const SizedBox(height: 5),
                    Text(
                      'Due ${order.dueDate}',
                      style: const TextStyle(fontSize: 10, color: muted),
                    ),
                  ],
                ),
                const SizedBox(width: 3),
                const Icon(Icons.chevron_right, size: 17, color: muted),
              ],
            ),
          ),
        ),
      );
}

Color _statusColor(String status) => switch (status) {
      'Draft' => const Color(0xff64748b),
      'Confirmed' => const Color(0xff6b4ace),
      'InProduction' => const Color(0xff3666bb),
      'ReadyToShip' => teal,
      'Shipped' => const Color(0xff26834b),
      'Cancelled' => const Color(0xffb94040),
      _ => muted,
    };

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge(this.status);
  @override
  Widget build(BuildContext context) {
    final color = _statusColor(status);
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Text(
        statusLabel(status),
        style: TextStyle(
          fontSize: 10,
          color: color,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _DetailContent extends StatelessWidget {
  final Order order;
  final bool updating;
  final String? error;
  final ValueChanged<String> onTransition;
  const _DetailContent({
    required this.order,
    required this.updating,
    required this.error,
    required this.onTransition,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Eyebrow('ORDER DETAIL'),
            const SizedBox(height: 7),
            Text(order.orderNumber,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              order.customer,
              style: const TextStyle(color: muted, fontSize: 13),
            ),
            const SizedBox(height: 13),
            _StatusBadge(order.status),
            const SizedBox(height: 16),
            const Divider(color: line),
            Wrap(
              spacing: 22,
              runSpacing: 14,
              children: [
                _Fact('PRODUCT', order.product),
                _Fact('QUANTITY', '${order.quantity} units'),
                _Fact('PRIORITY', order.priority),
                _Fact('DUE DATE', order.dueDate),
                _Fact('VERSION', '${order.version}'),
              ],
            ),
            const SizedBox(height: 18),
            Text('Lifecycle', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            _Progress(order.status),
            const SizedBox(height: 18),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _MessageBanner(message: error!),
              ),
            if (order.allowedTransitions.isNotEmpty) ...[
              const Text(
                'Next available action',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              for (final next in order.allowedTransitions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: SizedBox(
                    width: double.infinity,
                    child: next == 'Cancelled'
                        ? OutlinedButton.icon(
                            onPressed:
                                updating ? null : () => onTransition(next),
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('Cancel order'),
                          )
                        : FilledButton.icon(
                            onPressed:
                                updating ? null : () => onTransition(next),
                            icon: updating
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.arrow_forward),
                            label: Text('Move to ${statusLabel(next)}'),
                          ),
                  ),
                ),
            ] else
              const Text(
                'This order is in a terminal state.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            const SizedBox(height: 18),
            const Divider(color: line),
            const SizedBox(height: 12),
            Text(
              'Activity timeline',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (order.timeline.isEmpty)
              const Text('No activity recorded.',
                  style: TextStyle(color: muted)),
            for (final event in [
              ...order.timeline,
            ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt)))
              _TimelineRow(event: event),
          ],
        ),
      );
}

class _Fact extends StatelessWidget {
  final String label, value;
  const _Fact(this.label, this.value);
  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 105),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                color: muted,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
}

class _Progress extends StatelessWidget {
  final String status;
  const _Progress(this.status);
  @override
  Widget build(BuildContext context) {
    if (status == 'Cancelled') {
      return const Row(
        children: [
          Icon(Icons.cancel_outlined, color: Color(0xffb94040)),
          SizedBox(width: 5),
          Text('Order cancelled'),
        ],
      );
    }
    const steps = [
      'Draft',
      'Confirmed',
      'InProduction',
      'ReadyToShip',
      'Shipped',
    ];
    final current = steps.indexOf(status);
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              Container(
                width: 25,
                height: 25,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= current ? teal : const Color(0xffe8edf2),
                ),
                child: Center(
                  child: i < current
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: i <= current ? Colors.white : muted,
                          ),
                        ),
                ),
              ),
              if (i < steps.length - 1)
                Expanded(
                  child: Container(height: 2, color: i < current ? teal : line),
                ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < steps.length; i++)
              Expanded(
                child: Text(
                  switch (steps[i]) {
                    'InProduction' => 'Production',
                    'ReadyToShip' => 'Ready',
                    _ => steps[i],
                  },
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9,
                    color: i == current ? teal : muted,
                    fontWeight:
                        i == current ? FontWeight.w800 : FontWeight.normal,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final TimelineEvent event;
  const _TimelineRow({required this.event});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 10,
              backgroundColor:
                  _statusColor(event.toStatus).withValues(alpha: 0.13),
              child: Icon(
                Icons.circle,
                size: 7,
                color: _statusColor(event.toStatus),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.fromStatus == null
                        ? 'Order created'
                        : '${statusLabel(event.fromStatus!)} → ${statusLabel(event.toStatus)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    "${event.occurredAt.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC",
                    style: const TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _MessageBanner extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const _MessageBanner({required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xfffff4e4),
          borderRadius: BorderRadius.circular(9),
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: Color(0xffb45309), size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: Color(0xff8b4a0e), fontSize: 12),
              ),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      );
}
