import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/lat_lon.dart';
import '../../models/route_result.dart';
import 'routing_service.dart';

/// OSRM HTTP client using the pedestrian `foot` profile.
/// Campus navigation points this client at a dedicated OSRM dataset built
/// from the AAUP OSM snapshot; general navigation may use a separate endpoint.
class OsrmRoutingService implements RoutingService {
  OsrmRoutingService({
    String baseUrl = 'https://router.project-osrm.org',
    this.maxSnapRadiusMeters,
    this.requireWalkingMode = false,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _client = httpClient ?? http.Client() {
    if (maxSnapRadiusMeters != null && maxSnapRadiusMeters! <= 0) {
      throw ArgumentError.value(
        maxSnapRadiusMeters,
        'maxSnapRadiusMeters',
        'Must be greater than zero.',
      );
    }
  }

  final String _baseUrl;
  final http.Client _client;

  /// Optional maximum snap radius for both endpoints. Campus routing sets
  /// this to prevent OSRM from attaching a destination to a distant path.
  final double? maxSnapRadiusMeters;

  /// When true, every route step must report `mode: walking`.
  ///
  /// OSRM servers silently ignore the profile name in the URL and route with
  /// whatever profile their data was built with. The public demo server is
  /// built with the car profile, so a `/foot/` request still returns a car
  /// route. Checking the step mode is the only reliable signal.
  final bool requireWalkingMode;

  /// How long one route request may take before it counts as a timeout.
  static const Duration requestTimeout = Duration(seconds: 15);

  // User-facing request failure messages (translated in lib/l10n/l10n.dart).
  static const String networkErrorMessage =
      'Network error while calculating route. Please check your connection.';
  static const String timeoutMessage =
      'The routing server did not respond in time. Please try again.';
  static const String secureConnectionMessage =
      'Could not make a secure connection to the routing server. If you are '
      'on Wi-Fi, check whether it needs a login page, then try again.';
  static const String connectionLostMessage =
      'The connection to the routing server was interrupted. Please try again.';
  static const String unreachableMessage =
      'Could not reach the routing service.';

  /// Logs the original exception so field failures can be diagnosed with
  /// `adb logcat`; the user only sees the short message.
  void _logRequestFailure(String kind, Object error) {
    debugPrint('[OSRM] Route request to $_baseUrl failed ($kind): '
        '${error.runtimeType}: $error');
  }

  @override
  Future<RouteResult> computeRoute({
    required LatLon origin,
    required LatLon destination,
  }) async {
    // OSRM coordinate order is longitude,latitude.
    final coordinates =
        '${origin.longitude},${origin.latitude};'
        '${destination.longitude},${destination.latitude}';

    final queryParameters = <String, String>{
      'overview': 'full',
      'geometries': 'geojson',
      if (requireWalkingMode) 'steps': 'true',
    };
    if (maxSnapRadiusMeters != null) {
      final radius = maxSnapRadiusMeters!.toStringAsFixed(1);
      queryParameters['radiuses'] = '$radius;$radius';
    }

    final uri = Uri.parse('$_baseUrl/route/v1/foot/$coordinates').replace(
      queryParameters: queryParameters,
    );

    late final http.Response response;
    try {
      response = await _client.get(uri).timeout(requestTimeout);
    } on SocketException catch (error) {
      // No internet, DNS failure, connection refused. package:http reports
      // these as a ClientException that also implements SocketException, so
      // this clause must stay before the ClientException one.
      _logRequestFailure('socket', error);
      throw const RoutingFailure(
        RoutingErrorType.networkError,
        networkErrorMessage,
      );
    } on TimeoutException catch (error) {
      _logRequestFailure('timeout', error);
      throw const RoutingFailure(
        RoutingErrorType.networkError,
        timeoutMessage,
      );
    } on TlsException catch (error) {
      // HandshakeException and certificate errors, e.g. a campus Wi-Fi login
      // page intercepting HTTPS, a wrong device clock or a bad certificate.
      _logRequestFailure('tls', error);
      throw const RoutingFailure(
        RoutingErrorType.networkError,
        secureConnectionMessage,
      );
    } on http.ClientException catch (error) {
      // The connection was closed before a full response arrived, e.g. a
      // pooled keep-alive connection dropped by the network.
      _logRequestFailure('connection closed', error);
      throw const RoutingFailure(
        RoutingErrorType.networkError,
        connectionLostMessage,
      );
    } on Exception catch (error) {
      _logRequestFailure('other', error);
      throw const RoutingFailure(
        RoutingErrorType.networkError,
        unreachableMessage,
      );
    }

    if (response.statusCode != 200) {
      // OSRM explains routing errors (e.g. NoSegment) in a JSON body.
      String? code;
      try {
        final errorBody = jsonDecode(response.body);
        if (errorBody is Map<String, dynamic>) {
          code = errorBody['code']?.toString();
        }
      } on FormatException {
        code = null;
      }
      if (code == 'NoSegment') {
        throw const RoutingFailure(
          RoutingErrorType.noRouteFound,
          'No walkable path was found within the snap radius of the start '
          'or destination (OSRM code: NoSegment).',
        );
      }
      if (code != null && code.isNotEmpty) {
        throw RoutingFailure(
          RoutingErrorType.noRouteFound,
          'No walking route found (OSRM code: $code).',
        );
      }
      throw RoutingFailure(
        RoutingErrorType.apiError,
        'Routing failed (status ${response.statusCode}).',
      );
    }

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException {
      throw const RoutingFailure(
        RoutingErrorType.apiError,
        'Received an unexpected response from the routing service.',
      );
    }

    if (body['code'] != 'Ok') {
      throw RoutingFailure(
        RoutingErrorType.noRouteFound,
        'No walking route found between those points '
        '(OSRM code: ${body['code']}).',
      );
    }

    final routes = body['routes'] as List<dynamic>?;
    if (routes == null || routes.isEmpty) {
      throw const RoutingFailure(
        RoutingErrorType.noRouteFound,
        'No route found between those points.',
      );
    }

    final route = routes.first as Map<String, dynamic>;

    if (requireWalkingMode) {
      final modes = <String>{
        for (final leg in (route['legs'] as List<dynamic>? ?? const []))
          for (final step
              in ((leg as Map<String, dynamic>)['steps'] as List<dynamic>? ??
                  const []))
            ((step as Map<String, dynamic>)['mode'] ?? '').toString(),
      };
      if (modes.isEmpty || modes.any((mode) => mode != 'walking')) {
        throw RoutingFailure(
          RoutingErrorType.apiError,
          'The routing server did not return a pedestrian route '
          '(travel mode: ${modes.isEmpty ? 'unknown' : modes.join(', ')}). '
          'Campus navigation needs an OSRM server built with the foot '
          'profile.',
        );
      }
    }

    // Snap distances: how far OSRM moved each endpoint onto its network.
    final waypoints = body['waypoints'] as List<dynamic>? ?? const [];
    double? snapAt(int index) {
      if (index >= waypoints.length) return null;
      final value = (waypoints[index] as Map<String, dynamic>)['distance'];
      return value is num ? value.toDouble() : null;
    }

    final originSnap = snapAt(0);
    final destinationSnap = snapAt(waypoints.length - 1);
    final limit = maxSnapRadiusMeters;
    if (limit != null) {
      // Servers are not required to honour `radiuses`; enforce it here too.
      if (originSnap != null && originSnap > limit + 0.5) {
        throw RoutingFailure(
          RoutingErrorType.noRouteFound,
          'Your position is ${originSnap.toStringAsFixed(1)} m from the '
          'nearest walkable path (limit ${limit.toStringAsFixed(0)} m).',
        );
      }
      if (destinationSnap != null && destinationSnap > limit + 0.5) {
        throw RoutingFailure(
          RoutingErrorType.noRouteFound,
          'The destination is ${destinationSnap.toStringAsFixed(1)} m from '
          'the nearest walkable path (limit ${limit.toStringAsFixed(0)} m).',
        );
      }
    }
    final geometry = route['geometry'] as Map<String, dynamic>;
    final rawCoordinates = geometry['coordinates'] as List<dynamic>;

    final polyline = rawCoordinates.map((point) {
      final pair = point as List<dynamic>;
      return LatLon(
        latitude: (pair[1] as num).toDouble(),
        longitude: (pair[0] as num).toDouble(),
      );
    }).toList();

    return RouteResult(
      polyline: polyline,
      distanceMeters: (route['distance'] as num).toDouble(),
      durationSeconds: (route['duration'] as num).toDouble(),
      originSnapMeters: originSnap,
      destinationSnapMeters: destinationSnap,
    );
  }

  void dispose() {
    _client.close();
  }
}
