import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/services/my_ip.dart';

void main() {
  group('IP country lookup parsing', () {
    test('accepts and normalizes valid two-letter country codes', () {
      expect(parseIpApiCountry('{"countryCode":"fr"}'), 'FR');
      expect(parseIpApiCountry('{"countryCode":"IR"}'), 'IR');
    });

    test('rejects missing, malformed, and non-country values', () {
      expect(parseIpApiCountry('{"status":"fail"}'), isNull);
      expect(parseIpApiCountry('{"countryCode":"France"}'), isNull);
      expect(parseIpApiCountry('{"countryCode":"USA"}'), isNull);
      expect(parseIpApiCountry('not json'), isNull);
    });

    test('parses ipapi.co plain-text country fallback', () {
      expect(parseIpApiCoCountry('us\n'), 'US');
      expect(parseIpApiCoCountry('IR'), 'IR');
      expect(parseIpApiCoCountry('United States'), isNull);
      expect(parseIpApiCoCountry(''), isNull);
    });
  });
}
