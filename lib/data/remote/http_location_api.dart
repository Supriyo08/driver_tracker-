import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/location_record.dart';
import 'location_api.dart';

/// Real REST client, used when the app is started with
/// `--dart-define=API_BASE_URL=https://example.com/api/`.
///
/// Contract:
///   POST {base}/locations/batch   {"records": [ {id, lat, lng, accuracy, recordedAt}, ... ]}
///   200 -> {"accepted": ["<id>", ...]}  // includes ids the server already had
class HttpLocationApi implements LocationApi {
  HttpLocationApi({
    required this.baseUri,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final Uri baseUri;
  final Duration timeout;
  final http.Client _client;

  @override
  Future<UploadResult> upload(List<LocationRecord> records) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            baseUri.resolve('locations/batch'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'records': records.map((r) => r.toApiJson()).toList(),
            }),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const SyncApiException('Request timed out');
    } on http.ClientException catch (e) {
      throw SyncApiException('Network error: ${e.message}');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SyncApiException('HTTP ${response.statusCode}');
    }

    try {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final accepted = (body['accepted'] as List<dynamic>).cast<String>();
      return UploadResult(accepted.toSet());
    } on Object catch (e) {
      throw SyncApiException('Malformed response: $e');
    }
  }
}
