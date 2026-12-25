import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/core/config/api_config.dart';

void main() {
  test(
    'release requires explicit HTTPS and rejects local or credential URLs',
    () {
      for (final value in [
        '',
        'http://api.example.com',
        'https://localhost',
        'https://10.0.2.2',
        'https://user:pass@api.example.com',
        'https://api.example.com?key=secret',
      ]) {
        expect(
          () => ApiConfig.validateReleaseUrl(value, release: true),
          throwsStateError,
        );
      }
      expect(
        () => ApiConfig.validateReleaseUrl(
          'https://api.example.com',
          release: true,
        ),
        returnsNormally,
      );
      expect(
        () => ApiConfig.validateReleaseUrl('', release: false),
        returnsNormally,
      );
    },
  );
}
