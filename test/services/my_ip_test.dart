import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/services/my_ip.dart';

void main() {
  group('Connection Info provider parsing', () {
    test('parses IP-API and IP.SB response fields', () {
      expect(
        parseConnectionInfo('{"query":"203.0.113.8","countryCode":"de"}'),
        (ip: '203.0.113.8', country: 'DE', isp: null),
      );
      expect(parseConnectionInfo('{"ip":"203.0.113.9","country_code":"ir"}'), (
        ip: '203.0.113.9',
        country: 'IR',
        isp: null,
      ));
    });
    test('parses ISP name and falls back to organization fields', () {
      expect(
        parseConnectionInfo(
          '{"query":"203.0.113.20","countryCode":"BE","isp":"Example Fiber"}',
        ),
        (ip: '203.0.113.20', country: 'BE', isp: 'Example Fiber'),
      );
      expect(
        parseConnectionInfo(
          '{"ip":"203.0.113.21","org":"Example Telecom"}',
        ),
        (ip: '203.0.113.21', country: null, isp: 'Example Telecom'),
      );
      expect(
        parseConnectionInfo(
          '{"ip":"203.0.113.22","isp":"","org":"Fallback ISP"}',
        ),
        (ip: '203.0.113.22', country: null, isp: 'Fallback ISP'),
      );
    });
    test('parses the direct GeoJS ISP response used by BPB', () {
      expect(
        parseMyIspInfo(
          '{"ip":"203.0.113.25","country_code":"de","organization_name":"Example Fiber"}',
        ),
        (ip: '203.0.113.25', country: 'DE', isp: 'Example Fiber'),
      );
      expect(parseMyIspInfo('{"ip":"not-an-ip"}'), isNull);
    });
    test('parses IPWho.is nested connection ISP fields', () {
      expect(
        parseConnectionInfo(
          '{"ip":"203.0.113.23","country_code":"IR","connection":{"isp":"Example ISP","org":"Example Org"}}',
        ),
        (ip: '203.0.113.23', country: 'IR', isp: 'Example ISP'),
      );
    });
    test('parses nested location country fields', () {
      expect(
        parseConnectionInfo(
          '{"ip":"203.0.113.10","location":{"country":"NL"}}',
        ),
        (ip: '203.0.113.10', country: 'NL', isp: null),
      );
    });
    test('uses requested IP when provider returns only country', () {
      expect(
        parseConnectionInfo(
          '{"country_code":"US"}',
          expectedIp: '203.0.113.11',
        ),
        (ip: '203.0.113.11', country: 'US', isp: null),
      );
    });
    test('builds current and specific IP URLs from templates', () {
      expect(
        buildConnectionInfoUri('https://api.ip.sb/geoip/{ip}').toString(),
        'https://api.ip.sb/geoip',
      );
      expect(
        buildConnectionInfoUri(
          'https://api.ip.sb/geoip/{ip}',
          ip: '203.0.113.12',
        ).toString(),
        'https://api.ip.sb/geoip/203.0.113.12',
      );
      expect(
        buildConnectionInfoUri('https://ipapi.co/{ip}/json/').toString(),
        'https://ipapi.co/json/',
      );
      expect(
        buildConnectionInfoUri(
          'https://ipapi.co/{ip}/json/',
          ip: '203.0.113.13',
        ).toString(),
        'https://ipapi.co/203.0.113.13/json/',
      );
      expect(
        buildConnectionInfoUri('https://api.ip2location.io/?ip={ip}')
            .queryParameters,
        isEmpty,
      );
      expect(
        buildConnectionInfoUri('https://api.internetdata.io/{ip}').path,
        '/myip',
      );
    });
  });

  test('fetches public IP and ISP directly while disconnected', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requestCount = 0;
    server.listen((request) async {
      requestCount++;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        '{"ip":"203.0.113.24","country_code":"BE","connection":{"isp":"Example Fiber"}}',
      );
      await request.response.close();
    });

    final ips = await fetchMyIps(
      proxyPort: null,
      infoUrl: 'http://127.0.0.1:${server.port}/json',
      localIspLookup: () async => (
        ip: '203.0.113.24',
        country: 'BE',
        isp: 'Example Fiber',
      ),
    );

    expect(ips.cloudflare, isNull);
    expect(ips.other, isNull);
    expect(
      ips.local,
      (ip: '203.0.113.24', country: 'BE', isp: 'Example Fiber'),
    );
    expect(requestCount, 0);
  });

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
