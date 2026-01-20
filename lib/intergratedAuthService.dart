// lib/intergratedAuthService.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

class IntegratedAuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const String _userTypeKey = 'user_type_preference';

  /// Sign up a new user
  static Future<void> signup({
    required String email,
    required String password,
    required String name,
    required String phone,
  }) async {
    try {
      UserCredential userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      String userId = userCredential.user!.uid;
      await userCredential.user!.updateDisplayName(name);

      // Create user document
      await _firestore.collection('users').doc(userId).set({
        'uid': userId,
        'name': name,
        'email': email,
        'phone': phone,
        'createdAt': FieldValue.serverTimestamp(),
        'lastUpdated': FieldValue.serverTimestamp(),
      });

      // Save OneSignal Player ID
      await _saveOneSignalPlayerId(userId);

      print('✅ User signed up successfully: $userId');
    } on FirebaseAuthException catch (e) {
      print('❌ Signup error: ${e.code}');
      
      switch (e.code) {
        case 'email-already-in-use':
          throw Exception('This email is already registered');
        case 'invalid-email':
          throw Exception('Invalid email address');
        case 'weak-password':
          throw Exception('Password is too weak');
        default:
          throw Exception('Signup failed: ${e.message}');
      }
    } catch (e) {
      print('❌ Unexpected signup error: $e');
      throw Exception('Signup failed. Please try again.');
    }
  }

  /// Login existing user
  static Future<void> login(String email, String password) async {
    try {
      UserCredential userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      String userId = userCredential.user!.uid;
      
      // Save/update OneSignal Player ID after login
      await _saveOneSignalPlayerId(userId);

      print('✅ User logged in successfully: $userId');
    } on FirebaseAuthException catch (e) {
      print('❌ Login error: ${e.code}');
      
      switch (e.code) {
        case 'user-not-found':
          throw Exception('No user found with this email');
        case 'wrong-password':
          throw Exception('Incorrect password');
        case 'invalid-email':
          throw Exception('Invalid email address');
        case 'user-disabled':
          throw Exception('This account has been disabled');
        case 'invalid-credential':
          throw Exception('Invalid email or password');
        default:
          throw Exception('Login failed: ${e.message}');
      }
    } catch (e) {
      print('❌ Unexpected login error: $e');
      throw Exception('Login failed. Please try again.');
    }
  }

  /// Save OneSignal Player ID to Firestore
  static Future<void> _saveOneSignalPlayerId(String userId) async {
    try {
      // Get OneSignal subscription ID
      String? playerId = OneSignal.User.pushSubscription.id;
      
      if (playerId != null) {
        print('💾 Saving OneSignal Player ID: $playerId');
        
        // Save to users collection
        await _firestore.collection('users').doc(userId).set({
          'oneSignalPlayerId': playerId,
          'pushSubscriptionId': playerId,
          'lastPlayerIdUpdate': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        
        // Check if user is a driver and update drivers collection
        final userDoc = await _firestore.collection('users').doc(userId).get();
        if (userDoc.exists && userDoc.data()?['userType'] == 'driver') {
          await _firestore.collection('drivers').doc(userId).set({
            'oneSignalPlayerId': playerId,
            'pushSubscriptionId': playerId,
            'lastPlayerIdUpdate': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          
          print('✅ Player ID saved to both collections');
        }
      } else {
        print('⚠️ OneSignal Player ID not available yet');
        
        // Wait a bit and try again
        await Future.delayed(Duration(seconds: 2));
        playerId = OneSignal.User.pushSubscription.id;
        
        if (playerId != null) {
          await _firestore.collection('users').doc(userId).set({
            'oneSignalPlayerId': playerId,
            'pushSubscriptionId': playerId,
            'lastPlayerIdUpdate': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          
          print('✅ Player ID saved after retry');
        }
      }
    } catch (e) {
      print('❌ Error saving OneSignal Player ID: $e');
    }
  }

  /// Get current user ID
  static String? getCurrentUserId() {
    return _auth.currentUser?.uid;
  }

  /// Set user type for current user
  static Future<void> setUserType(String userType) async {
    final userId = getCurrentUserId();
    if (userId == null) {
      throw Exception('No user logged in');
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userTypeKey, userType);

      await _firestore.collection('users').doc(userId).set({
        'userType': userType,
        'lastUpdated': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (userType == 'driver') {
        // Get OneSignal Player ID
        String? playerId = OneSignal.User.pushSubscription.id;
        
        await _firestore.collection('drivers').doc(userId).set({
          'userId': userId,
          'userType': 'driver',
          'isOnline': false,
          'isAvailable': false,
          'oneSignalPlayerId': playerId,
          'pushSubscriptionId': playerId,
          'lastUpdated': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        
        print('✅ Driver profile created with Player ID: $playerId');
      }

      print('✅ User type set to: $userType');
    } catch (e) {
      print('❌ Error setting user type: $e');
      throw e;
    }
  }

  /// Get user type
  static Future<String?> getUserType() async {
    final userId = getCurrentUserId();
    if (userId == null) {
      return null;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      String? localUserType = prefs.getString(_userTypeKey);

      if (localUserType != null) {
        print('✅ User type from local: $localUserType');
        return localUserType;
      }

      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (userDoc.exists && userDoc.data()?['userType'] != null) {
        String firestoreUserType = userDoc.data()!['userType'];
        await prefs.setString(_userTypeKey, firestoreUserType);
        print('✅ User type from Firestore: $firestoreUserType');
        return firestoreUserType;
      }

      print('⚠️ No user type found');
      return null;
    } catch (e) {
      print('❌ Error getting user type: $e');
      return null;
    }
  }

  /// Get driver data from Firestore
  static Future<Map<String, dynamic>?> getDriverData() async {
    final userId = getCurrentUserId();
    if (userId == null) return null;

    try {
      final driverDoc = await _firestore.collection('drivers').doc(userId).get();
      
      if (driverDoc.exists) {
        return driverDoc.data();
      }
      
      return null;
    } catch (e) {
      print('Error getting driver data: $e');
      return null;
    }
  }

  /// Clear user type
  static Future<void> clearUserType() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_userTypeKey);
      print('✅ User type cleared');
    } catch (e) {
      print('❌ Error clearing user type: $e');
    }
  }

  /// Logout
  static Future<void> logout() async {
    final userId = getCurrentUserId();
    
    try {
      if (userId != null) {
        final userType = await getUserType();
        
        if (userType == 'driver') {
          await _firestore.collection('drivers').doc(userId).update({
            'isOnline': false,
            'isAvailable': false,
            'lastUpdated': FieldValue.serverTimestamp(),
          });
        }
      }

      await clearUserType();
      await _auth.signOut();
      
      print('✅ User logged out');
    } catch (e) {
      print('❌ Error during logout: $e');
      throw e;
    }
  }

  /// Check if user is logged in
  static bool isLoggedIn() {
    return _auth.currentUser != null;
  }

  /// Get current user
  static User? getCurrentUser() {
    return _auth.currentUser;
  }

  /// Force refresh user type from Firestore
  static Future<String?> refreshUserType() async {
    final userId = getCurrentUserId();
    if (userId == null) return null;

    try {
      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (userDoc.exists && userDoc.data()?['userType'] != null) {
        String userType = userDoc.data()!['userType'];
        
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_userTypeKey, userType);
        
        print('✅ User type refreshed: $userType');
        return userType;
      }

      return null;
    } catch (e) {
      print('❌ Error refreshing user type: $e');
      return null;
    }
  }

  /// Validate user type
  static Future<bool> validateUserType() async {
    final userId = getCurrentUserId();
    if (userId == null) return false;

    try {
      final localUserType = await getUserType();
      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (!userDoc.exists) return false;
      
      final firestoreUserType = userDoc.data()?['userType'];
      
      if (localUserType != firestoreUserType) {
        print('⚠️ User type mismatch. Local: $localUserType, Firestore: $firestoreUserType');
        
        if (firestoreUserType != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_userTypeKey, firestoreUserType);
          print('✅ Local user type synced');
        }
      }
      
      return true;
    } catch (e) {
      print('❌ Error validating user type: $e');
      return false;
    }
  }
}