part of 'branch_directory_page.dart';

/// Translates a branch save rejection without coupling this view to Firebase.
class BranchSaveException implements Exception {
  const BranchSaveException({required this.code});

  final String code;
}

class _AdminBranchEditor extends StatefulWidget {
  const _AdminBranchEditor({
    required this.branch,
    required this.request,
    required this.pickCover,
    required this.onSaved,
    required this.onCancel,
    required this.onLeaveCheckChanged,
    this.onOpenEquipment,
  });

  final Map<String, dynamic>? branch;
  final BranchRequest request;
  final Future<String?> Function()? pickCover;
  final VoidCallback onSaved;
  final VoidCallback onCancel;
  final VoidCallback? onOpenEquipment;
  final ValueChanged<Future<bool> Function()?> onLeaveCheckChanged;

  @override
  State<_AdminBranchEditor> createState() => _AdminBranchEditorState();
}

enum _BranchDayMode {
  hours('Open'),
  closed('Closed'),
  allDay('Open 24 hours');

  const _BranchDayMode(this.label);
  final String label;
}

class _BranchEditorDay {
  _BranchEditorDay(Object? value) {
    if (value is! Map) return;
    if (value['closed'] == true) {
      mode = _BranchDayMode.closed;
    } else if (value['allDay'] == true) {
      mode = _BranchDayMode.allDay;
    } else if (value['open'] is String && value['close'] is String) {
      mode = _BranchDayMode.hours;
      opens.text = value['open'] as String;
      closes.text = value['close'] as String;
    }
  }

  _BranchDayMode? mode;
  final opens = TextEditingController();
  final closes = TextEditingController();

  List<String?> get draft => [mode?.name, opens.text, closes.text];

  void dispose() {
    opens.dispose();
    closes.dispose();
  }
}

class _AdminBranchEditorState extends State<_AdminBranchEditor> {
  static const _labels = {
    'branchId': 'Branch ID',
    'displayName': 'Branch name',
    'description': 'Description',
    'address': 'Street address',
    'city': 'City',
    'state': 'State',
    'postalCode': 'Postal code',
    'country': 'Country',
    'contactPhone': 'Phone',
    'contactEmail': 'Email',
    'latitude': 'Latitude',
    'longitude': 'Longitude',
    'facilities': 'Facilities',
  };
  static const _addressFields = ['city', 'state', 'postalCode', 'country'];
  static const _optionalTextFields = [
    'description',
    'address',
    ..._addressFields,
    'contactPhone',
    'contactEmail',
  ];
  static const _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static final _idShape = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _timeShape = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
  static const _coverLimit = 2 * 1024 * 1024;

  final _form = GlobalKey<FormState>();
  late final _values = {
    for (final key in _labels.keys)
      key: TextEditingController(
        text: key == 'facilities'
            ? (widget.branch?[key] as List?)?.join(', ')
            : widget.branch?[key]?.toString(),
      ),
  };
  List? get _savedHours => widget.branch?['openingHours'] as List?;
  bool get _hasSavedHours => _savedHours?.length == 7;
  late final _hours = List.generate(7,
      (index) => _BranchEditorDay(_hasSavedHours ? _savedHours![index] : null));
  late bool _editHours = _hasSavedHours;
  late bool _active = widget.branch?['status'] != 'inactive';
  late String? _coverUrl = widget.branch?['coverUrl'] as String?;
  late final String _initialDraft;
  final _customFacility = TextEditingController();
  String _phonePrefix = '+60';
  bool _structuredPhone = false;
  bool _phoneEdited = false;
  bool _customCountry = false;
  bool _busy = false;
  bool _confirmingStatus = false;
  bool _uploading = false;
  bool _idConflict = false;
  String? _error;
  String? _coverError;
  String? _selectedCover;
  Uint8List? _selectedPreview;
  bool _coverUploadFailed = false;
  bool _geocoding = false;
  String? _geocodeError, _resolvedAddress, _locationMatch, _locationProvider;
  List<Map<String, dynamic>> _addressMatches = [];
  late final String _initialAddressFingerprint = jsonEncode([
    for (final key in ['address', ..._addressFields])
      widget.branch?[key]?.toString().trim() ??
          (_creating && key == 'country' ? 'Malaysia' : ''),
  ]);
  String? _previousAddressFingerprint;
  bool _addressTrackingAttached = false;
  String get _addressFingerprint => jsonEncode([
        for (final key in ['address', ..._addressFields]) _text(key)
      ]);
  String get _fullAddress => BranchFormOptions.fullAddress({
        for (final key in ['address', ..._addressFields]) key: _text(key)
      });
  bool get _addressMatched =>
      _coordinates != null && _resolvedAddress == _fullAddress;
  Future<bool>? _discardDialog;

  bool get _creating => widget.branch == null;
  bool get _locked => _busy || _uploading || _confirmingStatus || _geocoding;
  String get _identity =>
      (widget.branch?['branchId'] as String?) ?? _text('branchId');
  String _text(String key) => _values[key]!.text.trim();

  String get _formDraft => jsonEncode([
        for (final field in _values.values) field.text,
        _active,
        _resolvedAddress,
        _locationMatch,
        _phonePrefix,
        _phoneEdited,
        _customFacility.text,
        _coverUrl,
        _selectedCover != null,
        _editHours,
        if (_editHours)
          for (final day in _hours) day.draft,
      ]);

  bool get _dirty => _formDraft != _initialDraft;

  @override
  void initState() {
    super.initState();
    if (_creating && _text('country').isEmpty) {
      _values['country']!.text = 'Malaysia';
    }
    final phone = _text('contactPhone');
    final prefix = BranchFormOptions.phonePrefixes
        .where((p) => phone.startsWith(p))
        .firstOrNull;
    _structuredPhone = phone.isEmpty ||
        (prefix != null && RegExp(r'^\+[0-9]{7,15}$').hasMatch(phone));
    if (prefix != null && _structuredPhone) {
      _phonePrefix = prefix;
      _values['contactPhone']!.text = phone.substring(prefix.length);
    }
    _resolvedAddress = widget.branch?['locationAddress'] as String?;
    _locationMatch = widget.branch?['locationMatch'] as String?;
    _locationProvider = widget.branch?['locationProvider'] as String?;
    _attachAddressTracking();
    _initialDraft = _formDraft;
    widget.onLeaveCheckChanged(_confirmLeave);
  }

  @override
  void dispose() {
    widget.onLeaveCheckChanged(null);
    _customFacility.dispose();
    for (final field in _values.values) {
      field.dispose();
    }
    for (final day in _hours) {
      day.dispose();
    }
    super.dispose();
  }

  Future<bool> _confirmLeave() async {
    if (_locked) return false;
    if (!_dirty) return true;
    return _discardDialog ??= confirmDialog(
      context,
      title: 'Discard branch changes?',
      message: 'Your edits to this branch have not been saved.',
      confirmLabel: 'Discard changes',
      destructive: true,
    ).whenComplete(() => _discardDialog = null);
  }

  Future<void> _cancel() async {
    if (await _confirmLeave() && mounted) widget.onCancel();
  }

  static bool _startsWith(Uint8List bytes, List<int> signature) =>
      bytes.length >= signature.length &&
      Iterable<int>.generate(signature.length)
          .every((index) => bytes[index] == signature[index]);

  Future<void> _uploadCover({String? retry}) async {
    if (_locked) return;
    setState(() {
      _uploading = true;
      _coverError = null;
    });
    var pickedValidImage = false;
    try {
      final encoded = retry ?? await widget.pickCover!();
      if (!mounted || encoded == null) return;
      final bytes = base64Decode(encoded);
      if (bytes.length > _coverLimit ||
          (!_startsWith(bytes, const [137, 80, 78, 71, 13, 10, 26, 10]) &&
              !_startsWith(bytes, const [255, 216, 255]))) {
        throw const FormatException('Unsupported branch cover');
      }
      pickedValidImage = true;
      setState(() {
        _selectedCover = encoded;
        _selectedPreview = bytes;
        _coverUploadFailed = false;
        _error = null;
      });
      final response = await widget.request({
        'action': 'uploadBranchCover',
        'dataBase64': encoded,
      });
      final url = response['url'];
      if (url is! String || url.isEmpty) {
        throw StateError('Branch cover URL unavailable.');
      }
      if (mounted) setState(() => _coverUrl = url);
    } catch (_) {
      if (mounted) {
        setState(() {
          if (pickedValidImage) _coverUploadFailed = true;
          _coverError = _coverUploadFailed
              ? 'Cover upload failed. Retry or discard the selected cover.'
              : 'Choose a valid JPG or PNG up to 2 MB.';
        });
      }
    } finally {
      if (mounted) {
        // A canceled replacement keeps any previous failed upload actionable.
        setState(() {
          _uploading = false;
          if (_coverUploadFailed) {
            _coverError ??=
                'Cover upload failed. Retry or discard the selected cover.';
          }
        });
      }
    }
  }

  LatLng? get _coordinates => branchMapPoint({
        'latitude': double.tryParse(_text('latitude')),
        'longitude': double.tryParse(_text('longitude')),
      });

  @override
  void didUpdateWidget(covariant _AdminBranchEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _attachAddressTracking();
  }

  void _attachAddressTracking() {
    if (_addressTrackingAttached) return;
    _addressTrackingAttached = true;
    _previousAddressFingerprint = _addressFingerprint;
    for (final key in ['address', ..._addressFields]) {
      _values[key]!.addListener(_addressChanged);
    }
    if (_addressFingerprint != _initialAddressFingerprint &&
        _coordinates != null) {
      _values['latitude']!.clear();
      _values['longitude']!.clear();
      _resolvedAddress = _locationMatch = _locationProvider = null;
    }
  }

  void _addressChanged() {
    final fingerprint = _addressFingerprint;
    if (fingerprint == _previousAddressFingerprint) return;
    _previousAddressFingerprint = fingerprint;
    setState(() {
      _values['latitude']!.clear();
      _values['longitude']!.clear();
      _resolvedAddress = _locationMatch = _locationProvider = null;
      _addressMatches = [];
      _geocodeError = null;
    });
  }

  Future<void> _findAddress() async {
    if (_locked) return;
    if (_text('address').length < 4) {
      setState(() =>
          _geocodeError = 'Enter the public branch street address first.');
      return;
    }
    final fingerprint = _addressFingerprint;
    setState(() {
      _geocoding = true;
      _geocodeError = null;
      _addressMatches = [];
    });
    try {
      final result = await widget.request({
        'action': 'lookupBranchAddress',
        'address': {
          'street': _text('address'),
          for (final key in _addressFields) key: _text(key),
        }
      });
      if (!mounted || fingerprint != _addressFingerprint) return;
      final matches = (result['matches'] as List)
          .map((m) => Map<String, dynamic>.from(m as Map))
          .toList();
      setState(() {
        _addressMatches = matches;
        if (matches.isEmpty)
          _geocodeError =
              'No street-level location found. Add the building number, city and postal code, then try again.';
      });
      if (matches.length == 1) _useAddressMatch(matches.single);
    } catch (_) {
      if (mounted)
        setState(() => _geocodeError =
            'Could not find the address right now. Check the address, wait a moment and try again.');
    } finally {
      if (mounted) setState(() => _geocoding = false);
    }
  }

  void _useAddressMatch(Map<String, dynamic> match) {
    final latitude = match['latitude'], longitude = match['longitude'];
    if (latitude is! num ||
        longitude is! num ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        match['label'] is! String) {
      setState(() => _geocodeError =
          'The address result has no valid map location. Try another address.');
      return;
    }
    setState(() {
      _values['latitude']!.text = latitude.toString();
      _values['longitude']!.text = longitude.toString();
      _resolvedAddress = _fullAddress;
      _locationMatch = match['label'] as String;
      _locationProvider = 'OpenStreetMap / Nominatim';
      _addressMatches = [];
      _geocodeError = null;
      _error = null;
    });
  }

  List<String> get _facilities => _text('facilities')
      .split(',')
      .map((facility) => facility.trim())
      .where((facility) => facility.isNotEmpty)
      .toList();

  String? _validateData(String key) {
    final value = _text(key);
    if (key == 'branchId') {
      if (!_idShape.hasMatch(_identity)) {
        return 'Enter a branch ID using letters, numbers, hyphens or underscores.';
      }
      if (_idConflict) return 'This branch ID already exists.';
    }
    if (key == 'displayName' && (value.isEmpty || value.length > 120)) {
      return 'Enter a branch name of up to 120 characters.';
    }
    if (_optionalTextFields.contains(key) && value.length > 1000) {
      return 'Use 1,000 characters or fewer.';
    }
    if (key == 'contactEmail' &&
        value.isNotEmpty &&
        (_creating ||
            value !=
                (widget.branch?['contactEmail']?.toString().trim() ?? '')) &&
        (value.length > 254 ||
            !RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$').hasMatch(value))) {
      return 'Enter a valid email address.';
    }
    if (key == 'contactPhone' &&
        value.isNotEmpty &&
        (_phoneEdited || _creating) &&
        !RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(_phoneValue)) {
      return 'Enter a valid phone number with country code.';
    }
    if (key == 'postalCode' &&
        value.isNotEmpty &&
        BranchFormOptions.isMalaysia(_text('country')) &&
        (_creating ||
            value != (widget.branch?['postalCode']?.toString().trim() ?? '') ||
            _text('country') != (widget.branch?['country'] ?? '')) &&
        !RegExp(r'^\d{5}$').hasMatch(value))
      return 'Enter a five-digit Malaysian postal code.';
    if (key == 'facilities') {
      final facilities = _facilities;
      if (facilities.length > 30 ||
          facilities.any((name) => name.length > 80)) {
        return 'Use up to 30 facilities, each 80 characters or fewer.';
      }
    }
    return null;
  }

  List<Map<String, Object>>? _schedule() {
    final schedule = <Map<String, Object>>[];
    for (var index = 0; index < _hours.length; index++) {
      final day = _hours[index];
      switch (day.mode) {
        case _BranchDayMode.closed:
          schedule.add({'closed': true});
        case _BranchDayMode.allDay:
          schedule.add({'allDay': true});
        case _BranchDayMode.hours:
          final opens = day.opens.text.trim();
          final closes = day.closes.text.trim();
          if (!_timeShape.hasMatch(opens) ||
              !_timeShape.hasMatch(closes) ||
              closes.compareTo(opens) <= 0) {
            setState(() => _error =
                'Closing time must be later than opening time for ${_weekdayNames[index]}.');
            return null;
          }
          schedule.add({'open': opens, 'close': closes});
        case null:
          setState(() => _error =
              'Choose a schedule for ${_weekdayNames[index]} or leave hours unset.');
          return null;
      }
    }
    return schedule;
  }

  Future<void> _changeStatus() async {
    if (_creating || _locked) return;
    final activate = widget.branch?['status'] == 'inactive';
    setState(() => _confirmingStatus = true);
    final confirmed = await confirmDialog(
      context,
      title: activate ? 'Activate branch?' : 'Deactivate branch?',
      message: activate
          ? 'This saves your current edits and marks the branch active. It can appear in member discovery and be used for new assignments and check-in codes, subject to existing access rules.'
          : 'This saves your current edits and marks the branch inactive. It will be hidden from member discovery and unavailable for new assignments and check-in codes. Existing records are retained.',
      confirmLabel: activate ? 'Save and activate' : 'Save and deactivate',
      destructive: !activate,
    );
    if (!mounted) return;
    setState(() => _confirmingStatus = false);
    if (!confirmed) return;
    setState(() => _active = activate);
    await _save();
  }

  Future<void> _save() async {
    if (_locked) return;
    FocusScope.of(context).unfocus();
    if (_coverUploadFailed) {
      setState(() => _error =
          'Retry the selected cover upload or discard it before saving.');
      return;
    }
    if (_text('address').isNotEmpty &&
        (_creating || _addressFingerprint != _initialAddressFingerprint) &&
        !_addressMatched) {
      setState(() => _error =
          'Find the map location from the current address before saving.');
      return;
    }
    if (!_form.currentState!.validate()) {
      final firstInvalid =
          _labels.keys.map(_validateData).whereType<String>().first;
      setState(() => _error = firstInvalid);
      return;
    }
    final point = _coordinates;
    if (point == null &&
        (_text('latitude').isNotEmpty || _text('longitude').isNotEmpty)) {
      setState(() => _error = 'Enter valid latitude and longitude.');
      return;
    }
    final schedule = _editHours ? _schedule() : null;
    if (_editHours && schedule == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.request({
        'action': 'save',
        'branchId': _identity,
        'create': _creating,
        'branch': {
          'displayName': _text('displayName'),
          for (final key in _optionalTextFields) key: _text(key),
          'contactPhone': _phoneValue,
          'locationAddress': _addressMatched
              ? _resolvedAddress
              : (point != null &&
                      _addressFingerprint == _initialAddressFingerprint
                  ? (widget.branch?['locationAddress'] ?? '')
                  : ''),
          'locationProvider': _addressMatched
              ? _locationProvider
              : (point != null &&
                      _addressFingerprint == _initialAddressFingerprint
                  ? (widget.branch?['locationProvider'] ?? '')
                  : ''),
          'locationMatch': _addressMatched
              ? _locationMatch
              : (point != null &&
                      _addressFingerprint == _initialAddressFingerprint
                  ? (widget.branch?['locationMatch'] ?? '')
                  : ''),
          'latitude': point?.latitude,
          'longitude': point?.longitude,
          'status': _active ? 'active' : 'inactive',
          if (_coverUrl != null) 'coverUrl': _coverUrl,
          if (schedule != null) 'openingHours': schedule,
          'facilities': _facilities,
        },
      });
      if (mounted) widget.onSaved();
    } catch (error) {
      if (!mounted) return;
      final code = error is BranchSaveException ? error.code : null;
      setState(() {
        _busy = false;
        _idConflict = code == 'already-exists';
        _error = switch (code) {
          'already-exists' => 'This branch ID already exists.',
          'permission-denied' => 'Your account cannot save branches.',
          'not-found' => 'This branch no longer exists.',
          _ => 'Branch could not be saved. Check the details and retry.',
        };
      });
      if (_idConflict) _form.currentState?.validate();
    }
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        filled: true,
        fillColor: AppColors.surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        errorMaxLines: 3,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
      );

  Widget _field(String key,
      {int lines = 1, String? hint, bool unavailable = false}) {
    return TextFormField(
      key: ValueKey('branch-editor-$key'),
      controller: _values[key],
      enabled: !_locked && !unavailable,
      readOnly: (key == 'branchId' && !_creating) ||
          key == 'latitude' ||
          key == 'longitude',
      autovalidateMode: AutovalidateMode.onUserInteraction,
      maxLines: lines,
      keyboardType: switch (key) {
        'contactEmail' => TextInputType.emailAddress,
        'contactPhone' => TextInputType.phone,
        'latitude' ||
        'longitude' =>
          const TextInputType.numberWithOptions(decimal: true, signed: true),
        _ => lines > 1 ? TextInputType.multiline : TextInputType.text,
      },
      decoration: _decoration(_labels[key]!, hint: hint),
      validator: (_) => _validateData(key),
      onChanged: (_) => setState(() {
        if (key == 'branchId') _idConflict = false;
        _error = null;
      }),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _fieldPair(Widget first, Widget second, {double breakpoint = 360}) =>
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 14), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      });

  TextStyle? get _noteStyle =>
      Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.inkSoft);

  Widget _note(String label) => Text(label, style: _noteStyle);

  Widget _basic() => _section('Basic information', [
        _field('displayName'),
        const SizedBox(height: 16),
        _field('branchId'),
        const SizedBox(height: 6),
        _note(_creating
            ? 'Use 1–128 letters, numbers, hyphens or underscores. This ID links the branch to bookings, equipment and visit history.'
            : 'This permanent ID links the branch to bookings, equipment and visit history.'),
        const SizedBox(height: 16),
        _field('description', lines: 3),
      ]);

  void _editValue(String key, String value) => setState(() {
        _values[key]!.text = value;
        _error = null;
      });

  Widget _selector(String key, List<String> options,
      {required ValueChanged<String> onChanged}) {
    final current = _text(key);
    final values = <String>{if (current.isNotEmpty) current, ...options};
    return DropdownButtonFormField<String>(
      key: ValueKey(('branch-selector', key, current, options.join('|'))),
      initialValue: current.isEmpty ? null : current,
      isExpanded: true,
      decoration: _decoration(_labels[key]!),
      items: [
        for (final value in values)
          DropdownMenuItem(value: value, child: Text(value))
      ],
      onChanged: _locked
          ? null
          : (value) {
              if (value != null) onChanged(value);
            },
    );
  }

  Widget _cityInput() => Autocomplete<String>(
        key: ValueKey(('branch-city', _text('country'), _text('state'))),
        initialValue: TextEditingValue(text: _text('city')),
        optionsBuilder: (value) {
          final cities = BranchFormOptions.isMalaysia(_text('country'))
              ? BranchFormOptions.malaysiaCities[_text('state')] ?? <String>[]
              : <String>[];
          return cities.where(
              (city) => city.toLowerCase().contains(value.text.toLowerCase()));
        },
        onSelected: (value) => _editValue('city', value),
        fieldViewBuilder: (context, controller, focus, submit) => TextFormField(
          controller: controller,
          focusNode: focus,
          enabled: !_locked,
          decoration:
              _decoration('City', hint: 'Select a suggestion or enter a city'),
          onChanged: (value) => _editValue('city', value),
          validator: (_) => _validateData('city'),
        ),
      );

  Widget _address() => _section('Address', [
        _field('address', lines: 2),
        const SizedBox(height: 16),
        _fieldPair(
            _selector('country', BranchFormOptions.countries,
                onChanged: (value) {
              setState(() {
                _customCountry = value == 'Other';
                _values['country']!.text = _customCountry ? '' : value;
                _values['state']!.clear();
                _values['city']!.clear();
                _error = null;
              });
            }),
            BranchFormOptions.isMalaysia(_text('country'))
                ? _selector(
                    'state', BranchFormOptions.malaysiaCities.keys.toList(),
                    onChanged: (value) {
                    setState(() {
                      _values['state']!.text = value;
                      _values['city']!.clear();
                      _error = null;
                    });
                  })
                : _field('state')),
        if (_customCountry) ...[const SizedBox(height: 16), _field('country')],
        const SizedBox(height: 16),
        _fieldPair(_cityInput(), _field('postalCode')),
        const SizedBox(height: 8),
        _note('City suggestions are examples; you can enter another city.'),
        const SizedBox(height: 12),
        _note('Address preview'),
        Text(
            BranchFormOptions.addressPreview([
              _text('address'),
              _text('city'),
              _text('postalCode'),
              _text('state'),
              _text('country')
            ]),
            key: const ValueKey('branch-address-preview')),
      ]);

  String get _phoneValue {
    final value = _text('contactPhone');
    if (!_creating && !_phoneEdited)
      return widget.branch?['contactPhone']?.toString() ?? '';
    if (!_structuredPhone || value.isEmpty) return value;
    final digits = value.replaceAll(RegExp(r'[\s()\-]'), '');
    return '$_phonePrefix${_phonePrefix == '+60' ? digits.replaceFirst(RegExp(r'^0'), '') : digits}';
  }

  Widget _phone() =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_structuredPhone) ...[
          DropdownButtonFormField<String>(
              initialValue: _phonePrefix,
              isExpanded: true,
              decoration: _decoration('Calling code'),
              items: [
                for (final prefix in BranchFormOptions.phonePrefixes)
                  DropdownMenuItem(value: prefix, child: Text(prefix))
              ],
              onChanged: _locked
                  ? null
                  : (value) => setState(() {
                        _phonePrefix = value!;
                        _phoneEdited = true;
                      })),
          const SizedBox(height: 12),
        ],
        TextFormField(
            key: const ValueKey('branch-editor-contactPhone'),
            controller: _values['contactPhone'],
            enabled: !_locked,
            keyboardType: TextInputType.phone,
            decoration: _decoration('Phone',
                hint: _structuredPhone
                    ? 'Local number'
                    : 'Existing phone; include country code when editing'),
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (_) => _validateData('contactPhone'),
            onChanged: (_) => setState(() {
                  _phoneEdited = true;
                  _error = null;
                })),
      ]);

  Widget _contact() => _section(
      'Contact details', [_fieldPair(_phone(), _field('contactEmail'))]);

  void _toggleFacility(String value, bool selected) {
    setState(() {
      final values = _facilities.toSet();
      selected ? values.add(value) : values.remove(value);
      _values['facilities']!.text = values.join(', ');
      _error = null;
    });
  }

  Widget _facilitiesSection() => _section('Facilities', [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final value in {...BranchFormOptions.facilities, ..._facilities})
            FilterChip(
                label: Text(value),
                selected: _facilities.contains(value),
                onSelected: _locked
                    ? null
                    : (selected) => _toggleFacility(value, selected))
        ]),
        const SizedBox(height: 12),
        _fieldPair(
            TextField(
                controller: _customFacility,
                enabled: !_locked,
                decoration: _decoration('Custom facility'),
                onChanged: (_) => setState(() {})),
            OutlinedButton(
                onPressed: _locked
                    ? null
                    : () {
                        final value = _customFacility.text.trim();
                        if (value.isNotEmpty) {
                          _toggleFacility(value, true);
                          setState(_customFacility.clear);
                        }
                      },
                child: const Text('Add facility'))),
        if (_validateData('facilities') case final String message)
          _errorText(message),
      ]);

  Future<void> _openEquipment() async {
    if (_locked || widget.onOpenEquipment == null) return;
    if (await _confirmLeave() && mounted) widget.onOpenEquipment!();
  }

  Widget _equipmentSection() => _section('Equipment', [
        _note(_creating
            ? 'Save the branch before managing equipment.'
            : 'Manage equipment assigned to this branch in Equipment Management.'),
        if (!_creating && widget.onOpenEquipment != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _locked ? null : _openEquipment,
              icon: const Icon(Icons.fitness_center),
              label: const Text('Manage branch equipment'))
        ],
      ]);

  Widget _status() => _section('Branch status', [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Active branch'),
          subtitle: Text(_active ? 'Active' : 'Inactive'),
          value: _active,
          onChanged: _busy
              ? null
              : (value) => setState(() {
                    _active = value;
                    _error = null;
                  }),
        ),
        _note(_active
            ? 'Members can find and select active branches. Opening hours determine when the gym is open.'
            : 'Inactive branches are hidden from member discovery and cannot be used for new assignments or new gym check-in codes.'),
      ]);

  Future<void> _pickHours(int index, {required bool open}) async {
    final controller = open ? _hours[index].opens : _hours[index].closes;
    final pieces = controller.text.split(':');
    final hour = int.tryParse(pieces.first),
        minute = pieces.length == 2 ? int.tryParse(pieces.last) : null;
    final result = await showTimePicker(
        context: context,
        initialTime: hour != null && hour < 24 && minute != null && minute < 60
            ? TimeOfDay(hour: hour, minute: minute)
            : const TimeOfDay(hour: 9, minute: 0),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!));
    if (!mounted || result == null) return;
    setState(() {
      controller.text =
          '${result.hour.toString().padLeft(2, '0')}:${result.minute.toString().padLeft(2, '0')}';
      _error = null;
    });
  }

  void _copyMonday(int count) => setState(() {
        for (var index = 1; index < count; index++) {
          _hours[index].mode = _hours.first.mode;
          _hours[index].opens.text = _hours.first.opens.text;
          _hours[index].closes.text = _hours.first.closes.text;
        }
        _error = null;
      });

  Widget _hoursField(int index, {required bool open}) {
    final day = _hours[index];
    return TextFormField(
      key: ValueKey(('branch-day-time', index, open)),
      controller: open ? day.opens : day.closes,
      enabled: !_busy,
      readOnly: true,
      onTap: _locked ? null : () => _pickHours(index, open: open),
      keyboardType: TextInputType.datetime,
      decoration: _decoration(open ? 'Opens' : 'Closes', hint: 'HH:mm'),
      onChanged: (_) => setState(() => _error = null),
    );
  }

  Widget _hoursRow(int index) {
    final day = _hours[index];
    final name = _weekdayNames[index];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: LayoutBuilder(builder: (context, constraints) {
        final dayName = Text(name);
        final mode = DropdownButtonFormField<_BranchDayMode>(
          key: ValueKey(('branch-day-mode', index, _editHours)),
          initialValue: day.mode,
          isExpanded: true,
          decoration: _decoration('$name schedule'),
          items: [
            for (final value in _BranchDayMode.values)
              DropdownMenuItem(value: value, child: Text(value.label)),
          ],
          onChanged: _busy
              ? null
              : (value) => setState(() {
                    day.mode = value;
                    _error = null;
                  }),
        );
        final times = day.mode == _BranchDayMode.hours
            ? _fieldPair(
                _hoursField(index, open: true),
                _hoursField(index, open: false),
                breakpoint: 180,
              )
            : null;
        if (constraints.maxWidth < 480) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              dayName,
              const SizedBox(height: 8),
              mode,
              if (times != null) ...[const SizedBox(height: 12), times],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 90,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: dayName,
                )),
            SizedBox(width: 160, child: mode),
            const SizedBox(width: 12),
            Expanded(child: times ?? const SizedBox.shrink()),
          ],
        );
      }),
    );
  }

  Widget _openingHours() => _section('Opening hours', [
        _note(
            'Malaysia time (Asia/Kuala_Lumpur). Set all seven days. Closing time must be later than opening time. Select 24 hours for an all-day opening.'),
        if (!_hasSavedHours)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Set opening hours'),
            subtitle: !_editHours ? const Text('Hours not set') : null,
            value: _editHours,
            onChanged: _busy
                ? null
                : (value) => setState(() {
                      _editHours = value;
                      _error = null;
                    }),
          ),
        if (_editHours)
          Wrap(spacing: 8, children: [
            TextButton(
                onPressed: _locked ? null : () => _copyMonday(5),
                child: const Text('Copy Monday to weekdays')),
            TextButton(
                onPressed: _locked ? null : () => _copyMonday(7),
                child: const Text('Copy Monday to all days')),
          ]),
        if (_editHours)
          for (var day = 0; day < _weekdayNames.length; day++) _hoursRow(day),
      ]);

  Widget _coverFallback(String message) => ColoredBox(
        color: AppColors.surfaceAlt,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.image_outlined, color: AppColors.inkSoft),
                const SizedBox(height: 6),
                Text(message, style: _noteStyle, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );

  Widget _coverPreview() {
    final preview = _selectedPreview;
    if (preview != null) {
      return Image.memory(
        preview,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) =>
            _coverFallback('Cover preview unavailable'),
      );
    }
    final url = _coverUrl;
    if (url == null || url.isEmpty) return _coverFallback('No cover image');
    return Image.network(
      url,
      key: ValueKey((_identity, url)),
      fit: BoxFit.cover,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      loadingBuilder: (context, image, progress) =>
          progress == null ? image : _coverFallback('Loading cover…'),
      errorBuilder: (context, error, stack) =>
          _coverFallback('Cover preview unavailable'),
    );
  }

  Widget _cover() => _section('Branch cover', [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _coverPreview(),
          ),
        ),
        const SizedBox(height: 10),
        _note(_uploading
            ? 'Uploading selected cover…'
            : _coverUploadFailed
                ? 'Selected image · upload incomplete'
                : _selectedPreview != null
                    ? 'Uploaded · save the branch to use this cover'
                    : _coverUrl?.isNotEmpty == true
                        ? 'Saved branch cover'
                        : 'JPG or PNG, up to 2 MB.'),
        if (widget.pickCover != null) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _locked ? null : _uploadCover,
              icon: const Icon(Icons.image_outlined),
              label: Text(_uploading
                  ? 'Uploading…'
                  : _coverUrl?.isNotEmpty == true
                      ? 'Replace cover'
                      : 'Upload cover'),
            ),
            if (_coverUploadFailed) ...[
              TextButton(
                onPressed:
                    _locked ? null : () => _uploadCover(retry: _selectedCover),
                child: const Text('Retry upload'),
              ),
              TextButton(
                onPressed: _locked
                    ? null
                    : () => setState(() {
                          _selectedPreview = null;
                          _selectedCover = null;
                          _coverUploadFailed = false;
                          _coverError = null;
                          _error = null;
                        }),
                child: const Text('Discard selected cover'),
              ),
            ],
          ]),
        ],
        if (_coverError case final String message)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _errorText(message)),
      ]);

  Widget _location() {
    final point = _coordinates;
    return _section('Map location', [
      _note(
          'Find the map location from the full branch address. Coordinates are filled automatically.'),
      const SizedBox(height: 12),
      Text(_fullAddress.isEmpty
          ? 'Enter the branch address first.'
          : _fullAddress),
      const SizedBox(height: 12),
      Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
              onPressed: _locked ? null : _findAddress,
              icon: _geocoding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.location_searching_rounded),
              label: Text(_geocoding
                  ? 'Finding location…'
                  : 'Find location from address'))),
      if (_geocodeError != null) ...[
        const SizedBox(height: 10),
        _errorText(_geocodeError!)
      ],
      if (_addressMatches.length > 1) ...[
        const SizedBox(height: 12),
        _note('Choose the address that matches this branch:'),
        for (final match in _addressMatches)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                  onPressed: _locked ? null : () => _useAddressMatch(match),
                  child: Text(match['label'].toString()))),
      ],
      const SizedBox(height: 14),
      _fieldPair(_field('latitude'), _field('longitude'), breakpoint: 220),
      const SizedBox(height: 12),
      if (point != null) ...[
        BranchMap(
            key: ValueKey(
                ('branch-address-location', point.latitude, point.longitude)),
            pin: point,
            height: 180),
        const SizedBox(height: 10),
        _note(_addressMatched
            ? 'Address matched. Check the preview before saving.'
            : 'Existing saved location has not been matched to this address. Use address lookup to verify it.'),
        if (_addressMatched && _locationMatch != null) Text(_locationMatch!),
      ] else
        _note(
            'No location matched. Changing the address clears its previous map location.'),
      const SizedBox(height: 10),
      _note(
          'Address search: © OpenStreetMap contributors · Nominatim. Use a public business address.'),
    ]);
  }

  Widget _errorText(String message) => Semantics(
        liveRegion: true,
        child: Text(message,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      );

  Widget _heading() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: _locked ? null : _cancel,
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Back to branches'),
          ),
          const SizedBox(height: 8),
          Text(_creating ? 'Add Branch' : 'Edit Branch',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            _creating
                ? 'Set up a gym location and its operating details.'
                : 'Update the profile and operating details for ${widget.branch?['displayName'] ?? _identity}.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (!_creating) ...[
            const SizedBox(height: 8),
            _note(
                '$_identity · ${widget.branch?['status'] == 'inactive' ? 'Inactive' : 'Active'}'),
          ],
        ],
      );

  Widget _columns() => LayoutBuilder(builder: (context, constraints) {
        final left = _sectionStack([
          _basic(),
          _address(),
          _contact(),
          _openingHours(),
          _facilitiesSection(),
          _equipmentSection(),
          _status()
        ]);
        final right = _sectionStack([_cover(), _location()]);
        if (constraints.maxWidth < 860) {
          return _sectionStack([left, right]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: left),
            const SizedBox(width: 20),
            Expanded(flex: 2, child: right),
          ],
        );
      });

  Widget _sectionStack(List<Widget> sections) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: sections,
      );

  Widget _footer(double padding) => ColoredBox(
        color: AppColors.surface,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.hairline)),
          ),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1260),
              child: Padding(
                padding:
                    EdgeInsets.symmetric(horizontal: padding, vertical: 10),
                child: LayoutBuilder(builder: (context, constraints) {
                  final actions = Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      if (!_creating)
                        OutlinedButton.icon(
                          onPressed: _locked ? null : _changeStatus,
                          style: widget.branch?['status'] == 'inactive'
                              ? null
                              : OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.danger),
                          icon: Icon(widget.branch?['status'] == 'inactive'
                              ? Icons.check_circle_outline
                              : Icons.block_outlined),
                          label: Text(widget.branch?['status'] == 'inactive'
                              ? 'Activate branch'
                              : 'Deactivate branch'),
                        ),
                      OutlinedButton(
                        onPressed: _locked ? null : _cancel,
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: _locked ? null : _save,
                        child: Text(_busy
                            ? 'Saving…'
                            : _creating
                                ? 'Save Branch'
                                : 'Save Changes'),
                      ),
                    ],
                  );
                  final status = switch ((_error, _dirty)) {
                    (final String message, _) => _errorText(message),
                    (null, true) => _note('Unsaved changes'),
                    _ => const SizedBox.shrink(),
                  };
                  if (constraints.maxWidth < 520) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [status, actions],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: status),
                      const SizedBox(width: 12),
                      actions,
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.bg,
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = constraints.maxWidth < 520 ? 16.0 : 28.0;
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('branch-editor-scroll'),
                  padding: EdgeInsets.fromLTRB(padding, 22, padding, 30),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1204),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _heading(),
                            const SizedBox(height: 20),
                            _columns()
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _footer(padding),
            ],
          );
        }),
      );
}
