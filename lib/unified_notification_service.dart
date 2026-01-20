import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';

class UnifiedNotificationService {
  static const String _oneSignalAppId = '59964e6c-dda7-408d-8537-418d242d723a';
  static const String _oneSignalRestApiKey = 'os_v2_app_lgle43g5u5ai3bjxiggsillshjhseawtv7cuqc4u54okm6ms6wmqv7j3nqlj6ttkhiddyshh7fdaaktr6z24jksaydjcxarv2h3l27y';
  static const String _apiUrl = 'https://onesignal.com/api/v1/notifications';

  // ==================== DRIVER NOTIFICATIONS ====================
  
  /// Send notification to driver when new ride request is available
  /// INDUSTRY STANDARD: Include action buttons for quick accept/decline
  static Future<bool> sendRideRequestToDriver({
    required String driverId,
    required String requestId,
    required String pickupAddress,
    required String destinationAddress,
    required double distance,
    required double estimatedPrice,
    required String passengerName,
  }) async {
    try {
      print('📤 Sending ride request notification to driver: $driverId');
      
      final playerId = await _getDriverPlayerId(driverId);
      if (playerId == null) {
        print('❌ No player ID found for driver: $driverId');
        return false;
      }

      final notification = {
        'app_id': _oneSignalAppId,
        'include_player_ids': [playerId],
        'headings': {'en': '🚗 New Ride Request!'},
        'contents': {
          'en': '$passengerName needs a ride\n'
                'From: $pickupAddress\n'
                'To: $destinationAddress\n'
                '${distance.toStringAsFixed(1)}km • K${estimatedPrice.toStringAsFixed(0)}'
        },
        'data': {
          'type': 'new_ride_request',
          'request_id': requestId,
          'pickup_address': pickupAddress,
          'destination_address': destinationAddress,
          'distance': distance.toString(),
          'price': estimatedPrice.toString(),
          'passenger_name': passengerName,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        'priority': 10,
        'android': {
          'priority': 10,
          'sound': 'default',
          'channel_id': 'ride_requests',
        },
        'ios': {
          'sound': 'default',
          'badge_type': 'Increase',
          'badge_count': 1,
        },
        // FIXED: Proper action buttons configuration
        'buttons': [
          {
            'id': 'accept',
            'text': 'Accept',
            'icon': 'ic_menu_share'
          },
          {
            'id': 'decline',
            'text': 'Decline',
            'icon': 'ic_menu_close_clear_cancel'
          }
        ],
        // CRITICAL: Enable interactive notifications
        'ios_category': 'ride_request_category',
        'android_group': 'ride_requests',
      };

      final response = await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $_oneSignalRestApiKey',
        },
        body: jsonEncode(notification),
      );

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        print('✅ Ride request notification sent successfully');
        print('   Notification ID: ${responseData['id']}');
        print('   Recipients: ${responseData['recipients']}');
        
        await _logNotification(
          recipientId: driverId,
          type: 'new_ride_request',
          requestId: requestId,
          notificationId: responseData['id'],
        );
        
        return true;
      } else {
        print('❌ Failed to send notification: ${response.statusCode}');
        print('   Response: ${response.body}');
        return false;
      }
    } catch (e) {
      print('❌ Exception sending ride request notification: $e');
      return false;
    }
  }

  // ==================== PASSENGER NOTIFICATIONS ====================
  
  /// Notify passenger that driver accepted their request
  static Future<bool> sendDriverAcceptedNotification({
    required String passengerId,
    required String driverName,
    required String driverPhone,
    required String vehicleInfo,
    required String rideId,
  }) async {
    try {
      print('📤 Sending driver accepted notification to passenger: $passengerId');
      
      final playerId = await _getPassengerPlayerId(passengerId);
      if (playerId == null) {
        print('❌ No player ID found for passenger: $passengerId');
        return false;
      }

      final notification = {
        'app_id': _oneSignalAppId,
        'include_player_ids': [playerId],
        'headings': {'en': '✅ Driver Found!'},
        'contents': {
          'en': '$driverName is on the way\n'
                'Vehicle: $vehicleInfo\n'
                'Phone: $driverPhone'
        },
        'data': {
          'type': 'driver_accepted',
          'ride_id': rideId,
          'driver_name': driverName,
          'driver_phone': driverPhone,
          'vehicle_info': vehicleInfo,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        'priority': 10,
        'android': {
          'priority': 10,
          'sound': 'default',
        },
        'ios': {
          'sound': 'default',
        },
      };

      final response = await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $_oneSignalRestApiKey',
        },
        body: jsonEncode(notification),
      );

      if (response.statusCode == 200) {
        print('✅ Driver accepted notification sent');
        return true;
      } else {
        print('❌ Failed: ${response.body}');
        return false;
      }
    } catch (e) {
      print('❌ Exception: $e');
      return false;
    }
  }

  /// Notify passenger that driver has arrived
  static Future<bool> sendDriverArrivedNotification({
    required String passengerId,
    required String driverName,
    required String pickupAddress,
    required String rideId,
  }) async {
    try {
      final playerId = await _getPassengerPlayerId(passengerId);
      if (playerId == null) return false;

      final notification = {
        'app_id': _oneSignalAppId,
        'include_player_ids': [playerId],
        'headings': {'en': '📍 Your driver has arrived!'},
        'contents': {
          'en': '$driverName is waiting at $pickupAddress. Please come out to meet your driver.'
        },
        'data': {
          'type': 'driver_arrived',
          'ride_id': rideId,
          'driver_name': driverName,
          'pickup_address': pickupAddress,
        },
        'priority': 10,
      };

      final response = await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $_oneSignalRestApiKey',
        },
        body: jsonEncode(notification),
      );

      return response.statusCode == 200;
    } catch (e) {
      print('❌ Exception: $e');
      return false;
    }
  }

  /// Notify passenger that trip has started
  static Future<bool> sendTripStartedNotification({
    required String passengerId,
    required String destinationAddress,
    required String rideId,
  }) async {
    try {
      final playerId = await _getPassengerPlayerId(passengerId);
      if (playerId == null) return false;

      final notification = {
        'app_id': _oneSignalAppId,
        'include_player_ids': [playerId],
        'headings': {'en': '🚗 Trip Started'},
        'contents': {
          'en': 'Your ride to $destinationAddress has started. Have a safe journey!'
        },
        'data': {
          'type': 'trip_started',
          'ride_id': rideId,
        },
      };

      final response = await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $_oneSignalRestApiKey',
        },
        body: jsonEncode(notification),
      );

      return response.statusCode == 200;
    } catch (e) {
      print('❌ Exception: $e');
      return false;
    }
  }

  // ==================== HELPER METHODS ====================
  
  static Future<String?> _getDriverPlayerId(String driverId) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .get();
      
      if (!doc.exists) return null;
      
      final data = doc.data();
      return data?['oneSignalPlayerId'] ?? data?['pushSubscriptionId'];
    } catch (e) {
      print('❌ Error getting driver player ID: $e');
      return null;
    }
  }

  static Future<String?> _getPassengerPlayerId(String passengerId) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(passengerId)
          .get();
      
      if (!doc.exists) return null;
      
      final data = doc.data();
      return data?['oneSignalPlayerId'] ?? data?['pushSubscriptionId'];
    } catch (e) {
      print('❌ Error getting passenger player ID: $e');
      return null;
    }
  }

  static Future<void> _logNotification({
    required String recipientId,
    required String type,
    required String requestId,
    String? notificationId,
  }) async {
    try {
      await FirebaseFirestore.instance.collection('notification_logs').add({
        'recipientId': recipientId,
        'type': type,
        'requestId': requestId,
        'notificationId': notificationId,
        'sentAt': FieldValue.serverTimestamp(),
        'platform': 'onesignal',
      });
    } catch (e) {
      print('❌ Error logging notification: $e');
    }
  }

  // ==================== ADMIN NOTIFICATIONS ====================
  
  static Future<void> sendAdminNotification({
    required String title,
    required String message,
    Map<String, dynamic>? data,
  }) async {
    try {
      final playerIds = await _getAdminPlayerIds();
      if (playerIds.isEmpty) return;

      final notification = {
        'app_id': _oneSignalAppId,
        'include_player_ids': playerIds,
        'headings': {'en': title},
        'contents': {'en': message},
        'data': data ?? {},
      };

      await http.post(
        Uri.parse(_apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Basic $_oneSignalRestApiKey',
        },
        body: jsonEncode(notification),
      );
    } catch (e) {
      print('❌ Error sending admin notification: $e');
    }
  }

  static Future<List<String>> _getAdminPlayerIds() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('admin_devices')
          .get();
      
      return snapshot.docs
          .map((doc) => doc.data()['playerId'] as String)
          .where((id) => id.isNotEmpty)
          .toList();
    } catch (e) {
      print('❌ Error getting admin IDs: $e');
      return [];
    }
  }
}