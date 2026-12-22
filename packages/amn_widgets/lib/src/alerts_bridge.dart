import 'package:flutter/services.dart';

/// A sound an alert can have. [id] is "clip:name" (bundled), "uri:content uri"
/// (one of the phone's), "vibrate" or "silent".
class AlertSound {
  const AlertSound(this.id, this.name);

  final String id;
  final String name;

  static const vibrate = AlertSound('vibrate', 'Vibrate only');
  static const silent = AlertSound('silent', 'Silent');
}

/// One prayer's alerts. Minutes are before the adhan ([early]) or the iqamah
/// ([iqamah], 0 for on the dot); null is off.
class PrayerAlertSettings {
  const PrayerAlertSettings({required this.atTime, this.early, this.iqamah, required this.sound, required this.reminderSound});

  factory PrayerAlertSettings._from(Map<Object?, Object?> m) => PrayerAlertSettings(
        atTime: m['atTime']! as bool,
        early: m['early'] as int?,
        iqamah: m['iqamah'] as int?,
        sound: m['sound']! as String,
        reminderSound: m['reminderSound']! as String,
      );

  final bool atTime;
  final int? early;
  final int? iqamah;
  final String sound;

  /// For the early and iqamah reminders.
  final String reminderSound;

  bool get isOff => !atTime && early == null && iqamah == null;

  PrayerAlertSettings copyWith({bool? atTime, int? Function()? early, int? Function()? iqamah, String? sound, String? reminderSound}) => PrayerAlertSettings(
        atTime: atTime ?? this.atTime,
        early: early == null ? this.early : early(),
        iqamah: iqamah == null ? this.iqamah : iqamah(),
        sound: sound ?? this.sound,
        reminderSound: reminderSound ?? this.reminderSound,
      );

  Map<String, Object?> _toMap() => {'atTime': atTime, 'early': early, 'iqamah': iqamah, 'sound': sound, 'reminderSound': reminderSound};
}

/// Every alert setting. Kotlin holds the defaults (core/PrayerAlerts.kt).
class AlertSettings {
  const AlertSettings({required this.enabled, required this.loud, required this.prayers, this.jumuah, required this.jumuahSound});

  factory AlertSettings._from(Map<Object?, Object?> m) => AlertSettings(
        enabled: m['enabled']! as bool,
        loud: m['loud']! as bool,
        jumuah: m['jumuah'] as int?,
        jumuahSound: m['jumuahSound']! as String,
        prayers: {
          for (final e in (m['prayers']! as Map).entries) e.key as String: PrayerAlertSettings._from(e.value as Map),
        },
      );

  final bool enabled;

  /// Plays as an alarm, so silent mode doesn't mute it.
  final bool loud;

  /// By prayer: fajr, dhuhr, asr, maghrib, isha.
  final Map<String, PrayerAlertSettings> prayers;

  /// Minutes before Friday's 12:45; null is off.
  final int? jumuah;
  final String jumuahSound;

  AlertSettings copyWith({bool? enabled, bool? loud, Map<String, PrayerAlertSettings>? prayers, int? Function()? jumuah, String? jumuahSound}) => AlertSettings(
        enabled: enabled ?? this.enabled,
        loud: loud ?? this.loud,
        prayers: prayers ?? this.prayers,
        jumuah: jumuah == null ? this.jumuah : jumuah(),
        jumuahSound: jumuahSound ?? this.jumuahSound,
      );

  Map<String, Object?> _toMap() => {
        'enabled': enabled,
        'loud': loud,
        'jumuah': jumuah,
        'jumuahSound': jumuahSound,
        'prayers': {for (final e in prayers.entries) e.key: e.value._toMap()},
      };
}

class AlertsState {
  const AlertsState({required this.settings, required this.clips, required this.names, required this.allowed, required this.background});

  final AlertSettings settings;
  final List<AlertSound> clips;

  /// Names of the sounds in use, by id.
  final Map<String, String> names;

  /// Whether Android lets AMN post notifications.
  final bool allowed;

  /// Whether AMN is exempt from battery limits.
  final bool background;
}

/// Prayer alerts over the `amn/widgets` channel. Kotlin schedules and posts them.
class AlertsBridge {
  AlertsBridge._();

  static const _channel = MethodChannel('amn/widgets');

  static Future<AlertsState> load() async {
    final m = (await _channel.invokeMapMethod<String, Object?>('alertsLoad'))!;
    return AlertsState(
      settings: AlertSettings._from(m['settings']! as Map),
      clips: [for (final c in (m['clips']! as List).cast<Map>()) AlertSound(c['id'] as String, c['name'] as String)],
      names: (m['names']! as Map).cast<String, String>(),
      allowed: m['allowed']! as bool,
      background: m['background']! as bool,
    );
  }

  /// Saves and sets the next alert.
  static Future<void> save(AlertSettings s) => _channel.invokeMethod('alertsSave', s._toMap());

  /// Posts [prayer]'s alert now, as it will arrive.
  static Future<void> test(String prayer) => _channel.invokeMethod('alertsTest', {'prayer': prayer});

  static Future<void> play(String sound, {required bool loud}) => _channel.invokeMethod('alertsPlay', {'sound': sound, 'loud': loud});

  static Future<void> stop() => _channel.invokeMethod('alertsStop');

  /// Android's own sound picker; null if nothing was picked.
  static Future<AlertSound?> pickSound(String current) async {
    final m = await _channel.invokeMapMethod<String, Object?>('alertsPickSound', {'sound': current});
    return m == null ? null : AlertSound(m['id']! as String, m['name']! as String);
  }

  /// Asks to post notifications; whether they're allowed afterwards.
  static Future<bool> askNotifications() async => await _channel.invokeMethod<bool>('alertsAskNotifications') ?? false;

  static Future<void> openNotificationSettings() => _channel.invokeMethod('alertsOpenNotificationSettings');

  static Future<void> allowBackground() => _channel.invokeMethod('alertsAllowBackground');
}
