/// Presentation checks matching existing domain limits; repositories remain authoritative.
abstract final class AdminInputValidation {
  static String? text(String? input, String label, int maximum,
      {bool optional = false}) {
    final value = (input ?? '').trim();
    if (!optional && value.isEmpty) return 'Enter ${label.toLowerCase()}.';
    return value.length > maximum
        ? '$label must be $maximum characters or fewer.'
        : null;
  }

  static String? integer(
      String? input, String label, int minimum, int maximum) {
    final value = int.tryParse((input ?? '').trim());
    if (value == null) return '$label must be a whole number.';
    return value < minimum || value > maximum
        ? '$label must be $minimum–$maximum.'
        : null;
  }

  static String? rewardImage(String? input) {
    final value = (input ?? '').trim(),
        uri = Uri.tryParse((input ?? '').trim());
    if (value.isEmpty) return null;
    return value.length > 2048 ||
            uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            !RegExp(r'^[A-Za-z0-9.-]+$').hasMatch(uri.host) ||
            RegExp(r'\s').hasMatch(input ?? '')
        ? 'Enter an HTTPS image URL without spaces or embedded credentials (up to 2,048 characters).'
        : null;
  }
}
