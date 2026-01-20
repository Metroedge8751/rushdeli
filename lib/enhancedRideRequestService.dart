// lib/services/enhanced_ride_request_service.dart - FIXED VERSION

import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:math' as math;
import 'unified_notification_service.dart';

class EnhancedRideRequestService {
  static const int SEARCH_RADIUS_KM = 10;
  static const int REQUEST_TIMEOUT_SECONDS = 30;
  static const int MAX_DRIVERS_TO_NOTIFY = 5;
  
  // Create a new ride request from passenger
  static Future<String?> createRideRequest({
    required double pickupLat,
    required double pickupLng,
    required String pickupAddress,
    required double destLat,
    required double destLng,
    required String destAddress,
    required String userId,
    String? userName,
    String? userPhone,
    String? userImageBase64,
  }) async {
    try {
      print('📝 Creating ride request...');
      
      // Calculate estimates
      Map<String, dynamic> estimates = calculateEstimates(
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        destLat: destLat,
        destLng: destLng,
      );
      
      // Get user data from Firestore
      DocumentSnapshot userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .get();
      
      Map<String, dynamic> userData = userDoc.data() as Map<String, dynamic>? ?? {};
      
      // Create ride request document
      final requestData = {
        'userId': userId,
        'passengerName': userName ?? userData['name'] ?? 'Passenger',
        'passengerPhone': userPhone ?? userData['phone'] ?? '',
        'passengerImageBase64': userImageBase64 ?? userData['profileImageBase64'] ?? '',
        
        // Location data
        'pickupLocation': GeoPoint(pickupLat, pickupLng),
        'pickupAddress': pickupAddress,
        'destinationLocation': GeoPoint(destLat, destLng),
        'destinationAddress': destAddress,
        
        // Estimates
        'estimatedDistance': estimates['distance'],
        'estimatedDuration': estimates['duration'],
        'estimatedPrice': estimates['price'],
        
        // Status tracking
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'expiresAt': Timestamp.fromDate(
          DateTime.now().add(Duration(seconds: REQUEST_TIMEOUT_SECONDS))
        ),
        
        // Driver assignment
        'assignedDriverId': null,
        'assignedDriverName': null,
        'notifiedDriverIds': [],
        
        // Request metadata
        'requestVersion': '2.0',
        'platform': 'flutter',
      };
      
      // Add request to Firestore
      DocumentReference docRef = await FirebaseFirestore.instance
          .collection('ride_requests')
          .add(requestData);
      
      print('✅ Ride request created: ${docRef.id}');
      
      // CRITICAL: Wait a moment for Firestore to propagate
      await Future.delayed(Duration(milliseconds: 500));
      
      // Find and notify nearby drivers
      int driversNotified = await _findAndNotifyDrivers(
        requestId: docRef.id,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        pickupAddress: pickupAddress,
        destAddress: destAddress,
        distance: estimates['distance'],
        price: estimates['price'],
        passengerName: userName ?? userData['name'] ?? 'Passenger',
      );
      
      print('📊 Total drivers notified: $driversNotified');
      
      // Set up auto-timeout
      _setupRequestTimeout(docRef.id);
      
      return docRef.id;
      
    } catch (e) {
      print('❌ Error creating ride request: $e');
      print('Stack trace: ${StackTrace.current}');
      return null;
    }
  }
  
  // Find nearby drivers and add request to their queue
  static Future<int> _findAndNotifyDrivers({
    required String requestId,
    required double pickupLat,
    required double pickupLng,
    required String pickupAddress,
    required String destAddress,
    required double distance,
    required double price,
    required String passengerName,
  }) async {
    try {
      print('🔍 Finding nearby drivers...');
      print('   Pickup location: $pickupLat, $pickupLng');
      print('   Search radius: ${SEARCH_RADIUS_KM}km');
      
      // Query ALL online drivers first (no isAvailable filter initially)
      QuerySnapshot driversSnapshot = await FirebaseFirestore.instance
          .collection('drivers')
          .where('isOnline', isEqualTo: true)
          .get();
      
      print('📊 Found ${driversSnapshot.docs.length} online drivers in database');
      
      if (driversSnapshot.docs.isEmpty) {
        print('⚠️ No online drivers found in database');
        return 0;
      }
      
      // Log each driver's status for debugging
      for (var doc in driversSnapshot.docs) {
        var data = doc.data() as Map<String, dynamic>;
        print('   Driver ${doc.id}:');
        print('      - isOnline: ${data['isOnline']}');
        print('      - isAvailable: ${data['isAvailable']}');
        print('      - latitude: ${data['latitude']}');
        print('      - longitude: ${data['longitude']}');
        print('      - lastLocationUpdate: ${data['lastLocationUpdate']}');
      }
      
      // Calculate distance to each driver and filter
      List<Map<String, dynamic>> driversWithDistance = [];
      
      for (var doc in driversSnapshot.docs) {
        var data = doc.data() as Map<String, dynamic>;
        
        // Check if driver is available (not on a ride)
        bool isAvailable = data['isAvailable'] ?? true;
        if (!isAvailable) {
          print('   ⏭️  Skipping driver ${doc.id}: not available (on ride)');
          continue;
        }
        
        double? driverLat = data['latitude']?.toDouble();
        double? driverLng = data['longitude']?.toDouble();
        
        if (driverLat == null || driverLng == null) {
          print('   ⚠️  Driver ${doc.id} missing location data');
          continue;
        }
        
        double distanceToDriver = _calculateDistance(
          pickupLat, pickupLng,
          driverLat, driverLng,
        );
        
        print('   📏 Driver ${doc.id} is ${distanceToDriver.toStringAsFixed(2)}km away');
        
        if (distanceToDriver <= SEARCH_RADIUS_KM) {
          driversWithDistance.add({
            'driverId': doc.id,
            'distance': distanceToDriver,
            'data': data,
          });
          print('   ✅ Driver ${doc.id} is within range!');
        } else {
          print('   ❌ Driver ${doc.id} is outside ${SEARCH_RADIUS_KM}km radius');
        }
      }
      
      if (driversWithDistance.isEmpty) {
        print('⚠️ No drivers within ${SEARCH_RADIUS_KM}km radius');
        return 0;
      }
      
      // Sort by distance (closest first)
      driversWithDistance.sort((a, b) => 
        (a['distance'] as double).compareTo(b['distance'] as double)
      );
      
      // Take top N drivers
      List<Map<String, dynamic>> selectedDrivers = driversWithDistance
          .take(MAX_DRIVERS_TO_NOTIFY)
          .toList();
      
      print('✅ Selected ${selectedDrivers.length} drivers to notify');
      
      // Add request to each driver's incoming_requests subcollection
      List<String> notifiedDriverIds = [];
      int successCount = 0;
      
      for (var driver in selectedDrivers) {
        String driverId = driver['driverId'];
        
        try {
          print('📨 Notifying driver: $driverId');
          
          // Add to driver's incoming requests
          await FirebaseFirestore.instance
              .collection('drivers')
              .doc(driverId)
              .collection('incoming_requests')
              .doc(requestId)
              .set({
            'requestId': requestId,
            'distanceToPickup': driver['distance'],
            'receivedAt': FieldValue.serverTimestamp(),
            'status': 'pending',
            'expiresAt': Timestamp.fromDate(
              DateTime.now().add(Duration(seconds: REQUEST_TIMEOUT_SECONDS))
            ),
          });
          
          notifiedDriverIds.add(driverId);
          successCount++;
          print('   ✅ Request added to driver\'s queue');
          
          // Send push notification
          try {
            await UnifiedNotificationService.sendRideRequestToDriver(
              driverId: driverId,
              requestId: requestId,
              pickupAddress: pickupAddress,
              destinationAddress: destAddress,
              distance: distance,
              estimatedPrice: price,
              passengerName: passengerName,
            );
            print('   🔔 Push notification sent');
          } catch (e) {
            print('   ⚠️  Push notification failed: $e');
            // Don't fail the whole operation if notification fails
          }
          
        } catch (e) {
          print('   ❌ Error notifying driver $driverId: $e');
        }
      }
      
      // Update main request with notified drivers
      if (notifiedDriverIds.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('ride_requests')
            .doc(requestId)
            .update({
          'notifiedDriverIds': notifiedDriverIds,
          'notifiedAt': FieldValue.serverTimestamp(),
        });
      }
      
      print('📊 Successfully notified $successCount/${selectedDrivers.length} drivers');
      return successCount;
      
    } catch (e) {
      print('❌ Error finding/notifying drivers: $e');
      print('Stack trace: ${StackTrace.current}');
      return 0;
    }
  }
  
  // Driver accepts a ride request
  static Future<bool> acceptRideRequest(String requestId, String driverId) async {
    try {
      print('🚗 Driver $driverId accepting request $requestId...');
      
      DocumentReference requestRef = FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(requestId);
      
      // Use transaction to ensure atomic update
      return await FirebaseFirestore.instance.runTransaction((transaction) async {
        DocumentSnapshot requestSnap = await transaction.get(requestRef);
        
        if (!requestSnap.exists) {
          print('❌ Request does not exist');
          return false;
        }
        
        Map<String, dynamic> requestData = requestSnap.data() as Map<String, dynamic>;
        
        // Check if request is still available
        if (requestData['status'] != 'pending') {
          print('❌ Request already ${requestData['status']}');
          return false;
        }
        
        // Check if request has expired
        Timestamp expiresAt = requestData['expiresAt'];
        if (expiresAt.toDate().isBefore(DateTime.now())) {
          print('❌ Request has expired');
          transaction.update(requestRef, {'status': 'timeout'});
          return false;
        }
        
        // Get driver data INCLUDING profile image
        DocumentSnapshot driverSnap = await FirebaseFirestore.instance
            .collection('drivers')
            .doc(driverId)
            .get();
        
        if (!driverSnap.exists) {
          print('❌ Driver does not exist');
          return false;
        }
        
        Map<String, dynamic> driverData = driverSnap.data() as Map<String, dynamic>;
        
        // Update request - mark as accepted WITH driver image
        transaction.update(requestRef, {
          'status': 'accepted',
          'assignedDriverId': driverId,
          'assignedDriverName': driverData['name'] ?? 'Driver',
          'assignedDriverPhone': driverData['phone'] ?? '',
          'assignedDriverImageBase64': driverData['profileImageBase64'] ?? '',
          'assignedDriverVehicle': {
            'type': driverData['vehicleType'] ?? 'Car',
            'number': driverData['vehicleNumber'] ?? '',
          },
          'acceptedAt': FieldValue.serverTimestamp(),
        });
        
        // Update driver - mark as unavailable
        transaction.update(
          FirebaseFirestore.instance.collection('drivers').doc(driverId),
          {
            'isAvailable': false,
            'currentRideId': requestId,
            'lastAcceptedAt': FieldValue.serverTimestamp(),
          }
        );
        
        print('✅ Ride accepted successfully');
        
        // Send notification to passenger
        try {
          String passengerId = requestData['userId'];
          await UnifiedNotificationService.sendDriverAcceptedNotification(
            passengerId: passengerId,
            driverName: driverData['name'] ?? 'Your Driver',
            driverPhone: driverData['phone'] ?? '',
            vehicleInfo: '${driverData['vehicleType'] ?? 'Car'} - ${driverData['vehicleNumber'] ?? 'N/A'}',
            rideId: requestId,
          );
          print('🔔 Acceptance notification sent to passenger');
        } catch (e) {
          print('⚠️ Failed to send acceptance notification: $e');
        }
        
        return true;
      });
      
    } catch (e) {
      print('❌ Error accepting ride: $e');
      print('Stack trace: ${StackTrace.current}');
      return false;
    }
  }
  
  // Driver rejects a ride request
  static Future<void> rejectRideRequest(String requestId, String driverId) async {
    try {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .collection('incoming_requests')
          .doc(requestId)
          .delete();
      
      print('✅ Driver $driverId rejected request $requestId');
      
    } catch (e) {
      print('❌ Error rejecting ride: $e');
    }
  }
  
  // Set up automatic timeout for request
  static void _setupRequestTimeout(String requestId) {
    Timer(Duration(seconds: REQUEST_TIMEOUT_SECONDS), () async {
      try {
        DocumentSnapshot requestSnap = await FirebaseFirestore.instance
            .collection('ride_requests')
            .doc(requestId)
            .get();
        
        if (!requestSnap.exists) return;
        
        Map<String, dynamic> data = requestSnap.data() as Map<String, dynamic>;
        
        // If still pending, mark as timeout
        if (data['status'] == 'pending') {
          await FirebaseFirestore.instance
              .collection('ride_requests')
              .doc(requestId)
              .update({
            'status': 'timeout',
            'timeoutAt': FieldValue.serverTimestamp(),
          });
          
          print('⏱️ Request $requestId timed out');
          
          // Clean up from all drivers' incoming requests
          List<dynamic> notifiedDriverIds = data['notifiedDriverIds'] ?? [];
          for (String driverId in notifiedDriverIds) {
            await FirebaseFirestore.instance
                .collection('drivers')
                .doc(driverId)
                .collection('incoming_requests')
                .doc(requestId)
                .delete();
          }
        }
      } catch (e) {
        print('❌ Error handling timeout: $e');
      }
    });
  }
  
  // Calculate route estimates (PUBLIC METHOD)
  static Map<String, dynamic> calculateEstimates({
    required double pickupLat,
    required double pickupLng,
    required double destLat,
    required double destLng,
  }) {
    double distance = _calculateDistance(pickupLat, pickupLng, destLat, destLng);
    int duration = (distance * 3).round(); // ~3 min per km in traffic
    double basePrice = 25.0; // Base fare K25
    double pricePerKm = 15.0; // K15 per km
    double price = basePrice + (distance * pricePerKm);
    
    return {
      'distance': distance,
      'duration': duration,
      'price': price,
    };
  }
  
  // Calculate distance between two coordinates (Haversine formula)
  static double _calculateDistance(
    double lat1, double lon1,
    double lat2, double lon2,
  ) {
    const R = 6371; // Radius of Earth in km
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);
    
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degreesToRadians(lat1)) *
            math.cos(_degreesToRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }
  
  static double _degreesToRadians(double degrees) {
    return degrees * math.pi / 180;
  }
}