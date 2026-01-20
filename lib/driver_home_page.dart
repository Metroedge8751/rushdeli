// lib/pages/driver_home_page.dart - FIXED VERSION
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:async';
import 'package:permission_handler/permission_handler.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/intergratedAuthService.dart';
import 'package:rush_deli/enhancedRideRequestService.dart';
import 'package:rush_deli/image_picker_helper.dart';
import 'package:rush_deli/profile_avatar.dart';
import 'package:rush_deli/ride_details_page.dart';
import 'package:rush_deli/user_type_switcher.dart';

class DriverHomePage extends StatefulWidget {
  const DriverHomePage({Key? key}) : super(key: key);

  @override
  State<DriverHomePage> createState() => _DriverHomePageState();
}

class _DriverHomePageState extends State<DriverHomePage> {
  bool _isOnline = false;
  bool _isAvailable = true;
  bool _isLoading = false;
  StreamSubscription<Position>? _positionStream;
  StreamSubscription<QuerySnapshot>? _requestsStream;
  StreamSubscription<DocumentSnapshot>? _driverStatusStream;
  String? _currentRideId;
  String? _driverProfileImageBase64;
  // ONE REQUEST AT A TIME - NEW VARIABLES
  Map<String, dynamic>? _activeRequest;
  List<Map<String, dynamic>> _requestQueue = [];
  Timer? _requestTimeoutTimer;
  String _currentUserType = 'driver'; // Keep default value
  
  // Debug info
  Position? _lastPosition;
  DateTime? _lastLocationUpdateTime;
  
  // Constants
  static const int REQUEST_TIMEOUT_SECONDS = 20;
  static const int MAX_QUEUE_SIZE = 5;

  @override
  void initState() {
    super.initState();
    _loadDriverStatus();
    _startListeningToRequests();
    _startListeningToDriverStatus();
    _loadDriverStatus();
  }

  @override
void dispose() {
  _positionStream?.cancel();
  _requestsStream?.cancel();
  _driverStatusStream?.cancel();
  _requestTimeoutTimer?.cancel();  // ← ADD THIS LINE
  super.dispose();
}
  Future<void> _loadCurrentUserType() async {
  final userType = await IntegratedAuthService.getUserType();
  if (mounted) {
    setState(() {
      _currentUserType = userType ?? 'driver'; // ← Add ?? 'driver' (or 'passenger')
    });
  }
}

void _handleModeSwitch() {
  Navigator.pushReplacementNamed(context, '/passenger');
}

  void _startListeningToDriverStatus() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  _driverStatusStream = FirebaseFirestore.instance
      .collection('drivers')
      .doc(user.uid)
      .snapshots()
      .listen((snapshot) {
    if (!snapshot.exists || !mounted) return;

    Map<String, dynamic> data = snapshot.data() as Map<String, dynamic>;
    
    setState(() {
      _isOnline = data['isOnline'] ?? false;
      _isAvailable = data['isAvailable'] ?? true;
      _currentRideId = data['currentRideId'];
    });

    print('🔄 Driver status updated from Firestore:');
    print('   isOnline: $_isOnline');
    print('   isAvailable: $_isAvailable');
    print('   currentRideId: $_currentRideId');
  });
}

  Future<void> _loadDriverStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      DocumentSnapshot doc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();

      if (doc.exists) {
        Map<String, dynamic> data = doc.data() as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            _isOnline = data['isOnline'] ?? false;
            _isAvailable = data['isAvailable'] ?? true;
            _currentRideId = data['currentRideId'];
          });
        }

        print('📊 Driver status loaded:');
        print('   isOnline: $_isOnline');
        print('   isAvailable: $_isAvailable');
        print('   currentRideId: $_currentRideId');

        if (_isOnline) {
          await _startLocationTracking();
        }
      }
    } catch (e) {
      print('❌ Error loading driver status: $e');
    }
  }
  
  Future<void> _changeProfilePicture() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final base64Image = await ImagePickerHelper.pickAndCompressImage(context);
    if (base64Image == null) return;

    try {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({
        'profileImageBase64': base64Image,
        'profileImageUpdatedAt': FieldValue.serverTimestamp(),
      });

      setState(() {
        _driverProfileImageBase64 = base64Image;
      });

      _showSuccess('Profile picture updated!');
    } catch (e) {
      print('Error updating profile: $e');
      _showError('Failed to update picture');
    }
  }

  void _startListeningToRequests() {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  print('👂 Starting ONE-AT-A-TIME request listener...');

  _requestsStream = FirebaseFirestore.instance
      .collection('drivers')
      .doc(user.uid)
      .collection('incoming_requests')
      .where('status', isEqualTo: 'pending')
      .orderBy('distanceToPickup', descending: false) // Closest first
      .orderBy('receivedAt', descending: false) // Then oldest
      .limit(MAX_QUEUE_SIZE)
      .snapshots()
      .listen((snapshot) {
    if (!mounted) return;

    List<Map<String, dynamic>> allRequests = [];
    
    for (var doc in snapshot.docs) {
      allRequests.add({
        'id': doc.id,
        ...doc.data(),
      });
    }

    print('📨 Total requests available: ${allRequests.length}');

    if (allRequests.isEmpty) {
      setState(() {
        _activeRequest = null;
        _requestQueue.clear();
      });
      _cancelRequestTimeout();
      return;
    }

    // If no active request, show the first one
    if (_activeRequest == null) {
      setState(() {
        _activeRequest = allRequests.first;
        _requestQueue = allRequests.skip(1).toList();
      });
      _startRequestTimeout();
      print('🔔 New request shown: ${_activeRequest!['requestId']}');
      print('   Queue size: ${_requestQueue.length}');
    } else {
      // Just update the queue
      setState(() {
        _requestQueue = allRequests.skip(1).toList();
      });
    }
  }, onError: (error) {
    print('❌ Error listening to requests: $error');
  });
}

void _startRequestTimeout() {
  _cancelRequestTimeout();
  
  _requestTimeoutTimer = Timer(Duration(seconds: REQUEST_TIMEOUT_SECONDS), () {
    if (_activeRequest != null && mounted) {
      print('⏱️ Request timed out, auto-declining');
      _rejectRide(_activeRequest!['requestId']);
      _showNextRequest();
    }
  });
}

void _cancelRequestTimeout() {
  _requestTimeoutTimer?.cancel();
  _requestTimeoutTimer = null;
}

void _showNextRequest() {
  if (_requestQueue.isEmpty) {
    setState(() {
      _activeRequest = null;
    });
    _cancelRequestTimeout();
    print('📭 No more requests in queue');
    return;
  }

  setState(() {
    _activeRequest = _requestQueue.first;
    _requestQueue.removeAt(0);
  });
  
  _startRequestTimeout();
  print('➡️ Showing next request: ${_activeRequest!['requestId']}');
  print('   Remaining in queue: ${_requestQueue.length}');
}

  Future<bool> _checkAndRequestPermissions() async {
  // 1. Check if service is enabled
  bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
  if (!serviceEnabled) {
    _showError('Please enable location services');
    return false;
  }

  // 2. PROMINENT DISCLOSURE (The "Google Requirement")
  // We show this BEFORE asking for any system permissions.
  bool userAgreed = await showDialog(
    context: context,
    barrierDismissible: false, // User must make a choice
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text("Allow Background Location?"),
      content: const Text(
        "Jump collects location data to enable ride-matching and dispatching "
        "even when the app is closed or not in use. This ensures you receive "
        "nearby ride requests while multitasking or when your screen is locked."
      ),
      actions: [
        TextButton(
          child: const Text("No Thanks", style: TextStyle(color: Colors.grey)),
          onPressed: () => Navigator.pop(context, false),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF0000)),
          child: const Text("Agree & Continue"),
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  ) ?? false;

  if (!userAgreed) {
    _showError('Background location is required to receive ride requests');
    return false;
  }

  // 3. System Permission Requests (ONLY if user agreed to the disclosure)
  LocationPermission permission = await Geolocator.checkPermission();
  
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied) {
      _showError('Location permission is required');
      return false;
    }
  }

  // Handle Background Permission specifically
  if (permission == LocationPermission.always || permission == LocationPermission.whileInUse) {
     // If they gave foreground, we now specifically request Background for Android 10+
     if (await Permission.locationAlways.isDenied) {
        await Permission.locationAlways.request();
     }
  }

  if (permission == LocationPermission.deniedForever) {
    _showError('Location permission permanently denied. Please enable in settings.');
    await openAppSettings();
    return false;
  }

  // Check notification permission (Android 13+)
  if (await Permission.notification.isDenied) {
    await Permission.notification.request();
  }

  return true;
}

  Future<void> _toggleOnlineStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    
     if (!_isOnline) { // Only check when trying to go online
    if (!ConnectivityService.checkAndNotify(context,
        customMessage: 'Cannot go online without internet connection')) {
      return; // Stop here if no internet
    }
  }
    // If going online, check permissions first
    if (!_isOnline) {
      setState(() {
        _isLoading = true;
      });

      bool hasPermissions = await _checkAndRequestPermissions();
      
      if (!hasPermissions) {
        setState(() {
          _isLoading = false;
        });
        return;
      }
    }

    final newStatus = !_isOnline;

    try {
      print('🔄 Toggling online status to: $newStatus');
      
      if (newStatus) {
        // IMPORTANT: Start location tracking BEFORE updating Firestore
        await _startLocationTracking();
        
        // Small delay to ensure location is captured
        await Future.delayed(Duration(milliseconds: 500));
      }
      
      // Update UI
      setState(() {
        _isOnline = newStatus;
      });

      // Update Firestore
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({
        'isOnline': newStatus,
        'isAvailable': newStatus ? true : _isAvailable, // Reset to available when going online
        'lastOnlineToggle': FieldValue.serverTimestamp(),
      });

      print('✅ Driver status updated in Firestore');

      if (newStatus) {
        _showSuccess('You are now online and ready for requests');
      } else {
        _stopLocationTracking();
        _showSuccess('You are now offline');
      }
      
    } catch (e) {
      print('❌ Error toggling status: $e');
      // Revert on error
      setState(() {
        _isOnline = !newStatus;
      });
      _showError('Failed to update status: ${e.toString()}');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _startLocationTracking() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      print('📍 Starting location tracking...');
      
      // Get initial position with high accuracy
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      );

      print('✅ Got initial position: ${position.latitude}, ${position.longitude}');
      
      // Update initial location in Firestore IMMEDIATELY
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'lastLocationUpdate': FieldValue.serverTimestamp(),
        'isOnline': true, // Ensure this is set
        'isAvailable': true, // Ensure this is set
      });

      print('✅ Initial location saved to Firestore');
      print('   Lat: ${position.latitude}');
      print('   Lng: ${position.longitude}');
      
      // Verify the update
      DocumentSnapshot verifyDoc = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .get();
      
      if (verifyDoc.exists) {
        Map<String, dynamic> data = verifyDoc.data() as Map<String, dynamic>;
        print('🔍 Verified Firestore data:');
        print('   isOnline: ${data['isOnline']}');
        print('   isAvailable: ${data['isAvailable']}');
        print('   latitude: ${data['latitude']}');
        print('   longitude: ${data['longitude']}');
      }

      setState(() {
        _lastPosition = position;
        _lastLocationUpdateTime = DateTime.now();
      });

      // Start continuous tracking
      const LocationSettings locationSettings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10, // Update every 10 meters
      );

      _positionStream = Geolocator.getPositionStream(
        locationSettings: locationSettings,
      ).listen(
        (Position position) async {
          try {
            await FirebaseFirestore.instance
                .collection('drivers')
                .doc(user.uid)
                .update({
              'latitude': position.latitude,
              'longitude': position.longitude,
              'lastLocationUpdate': FieldValue.serverTimestamp(),
            });
            
            print('📍 Location updated: ${position.latitude}, ${position.longitude}');
            
            setState(() {
              _lastPosition = position;
              _lastLocationUpdateTime = DateTime.now();
            });
          } catch (e) {
            print('❌ Error updating location: $e');
          }
        },
        onError: (error) {
          print('❌ Location stream error: $error');
          _showError('Location tracking error');
        },
      );

      print('✅ Location tracking started successfully');
    } catch (e) {
      print('❌ Error starting location tracking: $e');
      _showError('Failed to start location tracking');
      
      // Revert online status if location fails
      setState(() {
        _isOnline = false;
      });
      
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .update({'isOnline': false});
    }
  }

  void _stopLocationTracking() {
    _positionStream?.cancel();
    _positionStream = null;
    print('⏹️ Location tracking stopped');
  }

    Future<void> _acceptRide(String requestId) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  _cancelRequestTimeout(); // ← ADD THIS LINE

  setState(() {
    _isAvailable = false;
  });

  try {
    bool success = await EnhancedRideRequestService.acceptRideRequest(
      requestId,
      user.uid,
    );

    if (success && mounted) {
      setState(() {
        _currentRideId = requestId;
        _activeRequest = null;      // ← ADD THIS LINE
        _requestQueue.clear();       // ← ADD THIS LINE
      });
      _showSuccess('Ride accepted!');
      
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RideDetailsPage(rideId: requestId),
        ),
      );
    } else {
      if (mounted) {
        setState(() {
          _isAvailable = true;
        });
        _showNextRequest();          // ← ADD THIS LINE
      }
      _showError('Failed to accept ride. It may have been taken.');
    }
  } catch (e) {
    print('❌ Error accepting ride: $e');
    if (mounted) {
      setState(() {
        _isAvailable = true;
      });
      _showNextRequest();            // ← ADD THIS LINE
    }
    _showError('Error accepting ride');
  }
} 

  Future<void> _rejectRide(String requestId) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;

  _cancelRequestTimeout();  // ← ADD THIS LINE

  try {
    await EnhancedRideRequestService.rejectRideRequest(requestId, user.uid);
    _showSuccess('Request declined');
    _showNextRequest();     // ← ADD THIS LINE
  } catch (e) {
    print('❌ Error rejecting ride: $e');
    _showNextRequest();     // ← ADD THIS LINE (even on error)
  }
}

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: Color(0xFFF8F9FA),
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Container(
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
              child: Column(
                children: [
                  Row(
                    children: [
                      GestureDetector(
    onTap: _changeProfilePicture,
    child: Stack(
      children: [
        ProfileAvatar(
          base64Image: _driverProfileImageBase64,
          displayName: user?.displayName ?? 'D',
          radius: 24,
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Color(0xFFFF0000),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Icon(Icons.camera_alt, color: Colors.white, size: 12),
          ),
        ),
      ],
    ),
  ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.displayName ?? 'Driver',
                              style: GoogleFonts.poppins(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                              
                            ),
                             UserTypeSwitcher(
      currentUserType: _currentUserType,
      onSwitched: _handleModeSwitch,
    ),
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: _isOnline ? Colors.green : Colors.grey[400],
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  _isOnline ? 'Online' : 'Offline',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: _isOnline ? Colors.green : Colors.grey[600],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      // Online/Offline Toggle
                      if (_isLoading)
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFF0000)),
                          ),
                        )
                      else
                        Switch(
                          value: _isOnline,
                          onChanged: (_) => _toggleOnlineStatus(),
                          activeColor: Colors.green,
                        ),
                    ],
                  ),
                  
                  // Debug info
                  
                ],
              ),
            ),

            // Main Content
            Expanded(
              child: _isOnline
                  ? _buildOnlineContent()
                  : _buildOfflineContent(),
            ),
          ],
        ),
      ),
    );
  }

  String _getTimeSince(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }

  Widget _buildOfflineContent() {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.grey[200],
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.power_settings_new,
                size: 80,
                color: Colors.grey[400],
              ),
            ),
            SizedBox(height: 24),
            Text(
              'You\'re Offline',
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 12),
            Text(
              'Toggle the switch above to go online and start receiving ride requests',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOnlineContent() {
  if (_currentRideId != null) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_taxi, size: 80, color: Colors.blue),
            SizedBox(height: 20),
            Text(
              'You have an active ride',
              style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            SizedBox(height: 12),
            Text(
              'Complete your current ride to receive new requests',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );
  }

  if (_activeRequest == null) {  // ← CHANGED FROM _incomingRequests.isEmpty
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: EdgeInsets.all(30),
              decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.search,
                size: 80,
                color: Colors.green,
              ),
            ),
            SizedBox(height: 24),
            Text(
              'Looking for Riders',
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 12),
            Text(
              'You\'re online and ready to go!\nWe\'ll notify you when a ride request comes in.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // SHOW SINGLE REQUEST FULL SCREEN
  return _buildSingleRequestView(_activeRequest!);  // ← NEW METHOD
}

  Widget _buildSingleRequestView(Map<String, dynamic> request) {
  return FutureBuilder<DocumentSnapshot>(
    future: FirebaseFirestore.instance
        .collection('ride_requests')
        .doc(request['requestId'])
        .get(),
    builder: (context, snapshot) {
      if (!snapshot.hasData || !snapshot.data!.exists) {
        return Center(child: CircularProgressIndicator());
      }

      Map<String, dynamic> rideData = snapshot.data!.data() as Map<String, dynamic>;
      
      return Container(
        color: Colors.black.withOpacity(0.3),
        child: Center(
          child: Container(
            margin: EdgeInsets.all(20),
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.2),
                  blurRadius: 20,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Timer indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'NEW RIDE REQUEST',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFF0000),
                      ),
                    ),
                    Text(
                      '${REQUEST_TIMEOUT_SECONDS}s',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                LinearProgressIndicator(
                  backgroundColor: Colors.grey[200],
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFF0000)),
                ),
                
                SizedBox(height: 20),
                
                // Queue indicator
                if (_requestQueue.isNotEmpty)
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.blue.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_requestQueue.length} more request${_requestQueue.length > 1 ? 's' : ''} waiting',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.blue[700],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                
                if (_requestQueue.isNotEmpty) SizedBox(height: 16),
                
                // Passenger info
                Row(
                  children: [
                   ProfileAvatar(
  base64Image: rideData['passengerImageBase64'],
  displayName: rideData['passengerName'] ?? 'P',
  radius: 30,
),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rideData['passengerName'] ?? 'Passenger',
                            style: GoogleFonts.poppins(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${request['distanceToPickup']?.toStringAsFixed(1) ?? '0'} km away',
                            style: TextStyle(
                              color: Colors.grey[600],
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.green,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'K${rideData['estimatedPrice']?.toStringAsFixed(0) ?? '0'}',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ],
                ),
                
                SizedBox(height: 24),
                Divider(),
                SizedBox(height: 24),
                
                // Pickup
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.radio_button_checked, color: Colors.green, size: 24),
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
                            rideData['pickupAddress'] ?? 'Unknown',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                
                SizedBox(height: 16),
                
                // Destination
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.location_on, color: Color(0xFFFF0000), size: 24),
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
                            rideData['destinationAddress'] ?? 'Unknown',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                
                SizedBox(height: 24),
                
                // Stats
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStatChip(
                      Icons.straighten,
                      '${rideData['estimatedDistance']?.toStringAsFixed(1) ?? '0'} km',
                    ),
                    _buildStatChip(
                      Icons.access_time,
                      '${rideData['estimatedDuration'] ?? 0} min',
                    ),
                  ],
                ),
                
                SizedBox(height: 24),
                
                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _rejectRide(request['requestId']),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: BorderSide(color: Colors.red),
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text('DECLINE', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: () => _acceptRide(request['requestId']),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFFFF0000),
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 2,
                        ),
                        child: Text(
                          'ACCEPT RIDE',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

  Widget _buildStatChip(IconData icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey[100],
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.grey[700]),
          SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey[700],
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}