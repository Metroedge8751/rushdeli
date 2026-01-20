// lib/services/google_maps_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:rush_deli/location.dart';

class GoogleMapsService {
  static const String _apiKey = 'AIzaSyD2P5DEunDRDuSBBHgH24wcE-SkDF_58qU';
  static const String _geocodingUrl = 'https://maps.googleapis.com/maps/api/geocode/json';
  static const Duration _requestTimeout = Duration(seconds: 10);

  /// Get location details from coordinates (Reverse Geocoding)
  static Future<Location?> getLocationFromCoordinates(
    double latitude,
    double longitude,
  ) async {
    try {
      final String url = '$_geocodingUrl?latlng=$latitude,$longitude&key=$_apiKey';
      
      final response = await http.get(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK' && data['results'].isNotEmpty) {
          final result = data['results'][0];
          final formattedAddress = result['formatted_address'] ?? 'Unknown Location';
          
          // Extract a shorter name if possible
          String shortName = formattedAddress;
          if (result['address_components'] != null && 
              (result['address_components'] as List).isNotEmpty) {
            // Try to get neighborhood or locality
            final components = result['address_components'] as List;
            for (var component in components) {
              final types = component['types'] as List;
              if (types.contains('neighborhood') || 
                  types.contains('locality') ||
                  types.contains('sublocality')) {
                shortName = component['long_name'];
                break;
              }
            }
          }
          
          return Location(
            id: 'current_${latitude}_$longitude',
            name: shortName,
            subtitle: formattedAddress,
            estimatedTime: '0 min',
            icon: LocationIcon.current,
            latitude: latitude,
            longitude: longitude,
          );
        } else if (data['status'] == 'ZERO_RESULTS') {
          // No results found
          return null;
        } else {
          print('❌ Geocoding API error: ${data['status']} - ${data['error_message'] ?? 'Unknown error'}');
          return null;
        }
      } else {
        print('❌ HTTP Error: ${response.statusCode} - ${response.reasonPhrase}');
        return null;
      }
    } catch (e) {
      print('❌ Exception in reverse geocoding: $e');
      return null;
    }
  }

  /// Get coordinates from address (Forward Geocoding)
  static Future<Map<String, double>?> getCoordinatesFromAddress(String address) async {
    try {
      final String url = '$_geocodingUrl?address=${Uri.encodeComponent(address)}&key=$_apiKey';
      
      final response = await http.get(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK' && data['results'].isNotEmpty) {
          final location = data['results'][0]['geometry']['location'];
          return {
            'latitude': location['lat'].toDouble(),
            'longitude': location['lng'].toDouble(),
          };
        } else {
          print('❌ Geocoding error: ${data['status']}');
          return null;
        }
      } else {
        print('❌ HTTP Error: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      print('❌ Exception in forward geocoding: $e');
      return null;
    }
  }

  /// Validate API key (optional utility)
  static Future<bool> validateApiKey() async {
    try {
      // Test with a simple geocoding request
      final String url = '$_geocodingUrl?address=Lusaka&key=$_apiKey';
      final response = await http.get(Uri.parse(url)).timeout(_requestTimeout);
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['status'] == 'OK';
      }
      return false;
    } catch (e) {
      print('❌ API key validation failed: $e');
      return false;
    }
  }
}