import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import 'api_service.dart';
import 'connectivity/connectivity_platform.dart';
import 'file_downloader/file_downloader.dart';
import 'file_picker_helper.dart';
import 'network_service.dart';

/// Complete authenticated file management service handling single/multiple uploads,
/// progress tracking, authenticated downloads, previews, renames, and deletion.
class FileService {
  static const int maxGeneralBytes = 25 * 1024 * 1024; // 25 MB
  static const int maxMediaBytes = 50 * 1024 * 1024; // 50 MB for video/audio

  static const Set<String> allowedExtensions = {
    'jpg', 'jpeg', 'png', 'gif', 'webp',
    'pdf', 'doc', 'docx', 'txt', 'rtf',
    'xls', 'xlsx', 'csv',
    'ppt', 'pptx',
    'mp4', 'mov', 'webm',
    'mp3', 'wav', 'm4a', 'aac',
    'zip', 'rar', '7z',
  };

  static const Set<String> _largeMediaExtensions = {
    'mp4', 'mov', 'webm', 'mp3', 'wav', 'm4a', 'aac',
  };

  static String? validateUploadInput(int sizeBytes, String filename) {
    if (sizeBytes <= 0) return 'Cannot upload an empty file.';
    final ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase().trim()
        : '';
    if (ext.isEmpty || !allowedExtensions.contains(ext)) {
      return 'Unsupported file format ".$ext". Allowed: JPG, PNG, GIF, WEBP, PDF, DOC, DOCX, TXT, RTF, XLS, XLSX, CSV, PPT, PPTX, MP4, MOV, WEBM, MP3, WAV, M4A, AAC, ZIP, RAR, 7Z.';
    }
    final maxAllowed = _largeMediaExtensions.contains(ext)
        ? maxMediaBytes
        : maxGeneralBytes;
    if (sizeBytes > maxAllowed) {
      final mb = maxAllowed ~/ (1024 * 1024);
      return 'File exceeds the ${mb} MB size limit for .$ext files.';
    }
    return null;
  }

  static Future<FileMetadataModel> uploadFile(
    Uint8List bytes,
    String filename, {
    String? conversationId,
    String folder = 'attachments',
    void Function(double progress)? onProgress,
  }) async {
    final validationError = validateUploadInput(bytes.length, filename);
    if (validationError != null) {
      throw BackendApplicationException(
        validationError,
        statusCode: 400,
      );
    }

    try {
      onProgress?.call(0.15);
      final uri = Uri.parse('${ApiService.baseUrl}/files/upload');
      final request = http.MultipartRequest('POST', uri);
      final token = ApiService.authToken;
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      request.fields['folder'] = folder;
      if (conversationId != null && conversationId.isNotEmpty) {
        request.fields['conversationId'] = conversationId;
      }
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );

      onProgress?.call(0.45);
      final streamed = await request.send().timeout(
        const Duration(seconds: 45),
      );
      onProgress?.call(0.85);
      final response = await http.Response.fromStream(streamed);
      onProgress?.call(1.0);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return FileMetadataModel.fromJson(data);
      }

      if (response.statusCode == 401 && await ApiService.refreshToken()) {
        return await uploadFile(
          bytes,
          filename,
          conversationId: conversationId,
          folder: folder,
          onProgress: onProgress,
        );
      }

      final err = await NetworkService.getErrorMessage(null, response: response);
      throw BackendApplicationException(err, statusCode: response.statusCode);
    } catch (e) {
      if (e is AppException || e is FormatException) rethrow;
      final hasInternet = await ConnectivityPlatform.isInternetConnected();
      if (!hasInternet) throw NoInternetException();
      throw ServerUnavailableException();
    }
  }

  static Future<List<FileMetadataModel>> uploadMultipleFiles(
    List<PickedFileData> files, {
    String? conversationId,
    String folder = 'attachments',
    void Function(int completed, int total)? onProgress,
  }) async {
    final results = <FileMetadataModel>[];
    for (int i = 0; i < files.length; i++) {
      final f = files[i];
      final uploaded = await uploadFile(
        f.bytes,
        f.name,
        conversationId: conversationId,
        folder: folder,
      );
      results.add(uploaded);
      onProgress?.call(i + 1, files.length);
    }
    return results;
  }

  static Future<List<FileMetadataModel>> getConversationFiles(
    String conversationId,
  ) async {
    return NetworkService.execute<List<FileMetadataModel>>(
      request: () => http
          .get(
            Uri.parse('${ApiService.baseUrl}/files/conversation/$conversationId'),
            headers: ApiService.authHeaders,
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) {
        final List list = jsonDecode(res.body);
        return list
            .map((e) => FileMetadataModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
      defaultErrorMessage: 'Could not load conversation files',
    );
  }

  static Future<List<FileMetadataModel>> getAccessibleFiles({
    String? category,
    String? conversationId,
    String? query,
    String sortBy = 'date',
    String sortDir = 'desc',
  }) async {
    final params = <String, String>{
      'sortBy': sortBy,
      'sortDir': sortDir,
    };
    if (category != null && category.isNotEmpty && category != 'ALL') {
      params['category'] = category;
    }
    if (conversationId != null && conversationId.isNotEmpty) {
      params['conversationId'] = conversationId;
    }
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final uri = Uri.parse('${ApiService.baseUrl}/files/accessible')
        .replace(queryParameters: params);
    return NetworkService.execute<List<FileMetadataModel>>(
      request: () => http
          .get(uri, headers: ApiService.authHeaders)
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) {
        final List list = jsonDecode(res.body);
        return list
            .map((e) => FileMetadataModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
      defaultErrorMessage: 'Could not load organized files',
    );
  }

  static Future<FileMetadataModel> renameFile(
    String fileId,
    String newName,
  ) async {
    return NetworkService.execute<FileMetadataModel>(
      request: () => http
          .patch(
            Uri.parse('${ApiService.baseUrl}/files/$fileId/rename'),
            headers: ApiService.authHeaders,
            body: jsonEncode({'name': newName}),
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (res) => FileMetadataModel.fromJson(jsonDecode(res.body)),
      defaultErrorMessage: 'Failed to rename file',
    );
  }

  static Future<bool> deleteFile(String fileId) async {
    await NetworkService.execute<bool>(
      request: () => http
          .delete(
            Uri.parse('${ApiService.baseUrl}/files/$fileId'),
            headers: ApiService.authHeaders,
          )
          .timeout(const Duration(seconds: 8)),
      onSuccess: (_) => true,
      defaultErrorMessage: 'Failed to delete file',
    );
    return true;
  }

  /// Downloads bytes via the authenticated backend file proxy (with fallback to direct URL)
  /// and saves them cleanly to the user's device, tracking progress.
  static Future<void> downloadFile({
    String? fileId,
    required String url,
    required String fileName,
    void Function(double progress)? onProgress,
  }) async {
    if (url.startsWith('data:')) {
      onProgress?.call(1.0);
      FileDownloader.downloadUrl(url, fileName);
      return;
    }

    onProgress?.call(0.15);
    final targetUri = (fileId != null && fileId.isNotEmpty)
        ? Uri.parse('${ApiService.baseUrl}/files/$fileId/download')
        : Uri.parse(url);

    try {
      final client = http.Client();
      try {
        final req = http.Request('GET', targetUri);
        if (fileId != null &&
            fileId.isNotEmpty &&
            ApiService.authToken != null &&
            ApiService.authToken!.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer ${ApiService.authToken}';
        }
        final streamed = await client.send(req).timeout(
          const Duration(seconds: 45),
        );

        if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
          final total = streamed.contentLength ?? 0;
          final chunks = <int>[];
          int received = 0;

          await for (final chunk in streamed.stream) {
            chunks.addAll(chunk);
            received += chunk.length;
            if (total > 0) {
              onProgress?.call((received / total).clamp(0.15, 0.98));
            } else {
              onProgress?.call(0.6);
            }
          }

          onProgress?.call(1.0);
          final mime =
              streamed.headers['content-type'] ?? 'application/octet-stream';
          FileDownloader.downloadBytes(
            Uint8List.fromList(chunks),
            fileName,
            mimeType: mime,
          );
          return;
        }
      } finally {
        client.close();
      }
    } catch (_) {}

    // Fallback to direct URL download/open if proxy or CORS prevents byte streaming
    onProgress?.call(1.0);
    FileDownloader.downloadUrl(buildDownloadUrl(fileId: fileId, fallbackUrl: url), fileName);
  }

  static String buildDownloadUrl({
    String? fileId,
    required String fallbackUrl,
  }) {
    if (fileId != null && fileId.isNotEmpty) {
      final token = ApiService.authToken ?? '';
      final qs = token.isNotEmpty ? '?token=${Uri.encodeComponent(token)}' : '';
      return '${ApiService.baseUrl}/files/$fileId/download$qs';
    }
    return fallbackUrl;
  }

  static String buildPreviewUrl({
    String? fileId,
    required String fallbackUrl,
  }) {
    if (fileId != null && fileId.isNotEmpty) {
      final token = ApiService.authToken ?? '';
      final qs = token.isNotEmpty ? '?token=${Uri.encodeComponent(token)}' : '';
      return '${ApiService.baseUrl}/files/$fileId/preview$qs';
    }
    return fallbackUrl;
  }

  static void openInNewTab({String? fileId, required String fallbackUrl}) {
    final target = buildPreviewUrl(fileId: fileId, fallbackUrl: fallbackUrl);
    FileDownloader.openInNewTab(target);
  }
}
