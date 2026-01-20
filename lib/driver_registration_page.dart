// lib/pages/driver_registration_page.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/intergratedAuthService.dart';

class DriverRegistrationPage extends StatefulWidget {
  const DriverRegistrationPage({Key? key}) : super(key: key);

  @override
  State<DriverRegistrationPage> createState() => _DriverRegistrationPageState();
}

class _DriverRegistrationPageState extends State<DriverRegistrationPage> {
  final _formKey = GlobalKey<FormState>();
  
  // Controllers
  final _vehicleNumberController = TextEditingController();
  final _vehicleColorController = TextEditingController();
  
  // Selected values
  String? _selectedVehicleType;
  bool _isLoading = false;
  
  // Vehicle type options
  final List<Map<String, dynamic>> _vehicleTypes = [
    {'name': 'Sedan', 'icon': Icons.directions_car},
    {'name': 'SUV', 'icon': Icons.airport_shuttle},
    {'name': 'Hatchback', 'icon': Icons.directions_car_filled},
    {'name': 'Motorcycle', 'icon': Icons.two_wheeler},
    {'name': 'Van', 'icon': Icons.local_shipping},
  ];

  @override
  void dispose() {
    _vehicleNumberController.dispose();
    _vehicleColorController.dispose();
    super.dispose();
  }

  Future<void> _submitRegistration() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedVehicleType == null) {
      _showError('Please select a vehicle type');
      return;
    }

    if (!ConnectivityService.checkAndNotify(context,
        customMessage: 'Internet connection required to register')) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw Exception('No user logged in');

      // Get existing user data
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      
      Map<String, dynamic> userData = userDoc.data() ?? {};

      // Create driver profile
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .set({
        'userId': user.uid,
        'name': userData['name'] ?? user.displayName ?? 'Driver',
        'email': user.email,
        'phone': userData['phone'] ?? '',
        'profileImageBase64': userData['profileImageBase64'],
        
        // Vehicle information
        'vehicleType': _selectedVehicleType,
        'vehicleNumber': _vehicleNumberController.text.trim().toUpperCase(),
        'vehicleColor': _vehicleColorController.text.trim(),
        
        // Driver status
        'isOnline': false,
        'isAvailable': false,
        'userType': 'driver',
        
        // Timestamps
        'registeredAt': FieldValue.serverTimestamp(),
        'lastUpdated': FieldValue.serverTimestamp(),
        
        // Verification status (for future use)
        'isVerified': false,
        'documentsSubmitted': false,
      }, SetOptions(merge: true));

      // Update user document
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .update({
        'userType': 'driver',
        'isDriverRegistered': true,
        'lastUpdated': FieldValue.serverTimestamp(),
      });
      
      await IntegratedAuthService.setUserType('driver');
      if (!mounted) return;

      // Show success and navigate
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Driver registration complete!'),
          backgroundColor: Colors.green,
        ),
      );

      // Navigate to driver home
      Navigator.pushReplacementNamed(context, '/driver');
      
    } catch (e) {
      print('Error registering driver: $e');
      if (mounted) {
        _showError('Registration failed. Please try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
      ),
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
          'Driver Registration',
          style: GoogleFonts.poppins(
            color: Colors.black,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: Color(0xFFFF0000)),
                    SizedBox(height: 16),
                    Text('Creating your driver profile...'),
                  ],
                ),
              )
            : SingleChildScrollView(
                padding: EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Text(
                        'BECOME A DRIVER',
                        style: GoogleFonts.archivoBlack(
                          fontSize: 24,
                          letterSpacing: 1.2,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Provide your vehicle details to start earning',
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.grey[600],
                        ),
                      ),
                      
                      SizedBox(height: 32),
                      
                      // Vehicle Type Selection
                      Text(
                        'VEHICLE TYPE *',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: Colors.grey[700],
                        ),
                      ),
                      SizedBox(height: 12),
                      
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: _vehicleTypes.map((vehicle) {
                          bool isSelected = _selectedVehicleType == vehicle['name'];
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedVehicleType = vehicle['name'];
                              });
                            },
                            child: Container(
                              width: (MediaQuery.of(context).size.width - 60) / 2,
                              padding: EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: isSelected 
                                    ? Color(0xFFFF0000).withOpacity(0.1)
                                    : Colors.grey[100],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected 
                                      ? Color(0xFFFF0000)
                                      : Colors.grey[300]!,
                                  width: 2,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    vehicle['icon'],
                                    size: 40,
                                    color: isSelected 
                                        ? Color(0xFFFF0000)
                                        : Colors.grey[600],
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    vehicle['name'],
                                    style: GoogleFonts.poppins(
                                      fontSize: 14,
                                      fontWeight: isSelected 
                                          ? FontWeight.w600 
                                          : FontWeight.w500,
                                      color: isSelected 
                                          ? Color(0xFFFF0000)
                                          : Colors.grey[700],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      
                      SizedBox(height: 24),
                      
                      // Vehicle Number
                      Text(
                        'VEHICLE NUMBER/PLATE *',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: Colors.grey[700],
                        ),
                      ),
                      SizedBox(height: 8),
                      TextFormField(
                        controller: _vehicleNumberController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          hintText: 'e.g., BAZ 1234',
                          prefixIcon: Icon(Icons.pin, color: Colors.grey[600]),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Color(0xFFFF0000), width: 2),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter vehicle number';
                          }
                          if (value.trim().length < 3) {
                            return 'Please enter a valid vehicle number';
                          }
                          return null;
                        },
                      ),
                      
                      SizedBox(height: 20),
                      
                      // Vehicle Color (Optional)
                      Text(
                        'VEHICLE COLOR (Optional)',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                          color: Colors.grey[700],
                        ),
                      ),
                      SizedBox(height: 8),
                      TextFormField(
                        controller: _vehicleColorController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          hintText: 'e.g., White, Black, Red',
                          prefixIcon: Icon(Icons.palette, color: Colors.grey[600]),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Color(0xFFFF0000), width: 2),
                          ),
                        ),
                      ),
                      
                      SizedBox(height: 32),
                      
                      // Info Box
                      Container(
                        padding: EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.blue.withOpacity(0.3)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline, color: Colors.blue, size: 20),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'What happens next?',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.blue[700],
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'Your vehicle details will be shown to passengers when they request a ride. You can update them anytime in your profile.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.blue[700],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      
                      SizedBox(height: 32),
                      
                      // Submit Button
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton(
                          onPressed: _submitRegistration,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Color(0xFFFF0000),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          child: Text(
                            'COMPLETE REGISTRATION',
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}