// lib/pages/passenger_tracking_page.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';

class PassengerTrackingPage extends StatefulWidget {
  final String rideId;

  const PassengerTrackingPage({
    Key? key,
    required this.rideId,
  }) : super(key: key);

  @override
  State<PassengerTrackingPage> createState() => _PassengerTrackingPageState();
}

class _PassengerTrackingPageState extends State<PassengerTrackingPage> {
  StreamSubscription<DocumentSnapshot>? _rideSubscription;
  Map<String, dynamic>? _rideData;
  
  GeoPoint? _driverLocation;
  DateTime? _lastLocationUpdate;
  
  double? _distanceToYou;
  int? _etaMinutes;
  
  Timer? _etaUpdateTimer;

  @override
  void initState() {
    super.initState();
    _loadRideData();
    _startETAUpdates();
  }

  @override
  void dispose() {
    _rideSubscription?.cancel();
    _etaUpdateTimer?.cancel();
    super.dispose();
  }

  void _loadRideData() {
    _rideSubscription = FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(widget.rideId)
        .snapshots()
        .listen((snapshot) {
      if (!snapshot.exists || !mounted) return;

      setState(() {
        _rideData = snapshot.data();
        _driverLocation = _rideData?['driverCurrentLocation'];
        
        if (_rideData?['driverLastLocationUpdate'] != null) {
          _lastLocationUpdate = (_rideData!['driverLastLocationUpdate'] as Timestamp).toDate();
        }
        
        _calculateDistanceAndETA();
      });
    });
  }

  void _startETAUpdates() {
    // Recalculate ETA every 10 seconds
    _etaUpdateTimer = Timer.periodic(Duration(seconds: 10), (timer) {
      if (mounted) {
        _calculateDistanceAndETA();
      }
    });
  }

  void _calculateDistanceAndETA() {
    if (_driverLocation == null || _rideData == null) return;

    GeoPoint yourLocation;
    
    // Determine which location to compare against based on ride status
    String status = _rideData!['status'] ?? 'accepted';
    if (status == 'accepted' || status == 'driver_heading' || status == 'driver_arrived') {
      yourLocation = _rideData!['pickupLocation'];
    } else {
      yourLocation = _rideData!['destinationLocation'];
    }

    double distance = _calculateDistance(
      _driverLocation!.latitude,
      _driverLocation!.longitude,
      yourLocation.latitude,
      yourLocation.longitude,
    );

    // Calculate ETA (assume 30 km/h average)
    int eta = ((distance / 30) * 60).round();

    setState(() {
      _distanceToYou = distance;
      _etaMinutes = eta;
    });
  }

  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371;
    final dLat = _degreesToRadians(lat2 - lat1);
    final dLon = _degreesToRadians(lon2 - lon1);
    
    final a = (dLat / 2).sin() * (dLat / 2).sin() +
        lat1.toRadians().cos() * lat2.toRadians().cos() *
        (dLon / 2).sin() * (dLon / 2).sin();
    
    final c = 2 * (a.sqrt()).atan2((1 - a).sqrt());
    return R * c;
  }

  double _degreesToRadians(double degrees) => degrees * (3.14159265359 / 180);

  Future<void> _callDriver() async {
    final phone = _rideData?['assignedDriverPhone'];
    if (phone == null || phone.isEmpty) {
      _showError('Driver phone number not available');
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
    }
  }

  Future<void> _cancelRide() async {
    bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Cancel Ride?'),
        content: Text('Are you sure you want to cancel this ride?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('NO'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('YES, CANCEL'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await FirebaseFirestore.instance
          .collection('ride_requests')
          .doc(widget.rideId)
          .update({
        'status': 'cancelled_by_passenger',
        'cancelledAt': FieldValue.serverTimestamp(),
      });

      // Make driver available again
      String driverId = _rideData!['assignedDriverId'];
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

  String _getStatusText() {
    if (_rideData == null) return 'Loading...';
    
    String status = _rideData!['status'] ?? 'accepted';
    
    switch (status) {
      case 'accepted':
      case 'driver_heading':
        return 'Driver is on the way';
      case 'driver_arrived':
        return 'Driver has arrived';
      case 'in_progress':
        return 'Trip in progress';
      case 'completed':
        return 'Trip completed';
      case 'cancelled_by_driver':
        return 'Driver cancelled';
      case 'cancelled_by_passenger':
        return 'You cancelled this ride';
      default:
        return 'Unknown status';
    }
  }

  Color _getStatusColor() {
    if (_rideData == null) return Colors.grey;
    
    String status = _rideData!['status'] ?? 'accepted';
    
    switch (status) {
      case 'accepted':
      case 'driver_heading':
        return Colors.orange;
      case 'driver_arrived':
        return Colors.blue;
      case 'in_progress':
        return Colors.green;
      case 'completed':
        return Colors.grey;
      default:
        return Colors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_rideData == null) {
      return Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    String status = _rideData!['status'] ?? 'accepted';
    bool isCancelled = status.contains('cancelled');
    bool isCompleted = status == 'completed';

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
                    _buildStatusCard(),
                    SizedBox(height: 20),
                    _buildDriverCard(),
                    SizedBox(height: 20),
                    _buildLocationCard(),
                    if (_driverLocation != null && !isCompleted && !isCancelled) ...[
                      SizedBox(height: 20),
                      _buildLiveTrackingCard(),
                    ],
                    SizedBox(height: 20),
                    _buildTripDetailsCard(),
                    if (!isCompleted && !isCancelled) ...[
                      SizedBox(height: 20),
                      _buildActionButtons(),
                    ],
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
          IconButton(
            icon: Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your Ride',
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
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _getStatusColor().withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _getStatusColor(),
          width: 2,
        ),
      ),
      child: Row(
        children: [
          Icon(_getStatusIcon(), color: _getStatusColor(), size: 32),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _getStatusText(),
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: _getStatusColor(),
                  ),
                ),
                if (_etaMinutes != null && _etaMinutes! > 0)
                  Text(
                    'ETA: $_etaMinutes minutes',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[700],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _getStatusIcon() {
    String status = _rideData!['status'] ?? 'accepted';
    
    switch (status) {
      case 'driver_arrived':
        return Icons.notifications_active;
      case 'in_progress':
        return Icons.local_taxi;
      case 'completed':
        return Icons.check_circle;
      default:
        return Icons.access_time;
    }
  }

  Widget _buildDriverCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: Color(0xFFFF0000),
            child: Text(
              (_rideData!['assignedDriverName'] ?? 'D')[0].toUpperCase(),
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _rideData!['assignedDriverName'] ?? 'Your Driver',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_rideData!['assignedDriverVehicle'] != null) ...[
                  SizedBox(height: 4),
                  Text(
                    '${_rideData!['assignedDriverVehicle']['type']} • ${_rideData!['assignedDriverVehicle']['number']}',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.phone, color: Color(0xFFFF0000)),
            onPressed: _callDriver,
          ),
        ],
      ),
    );
  }

  Widget _buildLocationCard() {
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

  Widget _buildLiveTrackingCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFF0000), Color(0xFFFF3333)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.my_location, color: Colors.white, size: 24),
              SizedBox(width: 8),
              Text(
                'LIVE TRACKING',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              if (_distanceToYou != null)
                Column(
                  children: [
                    Text(
                      '${_distanceToYou!.toStringAsFixed(1)} km',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Away',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              if (_etaMinutes != null)
                Column(
                  children: [
                    Text(
                      '$_etaMinutes min',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'ETA',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
            ],
          ),
          if (_lastLocationUpdate != null) ...[
            SizedBox(height: 12),
            Text(
              'Updated ${_getTimeSince(_lastLocationUpdate!)}',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _getTimeSince(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inSeconds < 10) return 'just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }

  Widget _buildTripDetailsCard() {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TRIP DETAILS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.grey[600],
            ),
          ),
          SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Distance'),
              Text(
                '${_rideData!['estimatedDistance']?.toStringAsFixed(1) ?? '0'} km',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Estimated Time'),
              Text(
                '${_rideData!['estimatedDuration'] ?? 0} min',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Fare',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'K${_rideData!['estimatedPrice']?.toStringAsFixed(0) ?? '0'}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFF0000),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    String status = _rideData!['status'] ?? 'accepted';
    
    return Column(
      children: [
        if (status != 'in_progress') ...[
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton(
              onPressed: _cancelRide,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                side: BorderSide(color: Colors.red),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'CANCEL RIDE',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// Extension helpers
extension on double {
  double toRadians() => this * (3.14159265359 / 180);
  double sin() {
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
    double guess = this / 2;
    for (int i = 0; i < 10; i++) {
      guess = (guess + this / guess) / 2;
    }
    return guess;
  }
  double atan2(double other) {
    if (other == 0) return this > 0 ? 1.5708 : -1.5708;
    double ratio = this / other;
    return ratio / (1 + 0.28 * ratio * ratio);
  }
}