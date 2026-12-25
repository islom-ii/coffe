import 'package:material_ui/material_ui.dart';

class DeliveryAddress {
  final String label;
  final double latitude;
  final double longitude;

  const DeliveryAddress({
    required this.label,
    required this.latitude,
    required this.longitude,
  });
}

final ValueNotifier<DeliveryAddress> currentDeliveryAddress =
    ValueNotifier<DeliveryAddress>(
  const DeliveryAddress(
    label: 'г. Ош, ул. Ленина, 214',
    latitude: 40.523,
    longitude: 72.798,
  ),
);
