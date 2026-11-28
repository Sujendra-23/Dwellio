import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'domain.dart';
import 'repository.dart';

class DesignService {
  static String apiUrl = const String.fromEnvironment('DWELLIO_API_URL');
  static String token = '';
  static bool enabled = false;
  static bool get canRender =>
      enabled && apiUrl.isNotEmpty && token.length >= 24;
  static Map<String, String> get headers => {'Authorization': 'Bearer $token'};
  static Map<String, dynamic> get settings => {
    'url': apiUrl,
    'token': token,
    'enabled': enabled,
  };
  static void restore(Map<String, dynamic> data) {
    apiUrl = data['url'] ?? const String.fromEnvironment('DWELLIO_API_URL');
    token = data['token'] ?? '';
    enabled = data['enabled'] == true;
  }

  static void configure({
    required String url,
    required String token,
    required bool enabled,
  }) {
    final clean = url.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(clean);
    if (clean.isNotEmpty &&
        (uri == null ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            uri.hasQuery ||
            uri.hasFragment ||
            (uri.scheme != 'https' &&
                !(uri.scheme == 'http' &&
                    [
                      'localhost',
                      '127.0.0.1',
                      if (kDebugMode) '10.0.2.2',
                    ].contains(uri.host))))) {
      throw const FormatException(
        'Use an HTTPS service URL, or localhost for USB testing.',
      );
    }
    if (token.startsWith('sk-') || token.startsWith('sb_secret_')) {
      throw const FormatException(
        'Enter the design service access code, not a provider API key.',
      );
    }
    if (enabled && (clean.isEmpty || token.trim().length < 24)) {
      throw const FormatException(
        'Enter the service URL and its access code (at least 24 characters).',
      );
    }
    apiUrl = clean;
    DesignService.token = token.trim();
    DesignService.enabled = enabled;
  }

  static Future<String> checkConnection() async {
    final response = await http
        .get(Uri.parse('$apiUrl/api/session'), headers: headers)
        .timeout(const Duration(seconds: 12));
    final data = _decode(response);
    return data['aiConfigured'] == true
        ? 'AI service is reachable. Photos are sent only when you request a preview.'
        : 'Service is reachable, but its OpenAI key is not configured yet.';
  }

  static Future<Map<String, dynamic>> requestPreview(
    RoomProject project,
    DesignVersion proposed,
    ProjectRepository repo, {
    String? existingJob,
  }) async {
    if (!canRender) {
      throw const FormatException(
        'Connect the optional AI service to create an image preview.',
      );
    }
    String job = existingJob ?? '';
    if (job.isEmpty) {
      if (proposed.spec.photo == null) {
        throw const FormatException(
          'Add a room photo before generating an AI preview.',
        );
      }
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$apiUrl/api/generate'),
      )..headers.addAll(headers);
      req.fields['payload'] = jsonEncode({
        'projectId': project.id,
        'version': proposed.toJson(),
      });
      req.fields['idempotencyKey'] = proposed.id;
      req.files.add(
        await http.MultipartFile.fromPath(
          'image',
          repo.image(proposed.spec.photo!).path,
        ),
      );
      final response = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 30)),
      );
      final data = _decode(response);
      job = data['id'];
    }
    return {
      'jobId': job,
      'projectId': project.id,
      'version': proposed.toJson(),
    };
  }

  static Future<Map<String, dynamic>> poll(String job) async => _decode(
    await http
        .get(Uri.parse('$apiUrl/api/generate/$job'), headers: headers)
        .timeout(const Duration(seconds: 15)),
  );
  static Future<String> downloadPreview(
    String job,
    ProjectRepository repo,
  ) async {
    final response = await http
        .get(Uri.parse('$apiUrl/api/generate/$job/image'), headers: headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const FormatException(
        'The preview could not be downloaded. Your previous design is unchanged.',
      );
    }
    return repo.savePhoto(response.bodyBytes);
  }

  static Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException(
        'The design service returned an unreadable response.',
      );
    }
    if (response.statusCode >= 400) {
      throw FormatException(
        data['detail'] is String
            ? data['detail']
            : 'The design service could not complete the request.',
      );
    }
    return data;
  }
}
