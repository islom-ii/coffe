import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/osm_routing_service.dart';
import '../../../../core/widgets/foodpoint_osm_map.dart';
import '../../../../core/widgets/glass_widgets.dart';
import '../../domain/delivery_address.dart';

class GuestDeliveryAddressPage extends StatefulWidget {
  final ValueChanged<DeliveryAddress>? onAddressSelected;

  const GuestDeliveryAddressPage({super.key, this.onAddressSelected});

  @override
  State<GuestDeliveryAddressPage> createState() =>
      _GuestDeliveryAddressPageState();
}

class _GuestDeliveryAddressPageState extends State<GuestDeliveryAddressPage> {
  final _addressController = TextEditingController(
    text: currentDeliveryAddress.value.label,
  );
  late LatLng _pin = LatLng(
    currentDeliveryAddress.value.latitude,
    currentDeliveryAddress.value.longitude,
  );
  Timer? _geocodeDebounce;
  bool _isGeocoding = false;
  String? _geocodeMessage;
  int _geocodeRequestId = 0;

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    _geocodeRequestId++;
    _addressController.dispose();
    super.dispose();
  }

  void _selectPoint(LatLng point) {
    setState(() {
      _pin = point;
      _isGeocoding = true;
      _geocodeMessage = 'Ищем улицу и дом…';
      _addressController.text =
          '${point.latitude.toStringAsFixed(5)}, '
          '${point.longitude.toStringAsFixed(5)}';
    });
    _geocodeDebounce?.cancel();
    final requestId = ++_geocodeRequestId;
    _geocodeDebounce = Timer(const Duration(milliseconds: 1200), () {
      _reverseGeocode(point, requestId);
    });
  }

  Future<void> _reverseGeocode(LatLng point, int requestId) async {
    try {
      final label = await osmRoutingService.reverseGeocode(point);
      if (!mounted || requestId != _geocodeRequestId) return;
      setState(() {
        _addressController.text = label;
        _isGeocoding = false;
        _geocodeMessage = 'Адрес определён';
      });
    } on Exception {
      if (!mounted || requestId != _geocodeRequestId) return;
      setState(() {
        _isGeocoding = false;
        _geocodeMessage =
            'Не удалось определить адрес. Можно ввести его вручную.';
      });
    }
  }

  void _saveAddress() {
    final address = DeliveryAddress(
      label: _addressController.text.trim(),
      latitude: _pin.latitude,
      longitude: _pin.longitude,
    );
    if (address.label.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Введите адрес доставки')));
      return;
    }
    currentDeliveryAddress.value = address;
    widget.onAddressSelected?.call(address);
    Navigator.pop(context, address);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Доставка на дом · Адрес')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _addressController,
            decoration: const InputDecoration(
              labelText: 'Адрес доставки',
              prefixIcon: Icon(Icons.home_outlined),
            ),
          ),
          const SizedBox(height: 12),
          FoodPointOsmMap(
            center: _pin,
            initialZoom: 15,
            height: 340,
            branchPoint: _pin,
            customerPoint: _pin,
            showBranchMarker: false,
            showRoute: false,
            onTapMap: _selectPoint,
          ),
          if (_geocodeMessage != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (_isGeocoding)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                Expanded(
                  child: Text(
                    _geocodeMessage!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Нажмите на карту, чтобы переместить метку, или введите адрес вручную.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: GlassButton(
              onPressed: _saveAddress,
              label: 'Заказать сюда',
              icon: Icons.check,
              emphasized: true,
            ),
          ),
        ],
      ),
    );
  }
}
