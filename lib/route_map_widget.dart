// lib/widgets/route_map_widget.dart
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:rush_deli/location.dart';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shimmer/shimmer.dart';

class RouteMapWidget extends StatefulWidget {
  final Location pickupLocation;
  final Location destinationLocation;
  final double height;

  const RouteMapWidget({
    Key? key,
    required this.pickupLocation,
    required this.destinationLocation,
    this.height = 200,
  }) : super(key: key);

  @override
  State<RouteMapWidget> createState() => _RouteMapWidgetState();
}

class _RouteMapWidgetState extends State<RouteMapWidget> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  bool _isLoadingRoute = true;
  bool _mapReady = false;

  // Replace with your actual Google Maps API key
  static const String _googleApiKey = 'AIzaSyD2P5DEunDRDuSBBHgH24wcE-SkDF_58qU';

  @override
  void initState() {
    super.initState();
    _setupMarkers();
    _getDirections();
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  void _setupMarkers() {
    _markers = {
      Marker(
        markerId: MarkerId('pickup'),
        position: LatLng(
          widget.pickupLocation.latitude,
          widget.pickupLocation.longitude,
        ),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: InfoWindow(
          title: 'Pickup',
          snippet: widget.pickupLocation.name,
        ),
      ),
      Marker(
        markerId: MarkerId('destination'),
        position: LatLng(
          widget.destinationLocation.latitude,
          widget.destinationLocation.longitude,
        ),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        infoWindow: InfoWindow(
          title: 'Destination',
          snippet: widget.destinationLocation.name,
        ),
      ),
    };
  }

  Future<void> _getDirections() async {
    setState(() {
      _isLoadingRoute = true;
    });

    try {
      final origin = '${widget.pickupLocation.latitude},${widget.pickupLocation.longitude}';
      final destination = '${widget.destinationLocation.latitude},${widget.destinationLocation.longitude}';
      
      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/directions/json?'
        'origin=$origin&'
        'destination=$destination&'
        'key=$_googleApiKey'
      );

      print('🗺️ Fetching directions from Google Maps API...');
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        print('📍 API Response Status: ${data['status']}');
        
        if (data['status'] == 'OK' && data['routes'].isNotEmpty) {
          final points = data['routes'][0]['overview_polyline']['points'];
          final List<LatLng> routePoints = _decodePolyline(points);
          
          print('✅ Decoded ${routePoints.length} route points');
          
          setState(() {
            _polylines = {
              Polyline(
                polylineId: PolylineId('route'),
                points: routePoints,
                color: Color(0xFFFF4444),
                width: 5,
                startCap: Cap.roundCap,
                endCap: Cap.roundCap,
                jointType: JointType.round,
              ),
            };
            _isLoadingRoute = false;
          });
          
          // Fit map to route after a short delay
          Future.delayed(Duration(milliseconds: 500), () {
            _fitMapToBounds();
          });
        } else {
          print('⚠️ API returned no routes. Status: ${data['status']}');
          if (data['error_message'] != null) {
            print('Error message: ${data['error_message']}');
          }
          _createStraightLinePolyline();
        }
      } else {
        print('❌ API request failed with status: ${response.statusCode}');
        _createStraightLinePolyline();
      }
    } catch (e) {
      print('❌ Error getting directions: $e');
      _createStraightLinePolyline();
    }
  }

  void _createStraightLinePolyline() {
    print('📏 Creating fallback straight line polyline');
    setState(() {
      _polylines = {
        Polyline(
          polylineId: PolylineId('route'),
          points: [
            LatLng(
              widget.pickupLocation.latitude,
              widget.pickupLocation.longitude,
            ),
            LatLng(
              widget.destinationLocation.latitude,
              widget.destinationLocation.longitude,
            ),
          ],
          color: Color(0xFFFF4444),
          width: 5,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
        ),
      };
      _isLoadingRoute = false;
    });
  }

  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length;
    int lat = 0, lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    setState(() {
      _mapReady = true;
    });
  }

  void _fitMapToBounds() {
    if (_mapController == null) return;

    double minLat = widget.pickupLocation.latitude < widget.destinationLocation.latitude
        ? widget.pickupLocation.latitude
        : widget.destinationLocation.latitude;
    double maxLat = widget.pickupLocation.latitude > widget.destinationLocation.latitude
        ? widget.pickupLocation.latitude
        : widget.destinationLocation.latitude;
    double minLng = widget.pickupLocation.longitude < widget.destinationLocation.longitude
        ? widget.pickupLocation.longitude
        : widget.destinationLocation.longitude;
    double maxLng = widget.pickupLocation.longitude > widget.destinationLocation.longitude
        ? widget.pickupLocation.longitude
        : widget.destinationLocation.longitude;

    LatLngBounds bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 80),
    );
  }

  Widget _buildShimmerPlaceholder() {
    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Shimmer.fromColors(
          baseColor: Color(0xFFE5E7EB),
          highlightColor: Color(0xFFF9FAFB),
          period: Duration(milliseconds: 1500),
          child: Container(
            width: double.infinity,
            height: widget.height,
            color: Colors.white,
            child: Stack(
              children: [
                // Fake map background pattern
                Positioned.fill(
                  child: CustomPaint(
                    painter: MapPatternPainter(),
                  ),
                ),
                
                // Shimmer overlay with route-like elements
                Positioned(
                  top: 30,
                  left: 20,
                  child: Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 8),
                      Container(
                        width: 100,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ],
                  ),
                ),
                
                Positioned(
                  bottom: 30,
                  right: 20,
                  child: Row(
                    children: [
                      Container(
                        width: 80,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      SizedBox(width: 8),
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
                
                // Fake route line
                Center(
                  child: Transform.rotate(
                    angle: 0.3,
                    child: Container(
                      width: 150,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.6),
                        borderRadius: BorderRadius.circular(2),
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

  @override
  Widget build(BuildContext context) {
    // Show shimmer while loading route OR while map isn't ready
    if (_isLoadingRoute || !_mapReady) {
      return _buildShimmerPlaceholder();
    }

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: GoogleMap(
          onMapCreated: _onMapCreated,
          initialCameraPosition: CameraPosition(
            target: LatLng(
              (widget.pickupLocation.latitude + widget.destinationLocation.latitude) / 2,
              (widget.pickupLocation.longitude + widget.destinationLocation.longitude) / 2,
            ),
            zoom: 12,
          ),
          markers: _markers,
          polylines: _polylines,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
          style: _darkMapStyle,
        ),
      ),
    );
  }

  static const String _darkMapStyle = '''
[
  {
    "featureType": "all",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#ffffff"}]
  },
  {
    "featureType": "all",
    "elementType": "labels.text.stroke",
    "stylers": [{"color": "#000000"}, {"lightness": 13}]
  },
  {
    "featureType": "administrative",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#000000"}]
  },
  {
    "featureType": "administrative",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#144b53"}, {"lightness": 14}, {"weight": 1.4}]
  },
  {
    "featureType": "landscape",
    "elementType": "all",
    "stylers": [{"color": "#08304b"}]
  },
  {
    "featureType": "poi",
    "elementType": "geometry",
    "stylers": [{"color": "#0c4152"}, {"lightness": 5}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#000000"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#0b434f"}, {"lightness": 25}]
  },
  {
    "featureType": "road.arterial",
    "elementType": "geometry.fill",
    "stylers": [{"color": "#000000"}]
  },
  {
    "featureType": "road.arterial",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#0b3d51"}, {"lightness": 16}]
  },
  {
    "featureType": "road.local",
    "elementType": "geometry",
    "stylers": [{"color": "#000000"}]
  },
  {
    "featureType": "transit",
    "elementType": "all",
    "stylers": [{"color": "#146474"}]
  },
  {
    "featureType": "water",
    "elementType": "all",
    "stylers": [{"color": "#021019"}]
  }
]
''';
}

// Custom painter for map-like pattern in shimmer
class MapPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Color(0xFFE5E7EB).withOpacity(0.3)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // Draw grid lines to simulate map
    for (double i = 0; i < size.width; i += 40) {
      canvas.drawLine(
        Offset(i, 0),
        Offset(i, size.height),
        paint,
      );
    }

    for (double i = 0; i < size.height; i += 40) {
      canvas.drawLine(
        Offset(0, i),
        Offset(size.width, i),
        paint,
      );
    }

    // Draw some random "road-like" lines
    final roadPaint = Paint()
      ..color = Color(0xFFD1D5DB).withOpacity(0.4)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(size.width * 0.2, 0),
      Offset(size.width * 0.5, size.height),
      roadPaint,
    );

    canvas.drawLine(
      Offset(0, size.height * 0.3),
      Offset(size.width, size.height * 0.6),
      roadPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}