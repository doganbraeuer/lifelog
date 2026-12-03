import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/platform/device_time_zone.dart';

void main() {
  test('other names for UTC that the backend refuses become „UTC“', () {
    for (final name in [
      'GMT',
      'Etc/GMT',
      'Etc/GMT+0',
      'Etc/GMT-0',
      'Etc/GMT0',
      'GMT0',
      'Greenwich',
      'Etc/Greenwich',
      'UCT',
      'Etc/UCT',
      'Universal',
      'Etc/Universal',
      'Zulu',
      'Etc/Zulu',
    ]) {
      expect(normalizeUtcAlias(name), 'UTC', reason: name);
    }
  });

  test('every other name stays as it is', () {
    for (final name in [
      'UTC',
      'Etc/UTC',
      'Europe/Vienna',
      'America/Argentina/Buenos_Aires',
      // Not UTC: an offset, or a zone with daylight saving time.
      'Etc/GMT+1',
      'Etc/GMT-14',
      'Europe/London',
      'CET',
      // Exact names only, no case folding.
      'gmt',
      'Etc/gmt',
      '',
    ]) {
      expect(normalizeUtcAlias(name), name, reason: name);
    }
  });
}
