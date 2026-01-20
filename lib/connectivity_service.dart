// lib/services/connectivity_service.dart
import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

/// Service to monitor internet connectivity and provide user feedback
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  
  // Current connectivity status
  bool _isConnected = true;
  bool get isConnected => _isConnected;
  
  // Stream controller for connectivity changes
  final StreamController<bool> _connectionController = StreamController<bool>.broadcast();
  Stream<bool> get connectionStream => _connectionController.stream;

  /// Initialize connectivity monitoring
  Future<void> initialize() async {
    print('🌐 Initializing connectivity service...');
    
    // Check initial connectivity
    final result = await _connectivity.checkConnectivity();
    _updateConnectionStatus(result);
    
    // Listen for changes
    _subscription = _connectivity.onConnectivityChanged.listen((List<ConnectivityResult> results) {
      _updateConnectionStatus(results);
    });
  }

  void _updateConnectionStatus(List<ConnectivityResult> results) {
    final wasConnected = _isConnected;
    _isConnected = results.isNotEmpty && results.first != ConnectivityResult.none;
    
    if (wasConnected != _isConnected) {
      print(_isConnected ? '✅ Internet connected' : '❌ Internet disconnected');
      _connectionController.add(_isConnected);
    }
  }

  /// Dispose resources
  void dispose() {
    _subscription?.cancel();
    _connectionController.close();
  }

  /// Check if connected and show error if not
  static bool checkAndNotify(BuildContext context, {String? customMessage}) {
    final instance = ConnectivityService();
    
    if (!instance.isConnected) {
      _showNoInternetSnackBar(context, customMessage);
      return false;
    }
    return true;
  }

  /// Show no internet SnackBar
  static void _showNoInternetSnackBar(BuildContext context, String? customMessage) {
    if (!context.mounted) return;
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.wifi_off, color: Colors.white),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Internet Connection',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    customMessage ?? 'Please check your connection and try again',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        backgroundColor: Colors.red.shade700,
        duration: Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'SETTINGS',
          textColor: Colors.white,
          onPressed: () {
            // Open settings - platform specific
            // You can use app_settings package
          },
        ),
      ),
    );
  }

  /// Execute action with connectivity check
  static Future<T?> executeWithConnectivity<T>(
    BuildContext context, {
    required Future<T> Function() action,
    String? errorMessage,
  }) async {
    if (!checkAndNotify(context, customMessage: errorMessage)) {
      return null;
    }
    
    try {
      return await action();
    } catch (e) {
      if (e.toString().contains('network') || 
          e.toString().contains('connection') ||
          e.toString().contains('timeout')) {
        _showNoInternetSnackBar(context, 'Network error: Please check your connection');
      }
      rethrow;
    }
  }
}

/// Widget that shows connectivity status banner
class ConnectivityBanner extends StatefulWidget {
  final Widget child;
  
  const ConnectivityBanner({
    Key? key,
    required this.child,
  }) : super(key: key);

  @override
  State<ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends State<ConnectivityBanner> {
  late StreamSubscription<bool> _subscription;
  bool _isConnected = true;
  bool _showBanner = false;

  @override
  void initState() {
    super.initState();
    _subscription = ConnectivityService().connectionStream.listen((isConnected) {
      setState(() {
        _isConnected = isConnected;
        _showBanner = !isConnected;
      });
      
      // Auto-hide banner after reconnection
      if (isConnected && _showBanner) {
        Future.delayed(Duration(seconds: 3), () {
          if (mounted) {
            setState(() => _showBanner = false);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedContainer(
          duration: Duration(milliseconds: 300),
          height: _showBanner ? 40 : 0,
          child: AnimatedOpacity(
            opacity: _showBanner ? 1.0 : 0.0,
            duration: Duration(milliseconds: 300),
            child: Container(
              color: _isConnected ? Colors.green : Colors.red.shade700,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _isConnected ? Icons.wifi : Icons.wifi_off,
                    color: Colors.white,
                    size: 16,
                  ),
                  SizedBox(width: 8),
                  Text(
                    _isConnected 
                        ? 'Back online' 
                        : 'No internet connection',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}