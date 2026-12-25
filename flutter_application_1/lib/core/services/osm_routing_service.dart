import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RoadRoute {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;

  const RoadRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });
}

class OsmRoutingService {
  static const _userAgent = 'FoodPoint/1.0 (com.example.flutter_application_1)';
  static const _headers = {
    'User-Agent': _userAgent,
    'Accept': 'application/json',
  };

  final http.Client _client;

  OsmRoutingService({http.Client? client}) : _client = client ?? http.Client();

  Future<RoadRoute> buildRoadRoute(LatLng from, LatLng to) async {
    final coordinates =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    final uri = Uri.https(
      'router.project-osrm.org',
      '/route/v1/driving/$coordinates',
      {'overview': 'full', 'geometries': 'geojson'},
    );
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'OSRM returned HTTP ${response.statusCode}',
        uri: uri,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid OSRM response');
    }
    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty || routes.first is! Map) {
      throw const FormatException('OSRM returned no routes');
    }
    final route = Map<String, dynamic>.from(routes.first as Map);
    final geometry = route['geometry'];
    final coordinatesJson = geometry is Map ? geometry['coordinates'] : null;
    if (coordinatesJson is! List) {
      throw const FormatException('OSRM route geometry is missing');
    }
    final points = <LatLng>[];
    for (final coordinate in coordinatesJson) {
      if (coordinate is! List ||
          coordinate.length < 2 ||
          coordinate[0] is! num ||
          coordinate[1] is! num) {
        throw const FormatException('Invalid OSRM route coordinate');
      }
      points.add(
        LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        ),
      );
    }
    if (points.length < 2 ||
        route['distance'] is! num ||
        route['duration'] is! num) {
      throw const FormatException('OSRM route is incomplete');
    }

    return RoadRoute(
      points: points,
      distanceMeters: (route['distance'] as num).toDouble(),
      durationSeconds: (route['duration'] as num).toDouble(),
    );
  }

  Future<String> reverseGeocode(LatLng point) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': point.latitude.toString(),
      'lon': point.longitude.toString(),
      'accept-language': 'ru',
    });
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Nominatim returned HTTP ${response.statusCode}',
        uri: uri,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid Nominatim response');
    }
    final label = decoded['display_name'];
    if (label is! String || label.trim().isEmpty) {
      throw const FormatException('Nominatim did not return an address');
    }
    return label;
  }
}

final osmRoutingService = OsmRoutingService();
