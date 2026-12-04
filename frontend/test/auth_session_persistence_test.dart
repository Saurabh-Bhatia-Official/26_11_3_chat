import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/models.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/network_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'saved_auth_password': 'legacy-password',
    });
    NetworkService.mockHasInternet = true;
    NetworkService.mockRequestHandler = null;
    await ApiService.logout();
  });

  tearDown(() {
    NetworkService.mockHasInternet = null;
    NetworkService.mockRequestHandler = null;
  });

  test('remember me persists only the token, user and username', () async {
    NetworkService.mockRequestHandler = () async => _loginResponse();

    await ApiService.login(
      username: 'alice',
      password: 'passphrase',
      rememberMe: true,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('saved_auth_jwt_token'), 'session-token');
    expect(prefs.getString('saved_auth_user_json'), isNotNull);
    expect(prefs.getString('saved_auth_username'), 'alice');
    expect(prefs.getString('saved_auth_password'), isNull);
    expect((await ApiService.getSavedCredentials())['password'], isEmpty);
  });

  test('disabling remember me keeps the session in memory only', () async {
    NetworkService.mockRequestHandler = () async => _loginResponse();

    await ApiService.login(
      username: 'alice',
      password: 'passphrase',
      rememberMe: false,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(ApiService.currentUser.username, 'alice');
    expect(ApiService.authToken, 'session-token');
    expect(prefs.getString('saved_auth_jwt_token'), isNull);
    expect(prefs.getString('saved_auth_user_json'), isNull);
    expect(prefs.getString('saved_auth_username'), isNull);
    expect(prefs.getBool('saved_auth_remember_me'), isFalse);
  });

  test(
    'profile changes are not reported as successful when the server rejects them',
    () async {
      ApiService.currentUser = UserModel(
        id: 'alice-id',
        username: 'alice',
        displayName: 'Alice',
      );
      NetworkService.mockRequestHandler = () async =>
          http.Response(jsonEncode({'error': 'Backend unavailable'}), 503);

      await expectLater(
        ApiService.updateProfile(displayName: 'Changed'),
        throwsA(isA<ServerUnavailableException>()),
      );
      expect(ApiService.currentUser.displayName, 'Alice');
    },
  );
}

http.Response _loginResponse() {
  return http.Response(
    jsonEncode({
      'token': 'session-token',
      'user': {'id': 'alice-id', 'username': 'alice', 'displayName': 'Alice'},
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}
