// lib/pages/splash_screen.dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rush_deli/intergratedAuthService.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({Key? key}) : super(key: key);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    
    // Setup animations
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    _scaleAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );

    _controller.forward();

    // Check authentication after animation
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    // Wait for animation to complete
    await Future.delayed(const Duration(milliseconds: 2000));

    if (!mounted) return;

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        // Not logged in - go to auth page
        Navigator.pushReplacementNamed(context, '/auth');
        return;
      }

      // User is logged in - check their type
      final userType = await IntegratedAuthService.getUserType();

      if (!mounted) return;

      if (userType == null) {
        // Logged in but no type selected
        Navigator.pushReplacementNamed(context, '/user-type');
      } else if (userType == 'driver') {
        Navigator.pushReplacementNamed(context, '/driver');
      } else if (userType == 'passenger') {
        Navigator.pushReplacementNamed(context, '/passenger');
      } else {
        // Unknown type - go to selection
        Navigator.pushReplacementNamed(context, '/user-type');
      }
    } catch (e) {
      print('❌ Error checking auth status: $e');
      if (mounted) {
        Navigator.pushReplacementNamed(context, '/auth');
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.red,
      body: Image.asset(
    'lib/assets/images/Logo1.png',
    width: 100, // Added width/height so it doesn't take over the screen
    height: 100,
    fit: BoxFit.contain,
    errorBuilder: (context, error, stackTrace) {
      return const Icon(
        Icons.local_taxi,
        size: 80,
        color: Colors.white, // Changed to white since the background is red
      );
    },
  ),
    );
  }
}