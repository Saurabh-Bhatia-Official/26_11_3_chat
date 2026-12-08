import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../widgets/custom_image_picker_dialog.dart';

class PickedFileData {
  final Uint8List bytes;
  final String name;
  final int size;
  final String? extension;

  const PickedFileData({
    required this.bytes,
    required this.name,
    required this.size,
    this.extension,
  });

  String get resolvedExtension {
    if (extension != null && extension!.isNotEmpty) {
      return extension!.toLowerCase();
    }
    return name.contains('.') ? name.split('.').last.toLowerCase() : '';
  }

  String get dataUri {
    final ext = resolvedExtension.isNotEmpty ? resolvedExtension : 'png';
    final mime = switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'svg' => 'image/svg+xml',
      'pdf' => 'application/pdf',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'ogg' => 'audio/ogg',
      'webm' => 'audio/webm',
      'mp4' => 'video/mp4',
      _ => 'application/octet-stream',
    };
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }
}

class FilePickerHelper {
  static Future<PickedFileData?> Function()? mockPickImage;
  static Future<PickedFileData?> Function()? mockPickFile;

  static Future<PickedFileData?> pickImage({
    BuildContext? context,
    String title = 'Select Image',
    List<String>? allowedExtensions,
  }) async {
    if (mockPickImage != null) {
      return await mockPickImage!();
    }

    if (context != null && context.mounted) {
      try {
        final customResult = await CustomImagePickerDialog.pickSingleImage(
          context,
          title: title,
          allowedExtensions: allowedExtensions,
        );
        if (customResult != null) {
          return customResult;
        }
      } catch (e) {
        debugPrint('[FilePickerHelper] CustomImagePicker notice: $e');
      }
    }

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked != null) {
        final bytes = await picked.readAsBytes();
        if (bytes.isNotEmpty) {
          final name = picked.name.isNotEmpty ? picked.name : 'image.png';
          final ext = name.contains('.')
              ? name.split('.').last.toLowerCase()
              : 'png';
          return PickedFileData(
            bytes: bytes,
            name: name,
            size: bytes.length,
            extension: ext,
          );
        }
      }
    } catch (e) {
      debugPrint('ImagePicker notice (falling back to FilePicker): $e');
    }

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions:
            allowedExtensions ?? ['jpg', 'jpeg', 'png', 'webp', 'gif'],
      );
      if (files.isNotEmpty) {
        final file = files.first;
        final bytes = await file.readAsBytes();
        final len = (await file.length()) ?? bytes.length;
        if (bytes.isNotEmpty) {
          return PickedFileData(
            bytes: bytes,
            name: file.name,
            size: len,
            extension: file.extension?.toLowerCase(),
          );
        }
      }
    } catch (e) {
      debugPrint('FilePicker pickImage error: $e');
    }

    return null;
  }

  static Future<List<PickedFileData>> pickMultipleImages({
    BuildContext? context,
    String title = 'Select Images',
    int maxImages = 5,
    List<String>? allowedExtensions,
  }) async {
    if (context != null && context.mounted) {
      try {
        return await CustomImagePickerDialog.pickMultipleImages(
          context,
          title: title,
          maxImages: maxImages,
          allowedExtensions: allowedExtensions,
        );
      } catch (e) {
        debugPrint('[FilePickerHelper] Custom multiple picker notice: $e');
      }
    }

    final single = await pickImage(
      context: context,
      allowedExtensions: allowedExtensions,
    );
    return single != null ? [single] : [];
  }

  static Future<PickedFileData?> pickDocument({
    List<String>? allowedExtensions,
  }) async {
    if (mockPickFile != null) {
      return await mockPickFile!();
    }

    try {
      final files = await FilePicker.pickFiles(
        type: (allowedExtensions != null && allowedExtensions.isNotEmpty)
            ? FileType.custom
            : FileType.any,
        allowedExtensions: allowedExtensions,
      );
      if (files.isNotEmpty) {
        final file = files.first;
        final bytes = await file.readAsBytes();
        final len = (await file.length()) ?? bytes.length;
        if (bytes.isNotEmpty) {
          return PickedFileData(
            bytes: bytes,
            name: file.name,
            size: len,
            extension: file.extension?.toLowerCase(),
          );
        }
      }
    } catch (e) {
      debugPrint('FilePicker pickDocument error: $e');
    }
    return null;
  }

  static Future<List<PickedFileData>> pickMultipleFiles({
    List<String>? allowedExtensions,
    int maxFiles = 10,
  }) async {
    try {
      final files = await FilePicker.pickFiles(
        type: (allowedExtensions != null && allowedExtensions.isNotEmpty)
            ? FileType.custom
            : FileType.any,
        allowedExtensions: allowedExtensions,
      );
      final results = <PickedFileData>[];
      for (final file in files.take(maxFiles)) {
        final bytes = await file.readAsBytes();
        final len = (await file.length()) ?? bytes.length;
        if (bytes.isNotEmpty) {
          results.add(
            PickedFileData(
              bytes: bytes,
              name: file.name,
              size: len,
              extension: file.extension?.toLowerCase(),
            ),
          );
        }
      }
      return results;
    } catch (e) {
      debugPrint('FilePicker pickMultipleFiles error: $e');
      return [];
    }
  }

  static Future<PickedFileData?> pickAudio() async {
    return pickDocument(
      allowedExtensions: ['webm', 'wav', 'mp3', 'ogg', 'm4a', 'aac', 'flac'],
    );
  }

  static Future<PickedFileData?> pickVideo() async {
    return pickDocument(
      allowedExtensions: ['mp4', 'webm', 'mov', 'avi', 'mkv', 'm4v'],
    );
  }
}
