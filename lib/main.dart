import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:rush_deli/auth_page.dart';
import 'package:rush_deli/connectivity_service.dart';
import 'package:rush_deli/driver_home_page.dart';
import 'package:rush_deli/driver_registration_page.dart';
import 'package:rush_deli/firebase_options.dart';
import 'package:rush_deli/passengerHomePage.dart';
import 'package:rush_deli/splash_screen.dart';
import 'package:rush_deli/userType.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Firebase
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  
  // Initialize OneSignal
  await _initializeOneSignal();
  await ConnectivityService().initialize();
  
  runApp(MyApp());
}

/// Initialize OneSignal and set up listeners
Future<void> _initializeOneSignal() async {
  try {
    print('🔔 Initializing OneSignal...');
    
    // Initialize with your App ID
    OneSignal.initialize("59964e6c-dda7-408d-8537-418d242d723a");
    
    // Request notification permissions
    await OneSignal.Notifications.requestPermission(true);
    
    // Listen for subscription changes and save player ID
    OneSignal.User.pushSubscription.addObserver((state) async {
      print('📱 OneSignal subscription state changed');
      
      if (state.current.id != null) {
        String playerId = state.current.id!;
        print('✅ OneSignal Player ID obtained: $playerId');
        
        // Save player ID to Firestore
        await _savePlayerIdToFirestore(playerId);
      } else {
        print('⚠️ OneSignal Player ID is null');
      }
    });
    
    // Handle notification opened (when user taps notification)
    OneSignal.Notifications.addClickListener((event) {
      print('🔔 Notification clicked');
      print('   Type: ${event.notification.additionalData?['type']}');
      print('   Data: ${event.notification.additionalData}');
      
      // Handle different notification types
      _handleNotificationClick(event.notification.additionalData);
    });
    
    // Handle notification received while app is open
    OneSignal.Notifications.addForegroundWillDisplayListener((event) {
      print('🔔 Notification received in foreground');
      // You can customize if notification shows in foreground
      event.preventDefault(); // Prevent default behavior
      event.notification.display(); // Then manually display it
    });
    
    print('✅ OneSignal initialized successfully');
  } catch (e) {
    print('❌ Error initializing OneSignal: $e');
  }
}

/// Save OneSignal Player ID to Firestore
Future<void> _savePlayerIdToFirestore(String playerId) async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      print('⚠️ No user logged in, cannot save player ID');
      return;
    }
    
    print('💾 Saving player ID to Firestore for user: ${user.uid}');
    
    // Save to users collection
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .set({
      'oneSignalPlayerId': playerId,
      'pushSubscriptionId': playerId, // Backup field name
      'lastPlayerIdUpdate': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    
    // Also save to drivers collection if user is a driver
    final userDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();
    
    if (userDoc.exists && userDoc.data()?['userType'] == 'driver') {
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(user.uid)
          .set({
        'oneSignalPlayerId': playerId,
        'pushSubscriptionId': playerId,
        'lastPlayerIdUpdate': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      
      print('✅ Player ID saved to both users and drivers collections');
    } else {
      print('✅ Player ID saved to users collection');
    }
  } catch (e) {
    print('❌ Error saving player ID to Firestore: $e');
  }
}

/// Handle notification click events
void _handleNotificationClick(Map<String, dynamic>? data) {
  if (data == null) return;
  
  String? type = data['type'];
  print('📲 Handling notification type: $type');
  
  // You can add navigation logic here based on notification type
  switch (type) {
    case 'new_ride_request':
      print('   → Navigate to ride requests');
      // Navigation will be handled by the app's navigation system
      break;
    case 'driver_accepted':
      print('   → Navigate to active ride');
      break;
    default:
      print('   → Unknown notification type');
  }
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jump',
      debugShowCheckedModeBanner: false,
      initialRoute: '/splash',
      routes: {
        '/splash': (context) => SplashScreen(),
        '/auth': (context) => AuthPage(),
        '/user-type': (context) => UserTypeSelectionPage(),
        '/passenger': (context) => PassengerHomePage(),
        '/driver': (context) => DriverHomePage(),
        '/driver-registration': (context) => DriverRegistrationPage(),
      },
      // ✅ ADD THIS: Wraps entire app with connectivity banner
      builder: (context, child) {
        return ConnectivityBanner(
          child: child ?? SizedBox(),
        );
      },
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});
  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _counter = 0;

  void _incrementCounter() {
    setState(() {
      _counter++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(widget.title),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text('You have pushed the button this many times:'),
            Text(
              '$_counter',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _incrementCounter,
        tooltip: 'Increment',
        child: const Icon(Icons.add),
      ),
    );
  }
}