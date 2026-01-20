// lib/services/places_service.dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:rush_deli/location.dart';

class PlacesService {
  static const String _apiKey = 'AIzaSyD2P5DEunDRDuSBBHgH24wcE-SkDF_58qU';
  static const String _baseUrl = 'https://maps.googleapis.com/maps/api/place';
  static const Duration _requestTimeout = Duration(seconds: 10);

  Future<List<Location>> searchPlaces(String query) async {
    if (query.isEmpty) return [];

    try {
      final String url = '$_baseUrl/textsearch/json?query=$query&key=$_apiKey';
      final response = await http.get(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK') {
          final results = data['results'] as List;
          return _parseLocationResults(results);
        } else if (data['status'] == 'ZERO_RESULTS') {
          return [];
        } else {
          throw PlacesServiceException(
            'Places API error: ${data['status']} - ${data['error_message'] ?? 'Unknown error'}'
          );
        }
      } else {
        throw PlacesServiceException(
          'HTTP Error: ${response.statusCode} - ${response.reasonPhrase}'
        );
      }
    } catch (e) {
      if (e is PlacesServiceException) {
        rethrow;
      }
      throw PlacesServiceException('Failed to search places: ${e.toString()}');
    }
  }

  Future<Location?> getPlaceDetails(String placeId) async {
    if (placeId.isEmpty) {
      throw PlacesServiceException('Place ID cannot be empty');
    }

    try {
      final String url = '$_baseUrl/details/json?place_id=$placeId&fields=place_id,name,formatted_address,geometry&key=$_apiKey';
      final response = await http.get(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK') {
          final result = data['result'];
          return _parseLocationDetail(result);
        } else if (data['status'] == 'NOT_FOUND') {
          return null;
        } else {
          throw PlacesServiceException(
            'Place details API error: ${data['status']} - ${data['error_message'] ?? 'Unknown error'}'
          );
        }
      } else {
        throw PlacesServiceException(
          'HTTP Error: ${response.statusCode} - ${response.reasonPhrase}'
        );
      }
    } catch (e) {
      if (e is PlacesServiceException) {
        rethrow;
      }
      throw PlacesServiceException('Failed to fetch place details: ${e.toString()}');
    }
  }

  Future<List<Location>> getNearbyPlaces(double lat, double lng, {String? type, int radius = 2000}) async {
    try {
      String url = '$_baseUrl/nearbysearch/json?location=$lat,$lng&radius=$radius&key=$_apiKey';
      
      if (type != null && type.isNotEmpty) {
        url += '&type=$type';
      }
      
      final response = await http.get(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
      ).timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        if (data['status'] == 'OK') {
          final results = data['results'] as List;
          return _parseLocationResults(results);
        } else if (data['status'] == 'ZERO_RESULTS') {
          return [];
        } else {
          throw PlacesServiceException(
            'Nearby places API error: ${data['status']} - ${data['error_message'] ?? 'Unknown error'}'
          );
        }
      } else {
        throw PlacesServiceException(
          'HTTP Error: ${response.statusCode} - ${response.reasonPhrase}'
        );
      }
    } catch (e) {
      if (e is PlacesServiceException) {
        rethrow;
      }
      throw PlacesServiceException('Failed to fetch nearby places: ${e.toString()}');
    }
  }

  List<Location> _parseLocationResults(List results) {
  return results.map((result) {
    final name = result['name'] ?? 'Unknown Location';
    final address = result['formatted_address'] ?? result['vicinity'] ?? '';
    final placeId = result['place_id'] ?? '';
    
    final geometry = result['geometry'];
    final location = geometry?['location'];
    final lat = location?['lat']?.toDouble() ?? 0.0;
    final lng = location?['lng']?.toDouble() ?? 0.0;
    
    final types = result['types'] as List<dynamic>? ?? [];
    final icon = _getLocationIcon(types);

    return Location(
      id: placeId,
      name: name,
      subtitle: address,
      estimatedTime: '0 min',  // ✅ Changed from _calculateEstimatedTimeAsync
      icon: icon,
      latitude: lat,
      longitude: lng,
    );
  }).take(20).toList();
}

Location _parseLocationDetail(Map<String, dynamic> result) {
  final name = result['name'] ?? 'Unknown Location';
  final address = result['formatted_address'] ?? '';
  final placeId = result['place_id'] ?? '';
  
  final geometry = result['geometry'];
  final location = geometry?['location'];
  final lat = location?['lat']?.toDouble() ?? 0.0;
  final lng = location?['lng']?.toDouble() ?? 0.0;

  return Location(
    id: placeId,
    name: name,
    subtitle: address,
    estimatedTime: '0 min',  // ✅ Changed from _calculateEstimatedTimeAsync
    icon: LocationIcon.recent,
    latitude: lat,
    longitude: lng,
  );
}

  // REPLACE the _getLocationIcon method in your places_service.dart with this:

LocationIcon _getLocationIcon(List<dynamic> types) {
  // Convert types to lowercase strings for easier matching
  List<String> placeTypes = types.map((t) => t.toString().toLowerCase()).toList();
  
  // Priority order matters - check most specific types first
  
  // Hospitals & Medical
  if (placeTypes.any((type) => [
    'hospital', 
    'doctor', 
    'dentist', 
    'pharmacy', 
    'health',
    'physiotherapist'
  ].contains(type))) {
    return LocationIcon.hospital;
  }
  
  // Restaurants & Food
  if (placeTypes.any((type) => [
    'restaurant', 
    'food', 
    'cafe', 
    'bar',
    'meal_delivery',
    'meal_takeaway',
    'bakery'
  ].contains(type))) {
    return LocationIcon.restaurant;
  }
  
  // Shopping
  if (placeTypes.any((type) => [
    'shopping_mall', 
    'store', 
    'supermarket',
    'clothing_store',
    'shoe_store',
    'electronics_store',
    'furniture_store',
    'home_goods_store',
    'jewelry_store',
    'department_store',
    'convenience_store'
  ].contains(type))) {
    return LocationIcon.shopping;
  }
  
  // Schools & Education
  if (placeTypes.any((type) => [
    'school', 
    'university', 
    'library',
    'primary_school',
    'secondary_school',
    'college'
  ].contains(type))) {
    return LocationIcon.school;
  }
  
  // Gas Stations & Auto
  if (placeTypes.any((type) => [
    'gas_station',
    'car_repair',
    'car_wash',
    'car_dealer',
    'parking'
  ].contains(type))) {
    return LocationIcon.gas_station;
  }
  
  // Home & Lodging
  if (placeTypes.any((type) => [
    'lodging',
    'hotel',
    'motel',
    'real_estate_agency',
    'moving_company'
  ].contains(type))) {
    return LocationIcon.home;
  }
  
  // Work & Office
  if (placeTypes.any((type) => [
    'office',
    'lawyer',
    'accounting',
    'insurance_agency',
    'finance',
    'bank',
    'atm',
    'courthouse',
    'embassy',
    'local_government_office',
    'post_office'
  ].contains(type))) {
    return LocationIcon.work;
  }
  
  // Recreation & Entertainment (use favorite icon)
  if (placeTypes.any((type) => [
    'park',
    'amusement_park',
    'aquarium',
    'art_gallery',
    'casino',
    'movie_theater',
    'museum',
    'night_club',
    'stadium',
    'zoo',
    'gym',
    'spa',
    'beauty_salon',
    'hair_care'
  ].contains(type))) {
    return LocationIcon.favorite;
  }
  
  // Places of Worship
  if (placeTypes.any((type) => [
    'church',
    'mosque',
    'synagogue',
    'hindu_temple',
    'place_of_worship'
  ].contains(type))) {
    return LocationIcon.favorite; // Or add a new LocationIcon.church if you want
  }
  
  // Transportation Hubs
  if (placeTypes.any((type) => [
    'airport',
    'bus_station',
    'subway_station',
    'train_station',
    'transit_station',
    'taxi_stand'
  ].contains(type))) {
    return LocationIcon.recent; // Or add a new LocationIcon.transit
  }
  
  // Tourist Attractions
  if (placeTypes.any((type) => [
    'tourist_attraction',
    'point_of_interest',
    'establishment'
  ].contains(type))) {
    return LocationIcon.favorite;
  }
  
  // Default fallback
  return LocationIcon.recent;
}

  String _calculateEstimatedTimeAsync(double lat, double lng) {
    // Return placeholder - should be calculated with actual current location
    // This will be updated when current location is available
    return 'Calculating...';
  }

  /// Calculate estimated time with actual current location
  Future<String> calculateEstimatedTime(double destinationLat, double destinationLng) async {
    try {
      // Get current position
      Position? currentPosition = await _getCurrentPosition();
      
      if (currentPosition == null) {
        return 'Unknown';
      }

      // Calculate distance using haversine formula
      double distance = _calculateDistance(
        currentPosition.latitude,
        currentPosition.longitude,
        destinationLat,
        destinationLng,
      );

      // Convert distance to estimated time
      // Assume average speed of 30 km/h in city traffic
      double timeInHours = distance / 30.0;
      int timeInMinutes = (timeInHours * 60).round();
      
      if (timeInMinutes < 1) {
        return '< 1 min';
      } else if (timeInMinutes >= 60) {
        int hours = timeInMinutes ~/ 60;
        int remainingMinutes = timeInMinutes % 60;
        if (remainingMinutes == 0) {
          return '${hours}h';
        } else {
          return '${hours}h ${remainingMinutes}m';
        }
      } else {
        return '$timeInMinutes min';
      }
    } catch (e) {
      print('Error calculating estimated time: $e');
      return 'Unknown';
    }
  }

  Future<Position?> _getCurrentPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 5),
      );
    } catch (e) {
      print('Error getting current position: $e');
      return null;
    }
  }

  double _calculateDistance(double lat1, double lng1, double lat2, double lng2) {
    return Geolocator.distanceBetween(lat1, lng1, lat2, lng2) / 1000; // Convert to kilometers
  }

  /// Update estimated times for a list of locations
  Future<List<Location>> updateEstimatedTimes(List<Location> locations) async {
    Position? currentPosition = await _getCurrentPosition();
    
    if (currentPosition == null) {
      return locations; // Return unchanged if no current position
    }

    return locations.map((location) {
      double distance = _calculateDistance(
        currentPosition.latitude,
        currentPosition.longitude,
        location.latitude,
        location.longitude,
      );
      
      String estimatedTime = _formatEstimatedTime(distance);
      
      return Location(
        id: location.id,
        name: location.name,
        subtitle: location.subtitle,
        estimatedTime: estimatedTime,
        icon: location.icon,
        latitude: location.latitude,
        longitude: location.longitude,
      );
    }).toList();
  }

  String _formatEstimatedTime(double distanceInKm) {
    // Assume average speed of 30 km/h in city traffic
    double timeInHours = distanceInKm / 30.0;
    int timeInMinutes = (timeInHours * 60).round();
    
    if (timeInMinutes < 1) {
      return '< 1 min';
    } else if (timeInMinutes >= 60) {
      int hours = timeInMinutes ~/ 60;
      int remainingMinutes = timeInMinutes % 60;
      if (remainingMinutes == 0) {
        return '${hours}h';
      } else {
        return '${hours}h ${remainingMinutes}m';
      }
    } else {
      return '$timeInMinutes min';
    }
  }
}

/// Custom exception class for Places Service errors
class PlacesServiceException implements Exception {
  final String message;
  final String? errorCode;
  
  PlacesServiceException(this.message, {this.errorCode});
  
  @override
  String toString() => 'PlacesServiceException: $message';
}