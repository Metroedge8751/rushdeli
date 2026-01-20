// lib/pages/passenger_home_page.dart - AUTO CURRENT LOCATION
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:rush_deli/google_maps_service.dart';
import 'package:rush_deli/image_picker_helper.dart';
import 'package:rush_deli/intergratedAuthService.dart';
import 'package:rush_deli/location.dart';
import 'package:rush_deli/places_service.dart';

import 'package:rush_deli/location_bottom_sheet.dart';
import 'package:rush_deli/booking_page.dart';
import 'package:rush_deli/profile_avatar.dart';
import 'package:rush_deli/user_type_switcher.dart';

class PassengerHomePage extends StatefulWidget {
  const PassengerHomePage({Key? key}) : super(key: key);

  @override
  State<PassengerHomePage> createState() => _PassengerHomePageState();
}

class _PassengerHomePageState extends State<PassengerHomePage> {
  final PlacesService _placesService = PlacesService();
  String? _userProfileImageBase64;
  Location? _currentLocation;
  Location? _destinationLocation;
  String _currentUserType = 'passenger';
  List<Location> _recentLocations = [];
  bool _isLoadingLocation = true;
  String _locationError = '';

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
    _loadCurrentUserType();
    _loadRecentLocations();
    _loadUserProfile();
  }
  

  Future<void> _loadCurrentUserType() async {
  final userType = await IntegratedAuthService.getUserType();
  if (mounted) {
    setState(() {
      _currentUserType = userType ?? 'passenger';
    });
  }
}

void _handleModeSwitch() {
  Navigator.pushReplacementNamed(context, '/driver');
}

  Future<void> _loadUserProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      
      if (doc.exists && mounted) {
        setState(() {
          _userProfileImageBase64 = doc.data()?['profileImageBase64'];
        });
      }
    } catch (e) {
      print('Error loading profile: $e');
    }
  }

  // In _changeProfilePicture method - ADD DEBUG PRINTS

Future<void> _changeProfilePicture() async {
  print('🖼️ Change profile picture tapped');
  
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    print('❌ No user logged in');
    return;
  }

  print('👤 User ID: ${user.uid}');

  final base64Image = await ImagePickerHelper.pickAndCompressImage(context);
  
  print('📸 Picker result: ${base64Image != null ? "Success (${base64Image.length} chars)" : "null"}');
  
  if (base64Image == null) return;

  try {
    print('💾 Saving to Firestore...');
    
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .update({
      'profileImageBase64': base64Image,
      'profileImageUpdatedAt': FieldValue.serverTimestamp(),
    });

    print('✅ Saved to Firestore');

    setState(() {
      _userProfileImageBase64 = base64Image;
    });

    print('✅ UI updated');

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Profile picture updated!'), 
        backgroundColor: Colors.green,
      ),
    );
  } catch (e) {
    print('❌ Error updating profile: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Failed to update picture: ${e.toString()}'), 
        backgroundColor: Colors.red,
      ),
    );
  }
}

  /// Auto-detect user's current location
  Future<void> _getCurrentLocation() async {
    setState(() {
      _isLoadingLocation = true;
      _locationError = '';
    });

    try {
      // Check location permissions
      LocationPermission permission = await Geolocator.checkPermission();
      
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _locationError = 'Location permission denied';
            _isLoadingLocation = false;
          });
          return;
        }
      }
      
      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _locationError = 'Location permissions are permanently denied';
          _isLoadingLocation = false;
        });
        return;
      }

      // Check if location services are enabled
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _locationError = 'Please enable location services';
          _isLoadingLocation = false;
        });
        return;
      }

      // Get current position
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      );

      // Get address from coordinates
      Location? location = await GoogleMapsService.getLocationFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (location != null) {
        setState(() {
          _currentLocation = location;
          _isLoadingLocation = false;
        });
      } else {
        // Fallback if geocoding fails
        setState(() {
          _currentLocation = Location(
            id: 'current_location',
            name: 'Current Location',
            subtitle: 'Lat: ${position.latitude.toStringAsFixed(4)}, Lng: ${position.longitude.toStringAsFixed(4)}',
            estimatedTime: '0 min',
            icon: LocationIcon.current,
            latitude: position.latitude,
            longitude: position.longitude,
          );
          _isLoadingLocation = false;
        });
      }

    } catch (e) {
      print('Error getting location: $e');
      setState(() {
        _locationError = 'Could not get your location. Please try again.';
        _isLoadingLocation = false;
      });
    }
  }

  Future<void> _loadRecentLocations() async {
    // TODO: Load from Firestore user history
    setState(() {
      _recentLocations = [];
    });
  }

  /// User selects destination
  void _selectDestination() {
    if (_currentLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Getting your location...'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => LocationBottomSheet(
        recentLocations: _recentLocations,
        placesService: _placesService,
        isDestination: true,
        pickupLocation: _currentLocation!.name,
        onLocationSelected: (location) {
          setState(() {
            _destinationLocation = location;
          });
          Navigator.pop(context);
          
          // Navigate to booking page
          _goToBooking();
        },
      ),
    );
  }

  void _goToBooking() {
    if (_currentLocation == null || _destinationLocation == null) {
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => BookingPage(
          pickupLocation: _currentLocation!,
          destinationLocation: _destinationLocation!,
        ),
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
              child: Row(
                children: [
                 GestureDetector(
    onTap: _changeProfilePicture,
    child: Stack(
      children: [
        ProfileAvatar(
          base64Image: _userProfileImageBase64,
          displayName: user?.displayName ?? 'U',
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
            child: FaIcon(
  FontAwesomeIcons.camera,
  color: Colors.white,
  size: 12,
) 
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
                          'Hello,',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey[600],
                          ),
                        ),
                        Text(
                          user?.displayName ?? 'Rider',
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        
                      ],
                    ),
                  ),
                 UserTypeSwitcher(
      currentUserType: _currentUserType,
      onSwitched: _handleModeSwitch,
    ),
                ],
              ),
            ),

            // Main content
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 20),
                    
                    // Title
                    Text(
                      'WHERE TO?',
                      style: GoogleFonts.archivoBlack(
                        fontSize: 28,
                        letterSpacing: 1.2,
                      ),
                    ),
                    
                    SizedBox(height: 24),
                    
                    // Current Location Display (Auto-detected)
                    Container(
                      padding: EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 15,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Current location header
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
                              SizedBox(width: 8),
                              Text(
                                'PICKUP LOCATION',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.2,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                          
                          SizedBox(height: 12),
                          
                          // Current location display
                          if (_isLoadingLocation)
                            Row(
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation(
                                      Color(0xFFFF0000),
                                    ),
                                  ),
                                ),
                                SizedBox(width: 12),
                                Text(
                                  'Detecting your location...',
                                  style: GoogleFonts.poppins(
                                    fontSize: 15,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ],
                            )
                          else if (_locationError.isNotEmpty)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.error_outline, 
                                        color: Colors.orange, size: 20),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _locationError,
                                        style: TextStyle(
                                          color: Colors.orange[700],
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 12),
                                TextButton.icon(
                                  onPressed: _getCurrentLocation,
                                  icon: Icon(Icons.refresh, size: 18),
                                  label: Text('Retry'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Color(0xFFFF0000),
                                  ),
                                ),
                              ],
                            )
                          else if (_currentLocation != null)
  Row(
    children: [
      // ✅ REPLACED - Black square icon instead of green circle
      Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _currentLocation!.name,
                                        style: GoogleFonts.poppins(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (_currentLocation!.subtitle.isNotEmpty) ...[
                                        SizedBox(height: 4),
                                        Text(
                                          _currentLocation!.subtitle,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Colors.grey[600],
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(Icons.refresh, 
                                      color: Colors.grey[600]),
                                  onPressed: _getCurrentLocation,
                                  tooltip: 'Refresh location',
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    
                    SizedBox(height: 20),
                    
                    // Destination Search Button
                    InkWell(
  onTap: _selectDestination,
  borderRadius: BorderRadius.circular(20),
  child: Container(
    padding: EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.08),
          blurRadius: 15,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Row(
      children: [
        // ✅ UPDATED ICON - matches BookingPage destination style
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.black12, // Solid red
            borderRadius: BorderRadius.circular(6),  // Slightly rounded square
          ),
          child: Icon(
            Icons.location_on,  // Location pin instead of search
            color: Colors.white,
            size: 22,
          ),
        ),
        SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WHERE TO?',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                  color: Colors.grey[600],
                ),
              ),
              SizedBox(height: 4),
              Text(
                _destinationLocation?.name ?? 
                    'Search for destination',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: _destinationLocation != null 
                      ? FontWeight.w600 
                      : FontWeight.w400,
                  color: _destinationLocation != null 
                      ? Colors.black 
                      : Colors.grey[400],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Icon(
          Icons.chevron_right,
          color: Colors.grey[400],
          size: 28,
        ),
      ],
    ),
  ),
),
                    
                    SizedBox(height: 32),
                    
                    // Continue button (only show when both locations are set)
                    if (_currentLocation != null && _destinationLocation != null)
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                          onPressed: _goToBooking,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Color(0xFFFF0000),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 0,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'CONTINUE',
                                style: GoogleFonts.poppins(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.arrow_forward, size: 20),
                            ],
                          ),
                        ),
                      ),
                    
                    // Info message when location not detected
                    if (!_isLoadingLocation && 
                        _currentLocation == null && 
                        _locationError.isEmpty)
                      Container(
                        margin: EdgeInsets.only(top: 20),
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.blue.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, 
                                color: Colors.blue, size: 20),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'We need your location to find the best rides for you',
                                style: TextStyle(
                                  color: Colors.blue[700],
                                  fontSize: 13,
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
          ],
        ),
      ),
    );
  }
}