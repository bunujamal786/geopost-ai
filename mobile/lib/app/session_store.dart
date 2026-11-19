import 'package:shared_preferences/shared_preferences.dart';

/// Remembers, on this phone only, whether the app is in delivery-partner
/// mode, so the next start opens DeliveryList until "Log out". Stores one
/// on/off flag: no name, phone number or location.
abstract interface class SessionStore {
  Future<bool> loadDeliveryMode();
  Future<void> saveDeliveryMode(bool on);
}

class PrefsSessionStore implements SessionStore {
  static const _key = 'delivery_partner_mode';

  @override
  Future<bool> loadDeliveryMode() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    } catch (_) {
      return false; // storage unavailable: start in resident mode
    }
  }

  @override
  Future<void> saveDeliveryMode(bool on) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      on ? await prefs.setBool(_key, true) : await prefs.remove(_key);
    } catch (_) {
      // Not fatal: the mode still applies for this app session.
    }
  }
}

/// In-memory store for tests.
class MemorySessionStore implements SessionStore {
  bool deliveryMode = false;

  @override
  Future<bool> loadDeliveryMode() async => deliveryMode;

  @override
  Future<void> saveDeliveryMode(bool on) async => deliveryMode = on;
}
