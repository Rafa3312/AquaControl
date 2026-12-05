import 'package:geolocator/geolocator.dart';

/// Resultado de pedir la ubicación del teléfono.
enum LocationStatus { ok, serviceOff, denied, deniedForever, error }

class LocationResult {
  final LocationStatus status;
  final double? latitude;
  final double? longitude;
  const LocationResult(this.status, {this.latitude, this.longitude});
}

/// Ubicación del teléfono (permiso de ubicación aproximada). La interfaz permite
/// probar la app sin GPS.
abstract class LocationService {
  Future<LocationResult> current();

  /// Abre los ajustes de la app para otorgar un permiso negado para siempre.
  Future<void> openSettings();
}

class GeolocatorLocationService implements LocationService {
  @override
  Future<LocationResult> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult(LocationStatus.serviceOff);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult(LocationStatus.deniedForever);
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult(LocationStatus.denied);
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low, // basta para el clima
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LocationResult(LocationStatus.ok,
          latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      return const LocationResult(LocationStatus.error);
    }
  }

  @override
  Future<void> openSettings() async {
    await Geolocator.openAppSettings();
  }
}
