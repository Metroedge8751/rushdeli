// lib/image_picker_helper.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;

class ImagePickerHelper {
  static Future<String?> pickAndCompressImage(BuildContext context) async {
    try {
      print('📸 Starting image picker...');
      
      final ImagePicker picker = ImagePicker();
      
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 400,
        maxHeight: 400,
        imageQuality: 70,
      );

      if (image == null) {
        print('❌ No image selected');
        return null;
      }

      print('✅ Image selected: ${image.path}');

      final bytes = await image.readAsBytes();
      print('📦 Image size: ${bytes.length} bytes');
      
      img.Image? decodedImage = img.decodeImage(bytes);
      if (decodedImage == null) {
        print('❌ Failed to decode image');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to process image'), backgroundColor: Colors.red),
          );
        }
        return null;
      }
      
      print('🖼️ Original: ${decodedImage.width}x${decodedImage.height}');
      
      img.Image resized = img.copyResize(decodedImage, width: 300, height: 300);
      final compressed = img.encodeJpg(resized, quality: 70);
      
      print('🗜️ Compressed: ${compressed.length} bytes');
      
      final base64Image = base64Encode(compressed);
      print('📝 Base64: ${base64Image.length} chars');
      
      if (base64Image.length > 150000) {
        print('⚠️ Image too large');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Image too large. Choose smaller photo.'), backgroundColor: Colors.orange),
          );
        }
        return null;
      }
      
      print('✅ Success!');
      return base64Image;
      
    } catch (e) {
      print('❌ Error: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.toString()}'), backgroundColor: Colors.red),
        );
      }
      return null;
    }
  }
}