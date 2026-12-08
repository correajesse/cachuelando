import 'package:geolocator/geolocator.dart';

/// Ubicación actual del celular para "Cerca de ti". Si no hay permiso o el GPS está apagado,
/// la búsqueda usa el sector de la dirección del cliente (lat/lng guardados en el servidor).
class Here {
  static double? lat, lng;
  static String status = 'Según el sector de tu dirección';
  static bool get active => lat != null;

  /// Pide permiso (solo la primera vez) y lee la ubicación. Devuelve true si la obtuvo.
  static Future<bool> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        status = 'Activa la ubicación del celular para ver lo más cerca';
        return false;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        status = 'Sin permiso de ubicación: usamos el sector de tu dirección';
        return false;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)),
      );
      lat = p.latitude;
      lng = p.longitude;
      status = 'Cerca de tu ubicación actual';
      return true;
    } catch (_) {
      status = 'No pudimos leer tu ubicación: usamos el sector de tu dirección';
      return false;
    }
  }

  static Map<String, String> get query =>
      active ? {'lat': lat!.toStringAsFixed(5), 'lng': lng!.toStringAsFixed(5)} : {};
}
