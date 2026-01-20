// lib/pages/user_type_selection_page.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/driver_home_page.dart';


import 'package:rush_deli/intergratedAuthService.dart';
import 'package:rush_deli/passengerHomePage.dart';


class UserTypeSelectionPage extends StatefulWidget {
  const UserTypeSelectionPage({super.key});

  @override
  State<UserTypeSelectionPage> createState() => _UserTypeSelectionPageState();
}

class _UserTypeSelectionPageState extends State<UserTypeSelectionPage> {
  bool _isLoading = false;
  bool _isCheckingExistingType = true;

  @override
  void initState() {
    super.initState();
    _checkExistingUserType();
  }

  /// Check if user already has a type selected
  Future<void> _checkExistingUserType() async {
    try {
      final userType = await IntegratedAuthService.getUserType();
      
      if (!mounted) return;

      if (userType != null) {
        print('✅ Existing user type found: $userType');
        // User already has a type, navigate to their home
        if (userType == 'driver') {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (context) => DriverHomePage()),
            (route) => false,
          );
        } else if (userType == 'passenger') {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (context) => const PassengerHomePage()),
            (route) => false,
          );
        } else {
          // Unknown user type, stay on selection page
          setState(() {
            _isCheckingExistingType = false;
          });
        }
      } else {
        // No existing user type, show selection page
        setState(() {
          _isCheckingExistingType = false;
        });
      }
    } catch (e) {
      print('❌ Error checking existing user type: $e');
      if (mounted) {
        setState(() {
          _isCheckingExistingType = false;
        });
      }
    }
  }

  Future<void> _selectUserType(String userType) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Error: No user logged in'),
        backgroundColor: Colors.red,
      ),
    );
    return;
  }

  if (!ConnectivityService.checkAndNotify(context,
      customMessage: 'Please connect to internet to continue')) {
    return;
  }

  setState(() {
    _isLoading = true;
  });

  try {
    print('🎯 Setting user type to: $userType');
    
    // ✅ NEW: Check if selecting driver
    if (userType == 'driver') {
      // Check if driver profile already exists
      final driverData = await IntegratedAuthService.getDriverData();
      
      // If no driver profile OR missing vehicle info, redirect to registration
      if (driverData == null || 
          driverData['vehicleType'] == null || 
          driverData['vehicleNumber'] == null) {
        
        print('📝 New driver - redirecting to registration');
        
        if (!mounted) return;
        
        setState(() {
          _isLoading = false;
        });
        
        // Navigate to driver registration
        Navigator.pushReplacementNamed(context, '/driver-registration');
        return;
      }
      
      // Driver profile complete - proceed normally
      print('✅ Driver profile exists - proceeding to driver home');
    }
    
    // Save user type (for passenger OR existing driver)
    await IntegratedAuthService.setUserType(userType);

    if (!mounted) return;

    print('✅ User type saved successfully');

    // Navigate to appropriate home page
    if (userType == 'driver') {
      Navigator.pushNamedAndRemoveUntil(context, '/driver', (route) => false);
    } else {
      Navigator.pushNamedAndRemoveUntil(context, '/passenger', (route) => false);
    }
    
  } catch (e) {
    print('❌ Error selecting user type: $e');
    
    if (!mounted) return;
    
    setState(() {
      _isLoading = false;
    });
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Error: ${e.toString()}'),
        backgroundColor: Colors.red,
      ),
    );
  }
}

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFFFFF),
      body: SafeArea(
        child: _isCheckingExistingType
            ? const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Loading...'),
                  ],
                ),
              )
            : _isLoading
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Setting up your account...'),
                      ],
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: IntrinsicHeight(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
                              child: Column(
                                children: [
                                  const SizedBox(height: 20),
                                  
                                  // Logo
                                  FractionallySizedBox(
                                    widthFactor: 0.4,
                                    child: Image.asset(
                                      'lib/assets/images/Logo1.png',
                                      fit: BoxFit.contain,
                                      errorBuilder: (context, error, stackTrace) {
                                        return Icon(
                                          Icons.local_taxi,
                                          size: 80,
                                          color: Colors.grey[400],
                                        );
                                      },
                                    ),
                                  ),
                                  
                                  const SizedBox(height: 30),
                                  
                                  // Title
                                  Text(
                                    'HOW WOULD YOU\nLIKE TO USE JUMP?',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.archivoBlack(
                                      fontSize: 24,
                                      letterSpacing: 1.2,
                                      color: const Color(0xFF1A1A1A),
                                      height: 1.3,
                                    ),
                                  ),
                                  
                                  const SizedBox(height: 8),
                                  
                                  Text(
                                    'Choose your experience',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                  
                                  const Spacer(flex: 2),
                                  
                                  // Get a Ride Option (Passenger)
                                  _buildOptionCard(
                                    context: context,
                                    title: 'GET A RIDE',
                                    subtitle: 'Request rides instantly',
                                    icon: Icons.directions_car_rounded,
                                    color: const Color(0xFF1185FE),
                                    onTap: () => _selectUserType('passenger'),
                                  ),
                                  
                                  const SizedBox(height: 16),
                                  
                                  // Drive Option (Driver)
                                  _buildOptionCard(
                                    context: context,
                                    title: 'DRIVE & EARN',
                                    subtitle: 'Start earning as a driver',
                                    icon: Icons.local_taxi_rounded,
                                    color: const Color(0xFFFF0000),
                                    onTap: () => _selectUserType('driver'),
                                  ),
                                  
                                  const Spacer(flex: 1),
                                  
                                  // Sign Out Button
                                  TextButton(
                                    onPressed: () async {
                                      await IntegratedAuthService.logout();
                                      if (!context.mounted) return;
                                      Navigator.of(context).pushReplacementNamed('/auth');
                                    },
                                    child: Text(
                                      'Sign Out',
                                      style: TextStyle(
                                        color: Colors.grey[600],
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  
                                  const SizedBox(height: 12),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }

  Widget _buildOptionCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.2),
              blurRadius: 15,
              offset: const Offset(0, 6),
            ),
          ],
          border: Border.all(
            color: color.withOpacity(0.3),
            width: 2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 36,
                color: color,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: GoogleFonts.archivoBlack(
                fontSize: 20,
                letterSpacing: 1.2,
                color: const Color(0xFF1A1A1A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }
}