import 'package:flutter/services.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

/// The phone's time zone as an IANA name, e.g. `Europe/Vienna`. Behind an
/// interface so that tests can use a fake.
///
/// `DateTime.timeZoneName` only gives abbreviations such as `CET`, which
/// the backend refuses (docs/API.md 3.13); the package flutter_timezone
/// asks the operating system for the IANA name.
abstract interface class DeviceTimeZone {
  /// `null` if the phone does not tell.
  Future<String?> name();
}

class PluginDeviceTimeZone implements DeviceTimeZone {
  @override
  Future<String?> name() async {
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      return normalizeUtcAlias(info.identifier);
    } on PlatformException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

/// Names that mean UTC without daylight saving time. The backend accepts
/// only "UTC", "Etc/UTC" and Area/Place names (core.CheckTimeZone in
/// backend/internal/core/timezone.go) and refuses these with 400, although
/// some devices report them (the Android emulator says "GMT").
const _utcAliases = {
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
};

/// [name], or "UTC" if it is one of the other names for UTC that the
/// backend refuses. Other names are returned unchanged.
String normalizeUtcAlias(String name) =>
    _utcAliases.contains(name) ? 'UTC' : name;
