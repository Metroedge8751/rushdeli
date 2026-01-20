// lib/pages/booking_page.dart - FIXED WITH REQUEST BUTTON
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/enhancedRideRequestService.dart';

import 'package:rush_deli/location.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rush_deli/route_map_widget.dart';
import 'dart:async';
import 'package:shimmer/shimmer.dart';

class BookingPage extends StatefulWidget {
  final Location pickupLocation;
  final Location destinationLocation;

  const BookingPage({
    Key? key,
    required this.pickupLocation,
    required this.destinationLocation,
  }) : super(key: key);

  @override
  State<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends State<BookingPage> {
  bool _isLoading = false;
  String? _currentRequestId;
  StreamSubscription<DocumentSnapshot>? _statusSubscription;
  
  double? _estimatedPrice;
  double? _estimatedDistance;
  int? _estimatedDuration;
  bool _isCalculatingEstimates = true;
  String _requestStatus = 'idle'; // idle, requesting, pending, accepted, cancelled, timeout
  Map<String, dynamic>? _driverDetails;

  @override
  void initState() {
    super.initState();
    _calculateEstimates();
  }

  @override
  void dispose() {
    _statusSubscription?.cancel();
    super.dispose();
  }

  void _calculateEstimates() {
    Map<String, dynamic> estimates = EnhancedRideRequestService.calculateEstimates(
      pickupLat: widget.pickupLocation.latitude,
      pickupLng: widget.pickupLocation.longitude,
      destLat: widget.destinationLocation.latitude,
      destLng: widget.destinationLocation.longitude,
    );
    
    setState(() {
      _estimatedDistance = estimates['distance'];
      _estimatedPrice = estimates['price'];
      _estimatedDuration = estimates['duration'];
    });
  }
 
  Future<void> _requestRide() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showError('Please login to request a ride');
      return;
    }
     if (!ConnectivityService.checkAndNotify(context, 
      customMessage: 'Please connect to internet to request a ride')) {
    return; // Stop here if no internet
  }
    setState(() {
      _isLoading = true;
      _requestStatus = 'requesting';
    });

    try {
      DocumentSnapshot userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      
      Map<String, dynamic> userData = userDoc.data() as Map<String, dynamic>? ?? {};
      
      String? requestId = await EnhancedRideRequestService.createRideRequest(
        pickupLat: widget.pickupLocation.latitude,
        pickupLng: widget.pickupLocation.longitude,
        pickupAddress: widget.pickupLocation.name,
        destLat: widget.destinationLocation.latitude,
        destLng: widget.destinationLocation.longitude,
        destAddress: widget.destinationLocation.name,
        userId: user.uid,
        userName: userData['name'],
        userPhone: userData['phone'],
        userImageBase64: userData['profileImageBase64'],
      );

      if (requestId != null) {
        setState(() {
          _currentRequestId = requestId;
          _requestStatus = 'pending';
          _isLoading = false;
        });
        
        _listenToRequestStatus(requestId);
        _showSuccess('Finding nearby drivers...');
      } else {
        setState(() {
          _isLoading = false;
          _requestStatus = 'idle';
        });
        _showError('Failed to create ride request. Please try again.');
      }
      
    } catch (e) {
      print('Error requesting ride: $e');
      setState(() {
        _isLoading = false;
        _requestStatus = 'idle';
      });
      _showError('Error: ${e.toString()}');
    }
  }

  void _listenToRequestStatus(String requestId) {
    print('👂 Listening to request status for: $requestId');
    
    _statusSubscription = FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(requestId)
        .snapshots()
        .listen((snapshot) {
      
      if (!snapshot.exists || !mounted) {
        print('⚠️ Request snapshot does not exist or widget unmounted');
        return;
      }
      
      Map<String, dynamic> data = snapshot.data() as Map<String, dynamic>;
      String status = data['status'] ?? 'pending';
      
      print('📊 Request status update: $status');
      
      setState(() {
        _requestStatus = status;
      });

      if (status == 'accepted') {
        String? driverId = data['assignedDriverId'];
        String? driverName = data['assignedDriverName'];
        String? driverPhone = data['assignedDriverPhone'];
        String? driverImageBase64 = data['assignedDriverImageBase64'];
        Map<String, dynamic>? vehicle = data['assignedDriverVehicle'];
        
        _showDriverAccepted(
          driverId: driverId,
          driverName: driverName,
          driverPhone: driverPhone,
          driverImageBase64: driverImageBase64,
          vehicleInfo: vehicle,
        );
      } else if (status == 'timeout') {
        _showNoDriversAvailable();
      } else if (status == 'cancelled') {
        _showRequestCancelled();
      }
    }, onError: (error) {
      print('❌ Error listening to request status: $error');
    });
  }

  void _showDriverAccepted({
  String? driverId,
  String? driverName,
  String? driverPhone,
  String? driverImageBase64,
  Map<String, dynamic>? vehicleInfo,
}) {
  if (!mounted) return;
  
  // Just update the status - the UI will handle the rest
  setState(() {
    _requestStatus = 'driver_found';
  });
  
  // Store driver details for display
  _driverDetails = {
    'driverId': driverId,
    'driverName': driverName,
    'driverPhone': driverPhone,
    'driverImageBase64': driverImageBase64,
    'vehicleInfo': vehicleInfo,
  };
}

  void _showNoDriversAvailable() {
    if (!mounted) return;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.error_outline, color: Colors.orange, size: 28),
            SizedBox(width: 12),
            Text('No Drivers Available'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, color: Colors.orange, size: 64),
            SizedBox(height: 16),
            Text(
              'Sorry, no drivers could accept your request at this time.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14),
            ),
            SizedBox(height: 8),
            Text(
              'Please try again in a few moments.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _requestStatus = 'idle';
                _currentRequestId = null;
              });
            },
            child: Text('OK'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _requestStatus = 'idle';
                _currentRequestId = null;
              });
              Future.delayed(Duration(milliseconds: 500), () {
                if (mounted) _requestRide();
              });
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
            child: Text('TRY AGAIN', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showRequestCancelled() {
    if (!mounted) return;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.cancel, color: Colors.red, size: 28),
            SizedBox(width: 12),
            Text('Request Cancelled'),
          ],
        ),
        content: Text(
          'Your ride request has been cancelled.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              setState(() {
                _requestStatus = 'idle';
                _currentRequestId = null;
              });
            },
            child: Text('OK'),
          ),
        ],
      ),
    );
  }
   Widget _buildDriverImage(String? base64Image) {
  if (base64Image == null || base64Image.isEmpty) {
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.green.withOpacity(0.1),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.directions_car, color: Colors.green, size: 48),
    );
  }
  
  try {
    // Clean base64 string
    String cleanBase64 = base64Image;
    if (cleanBase64.contains(',')) {
      cleanBase64 = cleanBase64.split(',').last;
    }
    cleanBase64 = cleanBase64.replaceAll(RegExp(r'\s+'), '');
    
    final imageBytes = base64Decode(cleanBase64);
    
    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.green, width: 3),
        boxShadow: [
          BoxShadow(
            color: Colors.green.withOpacity(0.3),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipOval(
        child: Image.memory(
          imageBytes,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.green.withOpacity(0.1),
              child: Icon(Icons.person, color: Colors.green, size: 48),
            );
          },
        ),
      ),
    );
  } catch (e) {
    print('Error decoding driver image: $e');
    return Container(
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.green.withOpacity(0.1),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.person, color: Colors.green, size: 48),
    );
  }
}

  Future<void> _cancelRequest() async {
    if (_currentRequestId == null) return;
    
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Cancel Ride?'),
        content: Text('Are you sure you want to cancel this ride request?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('NO'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('YES, CANCEL', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    
    if (confirm == true) {
      try {
        await FirebaseFirestore.instance
            .collection('ride_requests')
            .doc(_currentRequestId!)
            .update({
          'status': 'cancelled',
          'cancelledAt': FieldValue.serverTimestamp(),
          'cancelledBy': 'passenger',
        });
        
        setState(() {
          _requestStatus = 'idle';
          _currentRequestId = null;
        });
        
        _statusSubscription?.cancel();
        _showSuccess('Ride cancelled');
        
      } catch (e) {
        print('Error cancelling request: $e');
        _showError('Failed to cancel request');
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _buildLocationText(String label, String address) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            color: Colors.grey[400],
          ),
        ),
        Text(
          address,
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: Colors.black,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Confirm Ride',
          style: GoogleFonts.poppins(
            color: Colors.black,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Trip details card
                  Container(
                    padding: EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 20,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TRIP DETAILS',
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                            color: Color(0xFF9DA3AE),
                          ),
                        ),
                        SizedBox(height: 15),
                        
                        // Pickup Row
                        Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.black, width: 4),
                              ),
                            ),
                            SizedBox(width: 16),
                            Expanded(
                              child: _buildLocationText('PICKUP', widget.pickupLocation.name),
                            ),
                          ],
                        ),

                        // Vertical Connector Line
                        Padding(
                          padding: EdgeInsets.only(left: 9),
                          child: Container(
                            width: 1.5,
                            height: 10,
                            decoration: BoxDecoration(
                              color: Colors.grey[200],
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),

                        // Destination Row
                        Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            SizedBox(width: 16),
                            Expanded(
                              child: _buildLocationText('DESTINATION', widget.destinationLocation.name),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  
                  SizedBox(height: 24),
                  
                  // Ride details
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFF0000), Color(0xFFFF3333)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0xFFFF0000).withOpacity(0.3),
                          blurRadius: 15,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Image.asset(
                              'lib/assets/images/economy_car.png',
                              width: 100,
                              height: 60,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.directions_car,
                                color: Colors.white,
                                size: 40,
                              ),
                            ),
                            Spacer(),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Economy',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'K${_estimatedPrice?.toStringAsFixed(0) ?? "0"}',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontSize: 32,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        
                        SizedBox(height: 16),
                        Divider(color: Colors.white.withOpacity(0.3)),
                        SizedBox(height: 16),
                        
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildDetailChip(Icons.straighten, '${_estimatedDistance?.toStringAsFixed(1) ?? "0"} km'),
                            _buildDetailChip(Icons.access_time, '${_estimatedDuration ?? 0} min'),
                            _buildDetailChip(Icons.payments, 'Cash'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  
                  SizedBox(height: 24),

                  RouteMapWidget(
    pickupLocation: widget.pickupLocation,
    destinationLocation: widget.destinationLocation,
    height: 200,
  ),

  SizedBox(height: 24),
                  // Status indicator
                  if (_requestStatus == 'pending')
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 40),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 30,
                            offset: Offset(0, -10),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Shimmer.fromColors(
                            baseColor: Color(0xFFE5E7EB),
                            highlightColor: Colors.white,
                            period: Duration(milliseconds: 1500),
                            child: Column(
                              children: [
                                Container(
                                  width: 70,
                                  height: 70,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                SizedBox(height: 32),
                                Container(
                                  width: 200,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                SizedBox(height: 12),
                                Container(
                                  width: 140,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: 48),
                          
                          // Cancel button
                          GestureDetector(
                            onTap: _cancelRequest,
                            child: Container(
                              width: double.infinity,
                              padding: EdgeInsets.symmetric(vertical: 18),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: Colors.grey[200]!),
                              ),
                              child: Center(
                                child: Text(
                                  'CANCEL REQUEST',
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.redAccent,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // DRIVER FOUND - SHOW DETAILS IN SAME SPOT
if (_requestStatus == 'accepted' && _driverDetails != null)
  Container(
    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 40),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.05),
          blurRadius: 30,
          offset: Offset(0, -10),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Success icon
        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.green.withOpacity(0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.check_circle,
            color: Colors.green,
            size: 48,
          ),
        ),
        
        SizedBox(height: 24),
        
        // Driver profile image
        _buildDriverImage(_driverDetails!['driverImageBase64']),
        
        SizedBox(height: 20),
        
        // Driver name
        Text(
          _driverDetails!['driverName'] ?? 'Your Driver',
          style: GoogleFonts.poppins(
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        
        SizedBox(height: 8),
        
        // Driver phone
        if (_driverDetails!['driverPhone'] != null)
          Text(
            _driverDetails!['driverPhone'],
            style: TextStyle(
              fontSize: 15,
              color: Colors.grey[600],
              fontWeight: FontWeight.w500,
            ),
          ),
        
        SizedBox(height: 20),
        
        // Vehicle info
        if (_driverDetails!['vehicleInfo'] != null)
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey[50],
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey[200]!),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.directions_car, size: 24, color: Color(0xFFFF0000)),
                SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _driverDetails!['vehicleInfo']['type'] ?? 'Vehicle',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      _driverDetails!['vehicleInfo']['number'] ?? 'N/A',
                      style: TextStyle(
                        color: Colors.grey[600],
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        
        SizedBox(height: 24),
        
        // Status message
        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.green.withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.navigation, color: Colors.green, size: 20),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your driver is on the way to pick you up!',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.green[700],
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        
        SizedBox(height: 32),
        
        // Done button
        GestureDetector(
          onTap: () {
            Navigator.pop(context); // Return to home
          },
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFFF0000), Color(0xFFFF3333)],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Color(0xFFFF0000).withOpacity(0.3),
                  blurRadius: 15,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Center(
              child: Text(
                'GOT IT',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  ),
                ],
              ),
            ),
          ),
          
          // BOTTOM ACTION BUTTON - Always visible when not in pending state
          if (_requestStatus == 'idle')
            Container(
              padding: EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 20,
                    offset: Offset(0, -5),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: GestureDetector(
                  onTap: _isLoading ? null : _requestRide,
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFFF0000), Color(0xFFFF3333)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0xFFFF0000).withOpacity(0.3),
                          blurRadius: 15,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: _isLoading
                        ? Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              'REQUEST RIDE',
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailChip(IconData icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
          SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}