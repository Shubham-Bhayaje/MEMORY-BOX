import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class LocationContext {
  final double? latitude;
  final double? longitude;
  final String? locationName;
  final String? weatherSummary;

  const LocationContext({
    this.latitude,
    this.longitude,
    this.locationName,
    this.weatherSummary,
  });

  bool get isEmpty =>
      latitude == null &&
      longitude == null &&
      (locationName == null || locationName!.isEmpty) &&
      (weatherSummary == null || weatherSummary!.isEmpty);
}

class LocationContextService {
  static final LocationContextService instance = LocationContextService._();
  LocationContextService._();

  static const _channel = MethodChannel(
    'com.memorybox.memorybox/location_context',
  );

  Future<bool> isEnabled() async {
    try {
      return (await _channel.invokeMethod<bool>('isEnabled')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    try {
      return (await _channel.invokeMethod<bool>(
            'setEnabled',
            {'enabled': enabled},
          )) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasPermission() async {
    try {
      return (await _channel.invokeMethod<bool>('hasPermission')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    try {
      return (await _channel.invokeMethod<bool>('requestPermission')) == true;
    } catch (_) {
      return false;
    }
  }

  Future<LocationContext?> captureContext({
    bool onlyIfEnabled = false,
    bool includeWeather = true,
  }) async {
    if (onlyIfEnabled && !await isEnabled()) {
      return null;
    }
    if (!await hasPermission()) {
      return null;
    }

    try {
      final result =
          await _channel.invokeMapMethod<String, dynamic>('getCurrentLocation');
      if (result == null) return null;

      final lat = (result['latitude'] as num?)?.toDouble();
      final lon = (result['longitude'] as num?)?.toDouble();
      final placeName = (result['locationName'] as String?)?.trim();

      String? weather;
      if (includeWeather && lat != null && lon != null) {
        weather = await fetchWeatherSummary(lat, lon);
      }

      final ctx = LocationContext(
        latitude: lat,
        longitude: lon,
        locationName: placeName?.isNotEmpty == true ? placeName : null,
        weatherSummary: weather,
      );
      return ctx.isEmpty ? null : ctx;
    } catch (_) {
      return null;
    }
  }

  Future<String?> fetchWeatherSummary(double lat, double lon) async {
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=${lat.toStringAsFixed(4)}'
        '&longitude=${lon.toStringAsFixed(4)}'
        '&current=temperature_2m,weather_code',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      final data = json.decode(response.body) as Map<String, dynamic>;
      final current = data['current'] as Map<String, dynamic>?;
      if (current == null) return null;
      final temp = (current['temperature_2m'] as num?)?.round();
      final code = (current['weather_code'] as num?)?.toInt();
      if (temp == null) return null;
      final label = wmoWeatherLabel(code);
      return label != null ? '$temp°C $label' : '$temp°C';
    } catch (_) {
      return null;
    }
  }

  static String? wmoWeatherLabel(int? code) {
    if (code == null) return null;
    if (code == 0) return 'Clear';
    if (code == 1 || code == 2) return 'Partly cloudy';
    if (code == 3) return 'Cloudy';
    if (code == 45 || code == 48) return 'Fog';
    if (code >= 51 && code <= 57) return 'Drizzle';
    if (code >= 61 && code <= 67) return 'Rain';
    if (code >= 71 && code <= 77) return 'Snow';
    if (code >= 80 && code <= 82) return 'Showers';
    if (code >= 85 && code <= 86) return 'Snow showers';
    if (code >= 95) return 'Storm';
    return null;
  }
}
