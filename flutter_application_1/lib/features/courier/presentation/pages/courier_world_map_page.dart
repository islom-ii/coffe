import '../../../../core/cafe_store.dart';
import '../../../../core/widgets/order_board.dart';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/osm_routing_service.dart';
import '../../../../core/widgets/foodpoint_osm_map.dart';
import '../../../../core/widgets/glass_widgets.dart';
import '../../../profile/domain/delivery_address.dart';

class CourierWorldMapPage extends StatefulWidget {
  const CourierWorldMapPage({super.key});

  @override
  State<CourierWorldMapPage> createState() => _CourierWorldMapPageState();
}

class _CourierWorldMapPageState extends State<CourierWorldMapPage> {
  static const _branch = LatLng(40.514, 72.798);

  late DeliveryAddress _address;

  final _scroll = ScrollController();
  Data? _selected;
  Iterable<Data> get _calls => cafe.orders.cast<Data>().where(
    (o) => cafe.nextStage(o, 'courier') != null,
  );
  DeliveryAddress? _destination(Data? o) {
    if (o == null || o['latitude'] == null || o['longitude'] == null) {
      return null;
    }
    return DeliveryAddress(
      label: o['address'],
      latitude: o['latitude'],
      longitude: o['longitude'],
    );
  }

  void _select(Data? o) {
    setState(() {
      _selected = o;
      _address = _destination(o) ?? currentDeliveryAddress.value;
    });
    _loadRoute();
  }

  void _refresh() {
    if (!_calls.contains(_selected)) {
      _select(_calls.firstOrNull);
    } else {
      setState(() {});
    }
  }

  List<LatLng> _routePoints = [_branch];
  bool _loadingRoute = false;
  String? _routeMessage;
  int _routeRequestId = 0;

  @override
  void initState() {
    super.initState();
    _selected = _calls.firstOrNull;
    _address = _destination(_selected) ?? currentDeliveryAddress.value;
    cafe.addListener(_refresh);
    currentDeliveryAddress.addListener(_onAddressChanged);
    _loadRoute();
  }

  @override
  void dispose() {
    _scroll.dispose();
    cafe.removeListener(_refresh);
    currentDeliveryAddress.removeListener(_onAddressChanged);
    _routeRequestId++;
    super.dispose();
  }

  void _onAddressChanged() {
    if (_selected != null) return;
    setState(() => _address = currentDeliveryAddress.value);
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    final requestId = ++_routeRequestId;
    if (_selected != null && _destination(_selected) == null) return;
    final destination = LatLng(_address.latitude, _address.longitude);
    setState(() {
      _loadingRoute = true;
      _routeMessage = 'Строим маршрут по дорогам…';
      _routePoints = [_branch, destination];
    });

    try {
      final route = await osmRoutingService.buildRoadRoute(
        _branch,
        destination,
      );
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _routePoints = route.points;
        _loadingRoute = false;
        _routeMessage =
            'По дорогам · ${_formatDistance(route.distanceMeters)} · '
            'около ${_formatDuration(route.durationSeconds)}';
      });
    } on Exception {
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _routePoints = [_branch, destination];
        _loadingRoute = false;
        _routeMessage = 'Маршрут по дорогам недоступен. Показана прямая линия.';
      });
    }
  }

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} км'
      : '${meters.round()} м';

  String _formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes мин';
    return '${minutes ~/ 60} ч ${minutes % 60} мин';
  }

  @override
  Widget build(BuildContext context) {
    final destination = LatLng(_address.latitude, _address.longitude);
    final center = LatLng(
      (_branch.latitude + destination.latitude) / 2,
      (_branch.longitude + destination.longitude) / 2,
    );

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      children: [
        if (_calls.isEmpty) const Text('Нет вызовов · ниже пример маршрута'),
        for (final o in _calls)
          StaffTicket(
            o,
            'courier',
            key: ValueKey(o['key']),
            onMap: _destination(o) == null
                ? null
                : () {
                    _select(o);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _scroll.hasClients) {
                        _scroll.animateTo(
                          _scroll.position.maxScrollExtent,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeOut,
                        );
                      }
                    });
                  },
          ),
        if (_selected != null && _destination(_selected) == null)
          const Text('Для этого заказа координаты не сохранены.')
        else ...[
          GlassPanel(
            radius: 22,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selected == null
                      ? 'Маршрут доставки'
                      : "Маршрут · № ${_selected!['number']}",
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 8),
                Text('FoodPoint · Центр → ${_address.label}'),
                if (_routeMessage != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (_loadingRoute)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Icon(
                            _routePoints.length > 2
                                ? Icons.route
                                : Icons.info_outline,
                            size: 16,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          _routeMessage!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          FoodPointOsmMap(
            key: ValueKey(_selected?['key']),
            center: center,
            initialZoom: 14,
            height: 440,
            branchPoint: _branch,
            customerPoint: destination,
            routePoints: _routePoints,
          ),
          const SizedBox(height: 12),
          GlassPanel(
            child: Row(
              children: [
                Icon(
                  Icons.navigation_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'A: ${_branch.latitude}, ${_branch.longitude}\n'
                    'B: ${destination.latitude.toStringAsFixed(5)}, '
                    '${destination.longitude.toStringAsFixed(5)}',
                  ),
                ),
                IconButton(
                  tooltip: 'Повторить построение маршрута',
                  onPressed: _loadingRoute ? null : _loadRoute,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
