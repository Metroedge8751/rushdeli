// lib/services/ride_tracking_service.dart
import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Service for tracking driver location during active rides
/// This shares live location with passengers for real-time tracking
class RideTrackingService {
  static StreamSubscription<Position>? _positionStream;
  static String? _activeRideId;
  static Timer? _heartbeatTimer;
  
  /// Start tracking location for a specific ride
  static Future<void> startTracking({
    required String rideId,
    required Function(Position) onLocationUpdate,
  }) async {
    print('📍 Starting ride tracking for: $rideId');
    
    _activeRideId = rideId;
    
    // Stop any existing tracking
    await stopTracking(rideId);
    
    try {
      // Get initial position
      Position initialPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      );
      
      // Update immediately
      await _updateLocationInFirestore(rideId, initialPosition);
      onLocationUpdate(initialPosition);
      
      // Start continuous tracking
      const LocationSettings settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5, // Update every 5 meters (more frequent for active rides)
        timeLimit: Duration(seconds: 30),
      );
      
      _positionStream = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
        (Position position) async {
          print('📍 Location update: ${position.latitude}, ${position.longitude}');
          
          // Update Firestore with new location
          await _updateLocationInFirestore(rideId, position);
          
          // Callback to UI
          onLocationUpdate(position);
        },
        onError: (error) {
          print('❌ Location stream error: $error');
        },
      );
      
      // Start heartbeat to ensure we're updating even if not moving much
      _startHeartbeat(rideId);
      
      print('✅ Ride tracking started successfully');
      
    } catch (e) {
      print('❌ Error starting ride tracking: $e');
    }
  }
  
  /// Update location in Firestore for passenger to see
  static Future<void> _updateLocationInFirestore(
    String rideId,
    Position position,
  ) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      
      // Update ride document with driver's current location
      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(rideId)
          .update({
        'driverCurrentLocation': GeoPoint(
          position.latitude,
          position.longitude,
        ),
        'driverLastLocationUpdate': FieldValue.serverTimestamp(),
        'driverSpeed': position.speed, // m/s
        'driverHeading': position.heading, // degrees
      });
      
      // Also update driver's main document
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'lastLocationUpdate': FieldValue.serverTimestamp(),
      });
      
    } catch (e) {
      print('❌ Error updating location in Firestore: $e');
    }
  }
  
  /// Heartbeat to ensure regular updates even when stationary
  static void _startHeartbeat(String rideId) {
    _heartbeatTimer?.cancel();
    
    _heartbeatTimer = Timer.periodic(Duration(seconds: 15), (timer) async {
      if (_activeRideId != rideId) {
        timer.cancel();
        return;
      }
      
      try {
        Position position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        );
        
        await _updateLocationInFirestore(rideId, position);
        print('💓 Heartbeat update sent');
        
      } catch (e) {
        print('⚠️ Heartbeat update failed: $e');
      }
    });
  }
  
  /// Stop tracking when ride ends
  static Future<void> stopTracking(String rideId) async {
    print('⏹️ Stopping ride tracking for: $rideId');
    
    _positionStream?.cancel();
    _positionStream = null;
    
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    
    if (_activeRideId == rideId) {
      _activeRideId = null;
    }
    
    // Clean up driver location from ride document
    try {
      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(rideId)
          .update({
        'driverCurrentLocation': null,
        'trackingStoppedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      print('⚠️ Error cleaning up tracking: $e');
    }
  }
  
  /// Calculate ETA based on current position and destination
  static Future<Map<String, dynamic>?> calculateETA({
    required Position currentPosition,
    required GeoPoint destination,
  }) async {
    try {
      double distance = _calculateDistance(
        currentPosition.latitude,
        currentPosition.longitude,
        destination.latitude,
        destination.longitude,
      );
      
      // Estimate time based on average city speed (30 km/h)
      // and current speed if available
      double avgSpeedKmh = 30.0;
      
      if (currentPosition.speed > 0) {
        // Convert m/s to km/h
        double currentSpeedKmh = currentPosition.speed * 3.6;
        // Blend current speed with average (70% current, 30% average)
        avgSpeedKmh = (currentSpeedKmh * 0.7) + (avgSpeedKmh * 0.3);
      }
      
      int etaMinutes = ((distance / avgSpeedKmh) * 60).round();
      
      return {
        'distance_km': distance,
        'eta_minutes': etaMinutes,
        'current_speed_kmh': currentPosition.speed * 3.6,
      };
      
    } catch (e) {
      print('❌ Error calculating ETA: $e');
      return null;
    }
  }
  
  /// Calculate distance between two points (Haversine formula)
  static double _calculateDistance(
    double lat1, double lon1,
    double lat2, double lon2,
  ) {
    const R = 6371; // Earth radius in km
    
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);
    
    final a = (dLat / 2).sin() * (dLat / 2).sin() +
        lat1.toRadians().cos() * lat2.toRadians().cos() *
        (dLon / 2).sin() * (dLon / 2).sin();
    
    final c = 2 * (a.sqrt()).atan2((1 - a).sqrt());
    
    return R * c;
  }
  
  static double _degreesToRadians(double degrees) {
    return degrees * (3.14159265359 / 180);
  }
}

// Extension helpers
extension on double {
  double toRadians() => this * (3.14159265359 / 180);
  double sin() {
    // Use Taylor series for sin approximation
    double x = this;
    double sum = x;
    double term = x;
    for (int i = 1; i < 10; i++) {
      term *= -x * x / ((2 * i) * (2 * i + 1));
      sum += term;
    }
    return sum;
  }
  double cos() {
    // Use Taylor series for cos approximation
    double x = this;
    double sum = 1.0;
    double term = 1.0;
    for (int i = 1; i < 10; i++) {
      term *= -x * x / ((2 * i - 1) * (2 * i));
      sum += term;
    }
    return sum;
  }
  double sqrt() {
    if (this < 0) return double.nan;
    if (this == 0) return 0;
    
    // Newton's method
    double guess = this / 2;
    for (int i = 0; i < 10; i++) {
      guess = (guess + this / guess) / 2;
    }
    return guess;
  }
  double atan2(double other) {
    // Simplified atan2 approximation
    if (other == 0) return this > 0 ? 1.5708 : -1.5708;
    double ratio = this / other;
    return ratio / (1 + 0.28 * ratio * ratio);
  }
}