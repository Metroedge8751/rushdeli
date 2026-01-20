// lib/profile_avatar.dart
import 'dart:convert';
import 'package:flutter/material.dart';

class ProfileAvatar extends StatelessWidget {
  final String? base64Image;
  final String displayName;
  final double radius;
  final Color? backgroundColor;

  const ProfileAvatar({
    Key? key,
    this.base64Image,
    required this.displayName,
    this.radius = 24,
    this.backgroundColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (base64Image != null && base64Image!.isNotEmpty) {
      try {
        String cleanBase64 = base64Image!;
        if (cleanBase64.contains(',')) {
          cleanBase64 = cleanBase64.split(',').last;
        }
        cleanBase64 = cleanBase64.replaceAll(RegExp(r'\s+'), '');
        
        final imageBytes = base64Decode(cleanBase64);
        
        return Container(
          width: radius * 2,
          height: radius * 2,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: backgroundColor ?? Color(0xFFFF0000), width: 2),
          ),
          child: ClipOval(
            child: Image.memory(
              imageBytes,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _buildPlaceholder(),
            ),
          ),
        );
      } catch (e) {
        return _buildPlaceholder();
      }
    }
    
    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor ?? Color(0xFFFF0000),
      child: Text(
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U',
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 0.8,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}