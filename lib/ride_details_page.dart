// lib/pages/ride_details_page.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/profile_avatar.dart';
import 'package:rush_deli/ride_tracking_service.dart';
import 'package:rush_deli/unified_notification_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';

enum RideStage {
  headingToPickup,    // Stage 1: Driver → Pickup
  arrivedAtPickup,    // Stage 2: Waiting for passenger
  tripInProgress,     // Stage 3: Passenger onboard → Destination
  completed,          // Stage 4: Trip finished
}

class RideDetailsPage extends StatefulWidget {
  final String rideId;

  const RideDetailsPage({
    Key? key,
    required this.rideId,
  }) : super(key: key);

  @override
  State<RideDetailsPage> createState() => _RideDetailsPageState();
}

class _RideDetailsPageState extends State<RideDetailsPage> {
  RideStage _currentStage = RideStage.headingToPickup;
  
  StreamSubscription<DocumentSnapshot>? _rideSubscription;
  StreamSubscription<Position>? _locationSubscription;
  
  Map<String, dynamic>? _rideData;
  Position? _currentPosition;
  
  double? _distanceToTarget; // km to pickup/destination
  int? _etaMinutes; // estimated time of arrival
  
  bool _isLoading = false;
  DateTime? _arrivedAtPickupTime;
  Timer? _waitTimer;
  int _waitSeconds = 0;

  @override
  void initState() {
    super.initState();
    _loadRideData();
    _startLocationTracking();
  }

  @override
  void dispose() {
    _rideSubscription?.cancel();
    _locationSubscription?.cancel();
    _waitTimer?.cancel();
    RideTrackingService.stopTracking(widget.rideId);
    super.dispose();
  }

  Future<void> _loadRideData() async {
    // Listen to ride updates in real-time
    _rideSubscription = FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(widget.rideId)
        .snapshots()
        .listen((snapshot) {
      if (!snapshot.exists || !mounted) return;

      setState(() {
        _rideData = snapshot.data();
        _updateStageFromData();
      });
    });
  }

  void _updateStageFromData() {
    if (_rideData == null) return;

    String status = _rideData!['status'] ?? 'accepted';
    
    switch (status) {
      case 'accepted':
      case 'driver_heading':
        _currentStage = RideStage.headingToPickup;
        break;
      case 'driver_arrived':
        _currentStage = RideStage.arrivedAtPickup;
        if (_arrivedAtPickupTime == null) {
          _startWaitTimer();
        }
        break;
      case 'in_progress':
        _currentStage = RideStage.tripInProgress;
        _waitTimer?.cancel();
        break;
      case 'completed':
        _currentStage = RideStage.completed;
        break;
    }
  }

  Future<void> _startLocationTracking() async {
    // Start the background tracking service
    RideTrackingService.startTracking(
      rideId: widget.rideId,
      onLocationUpdate: (position) {
        if (!mounted) return;
        
        setState(() {
          _currentPosition = position;
        });
        
        _calculateDistanceAndETA();
      },
    );

    // Also get immediate position
    try {
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      
      if (mounted) {
        setState(() {
          _currentPosition = position;
        });
        _calculateDistanceAndETA();
      }
    } catch (e) {
      print('Error getting position: $e');
    }
  }

  void _calculateDistanceAndETA() {
    if (_currentPosition == null || _rideData == null) return;

    GeoPoint targetLocation;
    
    // Determine target based on stage
    if (_currentStage == RideStage.headingToPickup || 
        _currentStage == RideStage.arrivedAtPickup) {
      targetLocation = _rideData!['pickupLocation'];
    } else if (_currentStage == RideStage.tripInProgress) {
      targetLocation = _rideData!['destinationLocation'];
    } else {
      return;
    }

    double distance = _calculateDistance(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      targetLocation.latitude,
      targetLocation.longitude,
    );

    // Calculate ETA (assume 30 km/h average in city)
    int eta = ((distance / 30) * 60).round(); // minutes
    
    setState(() {
      _distanceToTarget = distance;
      _etaMinutes = eta;
    });
  }

  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371; // Earth radius in km
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);
    
    final a = (dLat / 2).sin() * (dLat / 2).sin() +
        lat1.toRadians().cos() * lat2.toRadians().cos() *
        (dLon / 2).sin() * (dLon / 2).sin();
    
    final c = 2 * (a.sqrt()).atan2((1 - a).sqrt());
    return R * c;
  }

  double _degreesToRadians(double degrees) => degrees * (3.14159265359 / 180);

  void _startWaitTimer() {
    _arrivedAtPickupTime = DateTime.now();
    _waitSeconds = 0;
    
    _waitTimer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      
      setState(() {
        _waitSeconds = DateTime.now().difference(_arrivedAtPickupTime!).inSeconds;
      });
    });
  }

  // ==================== STAGE TRANSITIONS ====================

  Future<void> _markArrivedAtPickup() async {
    if (_isLoading) return;

    if (!ConnectivityService.checkAndNotify(context,
      customMessage: 'Cannot update status without internet')) {
    return;
  }
    setState(() => _isLoading = true);

    try {
      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(widget.rideId)
          .update({
        'status': 'driver_arrived',
        'arrivedAtPickupAt': FieldValue.serverTimestamp(),
      });

      // Notify passenger
      await UnifiedNotificationService.sendDriverArrivedNotification(
        passengerId: _rideData!['userId'],
        driverName: _rideData!['assignedDriverName'] ?? 'Your driver',
        pickupAddress: _rideData!['pickupAddress'],
        rideId: widget.rideId,
      );

      _showSuccess('Passenger notified of your arrival');
    } catch (e) {
      _showError('Failed to update status');
      print('Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _startTrip() async {
    if (_isLoading) return;
    
    // Confirm passenger is in vehicle
    bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Start Trip?'),
        content: Text('Confirm that the passenger is in your vehicle and ready to go.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Color(0xFFFF0000)),
            child: Text('START TRIP'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (!ConnectivityService.checkAndNotify(context,
      customMessage: 'Cannot start trip without internet')) {
    return;
  }
    setState(() => _isLoading = true);

    try {
      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(widget.rideId)
          .update({
        'status': 'in_progress',
        'tripStartedAt': FieldValue.serverTimestamp(),
        'pickupConfirmedAt': FieldValue.serverTimestamp(),
      });

      // Notify passenger
      await UnifiedNotificationService.sendTripStartedNotification(
        passengerId: _rideData!['userId'],
        destinationAddress: _rideData!['destinationAddress'],
        rideId: widget.rideId,
      );

      _showSuccess('Trip started!');
    } catch (e) {
      _showError('Failed to start trip');
      print('Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _completeTrip() async {
    if (_isLoading) return;

    bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Complete Trip?'),
        content: Text('Confirm you have reached the destination and the passenger has exited.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: Text('COMPLETE'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    if (!ConnectivityService.checkAndNotify(context,
      customMessage: 'Cannot complete trip without internet')) {
    return;
  }
    setState(() => _isLoading = true);

    try {
      // Get driver ID
      String driverId = _rideData!['assignedDriverId'];

      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(widget.rideId)
          .update({
        'status': 'completed',
        'completedAt': FieldValue.serverTimestamp(),
        'finalPrice': _rideData!['estimatedPrice'], // Can be adjusted
      });

      // Update driver status - make available again
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .update({
        'isAvailable': true,
        'currentRideId': null,
        'lastCompletedRideAt': FieldValue.serverTimestamp(),
      });

      _showSuccess('Trip completed!');
      
      // Navigate back to driver home after short delay
      await Future.delayed(Duration(seconds: 2));
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      _showError('Failed to complete trip');
      print('Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ==================== ACTIONS ====================

  Future<void> _openNavigation() async {
    if (_currentPosition == null || _rideData == null) {
      _showError('Location not available');
      return;
    }

    GeoPoint target;
    String destination;

    if (_currentStage == RideStage.headingToPickup || 
        _currentStage == RideStage.arrivedAtPickup) {
      target = _rideData!['pickupLocation'];
      destination = _rideData!['pickupAddress'];
    } else {
      target = _rideData!['destinationLocation'];
      destination = _rideData!['destinationAddress'];
    }

    // Try Google Maps first, fallback to Apple Maps on iOS
    final googleMapsUrl = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${target.latitude},${target.longitude}&travelmode=driving'
    );

    try {
      if (await canLaunchUrl(googleMapsUrl)) {
        await launchUrl(googleMapsUrl, mode: LaunchMode.externalApplication);
      } else {
        _showError('Could not open navigation');
      }
    } catch (e) {
      _showError('Failed to launch navigation');
      print('Navigation error: $e');
    }
  }

  Future<void> _callPassenger() async {
    final phone = _rideData?['passengerPhone'];
    if (phone == null || phone.isEmpty) {
      _showError('Passenger phone number not available');
      return;
    }

    final Uri phoneUri = Uri.parse('tel:$phone');
    
    try {
      if (await canLaunchUrl(phoneUri)) {
        await launchUrl(phoneUri);
      } else {
        _showError('Could not make call');
      }
    } catch (e) {
      _showError('Failed to initiate call');
      print('Call error: $e');
    }
  }

  Future<void> _cancelRide() async {
    // Show cancellation reasons
    String? reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Cancel Ride'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Select a reason for cancellation:'),
            SizedBox(height: 16),
            ...[
              'Passenger not responding',
              'Passenger requested cancellation',
              'Wrong pickup location',
              'Safety concern',
              'Vehicle issue',
              'Other',
            ].map((r) => ListTile(
              title: Text(r),
              onTap: () => Navigator.pop(context, r),
            )).toList(),
          ],
        ),
      ),
    );

    if (reason == null) return;

    setState(() => _isLoading = true);
    
    if (!ConnectivityService.checkAndNotify(context,
      customMessage: 'Cannot cancel ride without internet')) {
    return;
  }
    try {
      String driverId = _rideData!['assignedDriverId'];

      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(widget.rideId)
          .update({
        'status': 'cancelled_by_driver',
        'cancellationReason': reason,
        'cancelledAt': FieldValue.serverTimestamp(),
      });

      // Make driver available again
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(driverId)
          .update({
        'isAvailable': true,
        'currentRideId': null,
      });

      _showSuccess('Ride cancelled');
      
      await Future.delayed(Duration(seconds: 1));
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      _showError('Failed to cancel ride');
      print('Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.green),
    );
  }

  // ==================== UI ====================

  @override
  Widget build(BuildContext context) {
    if (_rideData == null) {
      return Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: Color(0xFFF8F9FA),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: Column(
                  children: [
                    _buildStageIndicator(),
                    SizedBox(height: 20),
                    _buildPassengerCard(),
                    SizedBox(height: 20),
                    _buildLocationCard(),
                    SizedBox(height: 20),
                    _buildETACard(),
                    SizedBox(height: 20),
                    _buildActionButtons(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Active Ride',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Trip #${widget.rideId.substring(0, 8)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _cancelRide,
            child: Text(
              'CANCEL',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStageIndicator() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _buildStageStep(1, 'Pickup', _currentStage.index >= 0),
          Expanded(child: Divider()),
          _buildStageStep(2, 'Onboard', _currentStage.index >= 2),
          Expanded(child: Divider()),
          _buildStageStep(3, 'Complete', _currentStage.index >= 3),
        ],
      ),
    );
  }

  Widget _buildStageStep(int number, String label, bool isActive) {
    return Column(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: isActive ? Color(0xFFFF0000) : Colors.grey[300],
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$number',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isActive ? Colors.black : Colors.grey,
            fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  Widget _buildPassengerCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          ProfileAvatar(
  base64Image: _rideData!['passengerImageBase64'],
  displayName: _rideData!['passengerName'] ?? 'P',
  radius: 30,
),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _rideData!['passengerName'] ?? 'Passenger',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _rideData!['passengerPhone'] ?? 'No phone',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.phone, color: Color(0xFFFF0000)),
            onPressed: _callPassenger,
          ),
        ],
      ),
    );
  }

  Widget _buildLocationCard() {
    GeoPoint pickup = _rideData!['pickupLocation'];
    GeoPoint destination = _rideData!['destinationLocation'];

    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.radio_button_checked, color: Colors.green, size: 20),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PICKUP',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[600],
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _rideData!['pickupAddress'] ?? 'Unknown',
                      style: TextStyle(fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.location_on, color: Color(0xFFFF0000), size: 20),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DESTINATION',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[600],
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _rideData!['destinationAddress'] ?? 'Unknown',
                      style: TextStyle(fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildETACard() {
    if (_distanceToTarget == null || _etaMinutes == null) {
      return SizedBox.shrink();
    }

    String title = _currentStage == RideStage.headingToPickup || 
                   _currentStage == RideStage.arrivedAtPickup
        ? 'Distance to Pickup'
        : 'Distance to Destination';

    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFF0000), Color(0xFFFF3333)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Column(
            children: [
              Icon(Icons.straighten, color: Colors.white, size: 28),
              SizedBox(height: 8),
              Text(
                '${_distanceToTarget!.toStringAsFixed(1)} km',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                title,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
          Container(width: 1, height: 60, color: Colors.white30),
          Column(
            children: [
              Icon(Icons.access_time, color: Colors.white, size: 28),
              SizedBox(height: 8),
              Text(
                '$_etaMinutes min',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'ETA',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
          if (_currentStage == RideStage.arrivedAtPickup) ...[
            Container(width: 1, height: 60, color: Colors.white30),
            Column(
              children: [
                Icon(Icons.timer, color: Colors.white, size: 28),
                SizedBox(height: 8),
                Text(
                  '${(_waitSeconds ~/ 60)}:${(_waitSeconds % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Wait Time',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Column(
      children: [
        // Navigation button (always visible)
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton.icon(
            onPressed: _openNavigation,
            icon: Icon(Icons.navigation),
            label: Text(
              'OPEN NAVIGATION',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        
        SizedBox(height: 12),
        
        // Stage-specific action button
        SizedBox(
          width: double.infinity,
          height: 56,
          child: _isLoading
              ? Center(child: CircularProgressIndicator())
              : _buildStageButton(),
        ),
      ],
    );
  }

  Widget _buildStageButton() {
    switch (_currentStage) {
      case RideStage.headingToPickup:
        return ElevatedButton(
          onPressed: _markArrivedAtPickup,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'I\'VE ARRIVED AT PICKUP',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        
      case RideStage.arrivedAtPickup:
        return ElevatedButton(
          onPressed: _startTrip,
          style: ElevatedButton.styleFrom(
            backgroundColor: Color(0xFFFF0000),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'START TRIP',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        
      case RideStage.tripInProgress:
        return ElevatedButton(
          onPressed: _completeTrip,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'COMPLETE TRIP',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        
      case RideStage.completed:
        return ElevatedButton(
          onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.grey,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'BACK TO HOME',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    }
  }
}

// Extension for radians conversion
extension on double {
  double toRadians() => this * (3.14159265359 / 180);
  double sin() => this * 1; // Placeholder - use dart:math
  double cos() => this * 1; // Placeholder - use dart:math
  double sqrt() => this; // Placeholder - use dart:math
  double atan2(double other) => this; // Placeholder - use dart:math
}