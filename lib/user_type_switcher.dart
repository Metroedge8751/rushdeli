// lib/widgets/user_type_switcher.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/intergratedAuthService.dart';

class UserTypeSwitcher extends StatelessWidget {
  final String currentUserType;
  final VoidCallback onSwitched;

  const UserTypeSwitcher({
    Key? key,
    required this.currentUserType,
    required this.onSwitched,
  }) : super(key: key);

  Future<void> _showSwitchDialog(BuildContext context) async {
    final targetType = currentUserType == 'driver' ? 'passenger' : 'driver';
    final targetLabel = currentUserType == 'driver' ? 'Passenger' : 'Driver';
    
    // Check for active rides before switching
    final hasActiveRide = await _checkActiveRide();
    
    if (hasActiveRide && context.mounted) {
      _showActiveRideWarning(context);
      return;
    }

    if (!context.mounted) return;

    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(
              targetType == 'driver' 
                  ? Icons.local_taxi_rounded 
                  : Icons.directions_car_rounded,
              color: targetType == 'driver' 
                  ? Color(0xFFFF0000) 
                  : Color(0xFF1185FE),
              size: 28,
            ),
            SizedBox(width: 12),
            Text('Switch to $targetLabel?'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are about to switch from ${currentUserType == 'driver' ? 'Driver' : 'Passenger'} mode to $targetLabel mode.',
              style: TextStyle(fontSize: 15),
            ),
            SizedBox(height: 16),
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.blue.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.blue, size: 20),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Your current profile will be preserved. You can switch back anytime.',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.blue[700],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: targetType == 'driver' 
                  ? Color(0xFFFF0000) 
                  : Color(0xFF1185FE),
            ),
            child: Text(
              'SWITCH TO ${targetLabel.toUpperCase()}',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      await _performSwitch(context, targetType);
    }
  }

  Future<bool> _checkActiveRide() async {
    try {
      if (currentUserType == 'driver') {
        // Check if driver has an active ride
        final driverData = await IntegratedAuthService.getDriverData();
        return driverData?['currentRideId'] != null;
      }
      // For passengers, you could add similar logic if needed
      return false;
    } catch (e) {
      print('Error checking active ride: $e');
      return false;
    }
  }

  void _showActiveRideWarning(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
            SizedBox(width: 12),
            Text('Active Ride'),
          ],
        ),
        content: Text(
          'You have an active ride in progress. Please complete it before switching modes.',
          style: TextStyle(fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _performSwitch(BuildContext context, String targetType) async {
    if (!ConnectivityService.checkAndNotify(context,
        customMessage: 'Internet connection required to switch modes')) {
      return;
    }

    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Container(
          padding: EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                color: targetType == 'driver' 
                    ? Color(0xFFFF0000) 
                    : Color(0xFF1185FE),
              ),
              SizedBox(height: 16),
              Text(
                'Switching modes...',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // If switching to driver, ensure driver profile exists
      if (targetType == 'driver') {
        final driverData = await IntegratedAuthService.getDriverData();
        if (driverData == null) {
          // No driver profile exists
          if (context.mounted) {
            Navigator.pop(context); // Close loading dialog
            _showNoDriverProfileDialog(context);
          }
          return;
        }
      }

      // Perform the switch
      await IntegratedAuthService.setUserType(targetType);

      if (context.mounted) {
        Navigator.pop(context); // Close loading dialog
        
        // Show success message
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Switched to ${targetType == 'driver' ? 'Driver' : 'Passenger'} mode!',
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Trigger callback to navigate
        onSwitched();
      }
    } catch (e) {
      print('Error switching user type: $e');
      
      if (context.mounted) {
        Navigator.pop(context); // Close loading dialog
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to switch modes. Please try again.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // In user_type_switcher.dart, update _showNoDriverProfileDialog method:

void _showNoDriverProfileDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.info_outline, color: Colors.orange, size: 28),
          SizedBox(width: 12),
          Text('No Driver Profile'),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You need to register as a driver first.',
            style: TextStyle(fontSize: 15),
          ),
          SizedBox(height: 12),
          Text(
            'Quick registration includes:',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 8),
          _buildRequirement('Select vehicle type'),
          _buildRequirement('Enter vehicle number'),
          _buildRequirement('Optional: Vehicle color'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('CANCEL'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context); // Close dialog
            Navigator.pushNamed(context, '/driver-registration'); // ← Navigate to registration
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Color(0xFFFF0000),
          ),
          child: Text('REGISTER NOW', style: TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
}

  Widget _buildRequirement(String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, size: 16, color: Colors.grey[600]),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: Colors.grey[700]),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
    onTap: () => _showSwitchDialog(context),
    child: Icon(
      Icons.swap_horiz_rounded,
      size: 24, // Adjust size as needed
      color: Colors.black,
    ),
  );
}
  }
