/// Whether the app may read the phone's contacts.
enum ContactsAccess {
  /// Allowed (all contacts, or the ones the member picked on iOS).
  granted,

  /// Not asked yet, or refused but it can be asked again.
  notAsked,

  /// Refused for good: only the phone's Settings can change it.
  blocked,
}

/// The phone numbers and emails in the phone's contacts.
typedef ContactDetails = ({List<String> phones, List<String> emails});

/// The phone's contacts. A class so tests can stand in for the platform.
///
/// This release has no Friends, so the app does not read contacts at all:
/// the contacts plugin and both platforms' Contacts permissions are left out
/// (store reviews ask why an app has contacts access it does not need). Access is
/// always [ContactsAccess.blocked] and there are no contacts. To bring back
/// Find friends from contacts, restore the flutter_contacts version of this
/// class, the dependency, NSContactsUsageDescription (iOS) and READ_CONTACTS
/// (Android).
class DeviceContacts {
  const DeviceContacts();

  /// Asks nothing; says where things stand.
  Future<ContactsAccess> access() async => ContactsAccess.blocked;

  /// Nothing to ask for in this release.
  Future<ContactsAccess> request() async => ContactsAccess.blocked;

  /// Nothing to open in this release.
  Future<void> openSettings() async {}

  /// No contacts in this release.
  Future<ContactDetails> read() async =>
      (phones: const <String>[], emails: const <String>[]);
}

/// Country calling codes by country name or ISO code, for numbers saved
/// without one. Branches outside these fall back to the phone's region.
const Map<String, String> kDialCodes = {
  'united kingdom': '44',
  'uk': '44',
  'gb': '44',
  'great britain': '44',
  'england': '44',
  'scotland': '44',
  'wales': '44',
  'northern ireland': '44',
  'ireland': '353',
  'ie': '353',
  'ghana': '233',
  'gh': '233',
  'nigeria': '234',
  'ng': '234',
  'united states': '1',
  'usa': '1',
  'us': '1',
  'canada': '1',
  'ca': '1',
  'south africa': '27',
  'za': '27',
  'kenya': '254',
  'ke': '254',
  'netherlands': '31',
  'nl': '31',
  'germany': '49',
  'de': '49',
  'france': '33',
  'fr': '33',
  'italy': '39',
  'it': '39',
  'spain': '34',
  'es': '34',
  'belgium': '32',
  'be': '32',
  'australia': '61',
  'au': '61',
};

/// The calling code for [country] (a name or an ISO code), or null.
String? dialCodeFor(String? country) =>
    country == null ? null : kDialCodes[country.trim().toLowerCase()];

/// [raw] in E.164 (`+447700900123`), or null when it cannot be.
///
/// `+44 7700 900123` and `0044 7700 900123` keep their code. A national
/// number (`07700 900123`) gets [dialCode] in place of its leading 0.
/// Anything else, or too short or long to be a phone number, is dropped
/// rather than guessed at.
String? toE164(String raw, {required String? dialCode}) {
  var digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
  if (digits.startsWith('00')) digits = '+${digits.substring(2)}';
  if (digits.startsWith('+')) {
    final rest = digits.substring(1).replaceAll('+', '');
    return RegExp(r'^[1-9]\d{7,14}$').hasMatch(rest) ? '+$rest' : null;
  }
  if (dialCode == null || !digits.startsWith('0')) return null;
  final national = digits.substring(1);
  final e164 = '$dialCode$national';
  return national.length >= 6 && RegExp(r'^[1-9]\d{7,14}$').hasMatch(e164)
      ? '+$e164'
      : null;
}
