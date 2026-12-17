/// Small offline suggestions; custom and existing values remain editable.
class BranchFormOptions {
  static const countries = [
    'Malaysia',
    'Singapore',
    'Indonesia',
    'Thailand',
    'Brunei',
    'Other'
  ];
  static const phonePrefixes = [
    '+60',
    '+65',
    '+62',
    '+66',
    '+673',
    '+44',
    '+1'
  ];
  static const facilities = [
    'Parking',
    'Changing rooms',
    'Lockers',
    'Showers',
    'Air conditioning',
    'Wi-Fi',
    'Accessible entrance',
    'Water station',
    'Studio',
    'Sauna'
  ];
  // States/territories: https://sdk.myinvois.hasil.gov.my/codes/state-codes/
  // Cities below are curated suggestions, never an exhaustive validation list.
  static const malaysiaCities = <String, List<String>>{
    'Johor': ['Johor Bahru', 'Batu Pahat', 'Muar', 'Kluang'],
    'Kedah': ['Alor Setar', 'Kulim', 'Sungai Petani', 'Langkawi'],
    'Kelantan': ['Kota Bharu', 'Pasir Mas'],
    'Kuala Lumpur': ['Kuala Lumpur'],
    'Labuan': ['Labuan'],
    'Melaka': ['Melaka', 'Alor Gajah'],
    'Negeri Sembilan': ['Seremban', 'Port Dickson'],
    'Pahang': ['Kuantan', 'Temerloh', 'Bentong'],
    'Penang': ['George Town', 'Butterworth', 'Bukit Mertajam'],
    'Perak': ['Ipoh', 'Taiping', 'Teluk Intan'],
    'Perlis': ['Kangar', 'Arau'],
    'Putrajaya': ['Putrajaya'],
    'Sabah': ['Kota Kinabalu', 'Sandakan', 'Tawau'],
    'Sarawak': ['Kuching', 'Miri', 'Sibu', 'Bintulu'],
    'Selangor': [
      'Shah Alam',
      'Petaling Jaya',
      'Klang',
      'Subang Jaya',
      'Kajang'
    ],
    'Terengganu': ['Kuala Terengganu', 'Dungun', 'Kemaman'],
  };
  static bool isMalaysia(String value) =>
      ['malaysia', 'my'].contains(value.trim().toLowerCase());
  static String fullAddress(Map<String, dynamic> branch) => addressPreview([
        for (final key in ['address', 'postalCode', 'city', 'state', 'country'])
          if (branch[key] is String) branch[key] as String,
      ]);
  static String addressPreview(Iterable<String> parts) {
    final result = <String>[];
    for (final part in parts) {
      final value = part.trim();
      if (value.isEmpty) continue;
      final segments = result
          .expand((item) => item.split(RegExp(r'[,\n]')))
          .map((item) => item.trim().toLowerCase());
      if (!segments.contains(value.toLowerCase())) result.add(value);
    }
    return result.join(', ');
  }
}
