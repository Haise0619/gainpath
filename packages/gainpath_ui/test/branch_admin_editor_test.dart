import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_ui/gainpath_ui.dart';

Finder _field(String name) => find.widgetWithText(TextFormField, name);

Future<void> _openEditor(WidgetTester tester, BranchRequest request,
    {String action = 'Add Branch',
    Size viewport = const Size(1280, 960),
    TextScaler textScale = TextScaler.noScaling}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScale),
      child: child!,
    ),
    home: BranchDirectoryPage(
      admin: true,
      openDirections: (_) async => true,
      request: request,
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('adding a branch uses a full-page editor and guards dirty fields',
      (tester) async {
    await _openEditor(tester, (_) async => {'records': []});

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Deactivate branch'), findsNothing);
    expect(find.text('Activate branch'), findsNothing);
    expect(find.text('Back to branches'), findsOneWidget);
    await tester.enterText(_field('Branch name'), 'Fixture Gym');
    await tester.tap(find.text('Back to branches'));
    await tester.pumpAndSettle();

    expect(find.text('Discard branch changes?'), findsOneWidget);
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(find.text('Branch Management'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicate ID leaves the editor open with entered branch data',
      (tester) async {
    final saves = <Map<String, Object?>>[];
    await _openEditor(tester, (input) async {
      if (input['action'] == 'save') {
        saves.add(input);
        throw const BranchSaveException(code: 'already-exists');
      }
      return {'records': []};
    });

    await tester.enterText(_field('Branch ID'), 'north');
    await tester.enterText(_field('Branch name'), 'North Gym');
    await tester.tap(find.text('Save Branch'));
    await tester.pumpAndSettle();

    expect(saves.single['branchId'], 'north');
    expect(saves.single['create'], isTrue);
    expect(saves.single['branch'], containsPair('status', 'active'));
    expect(find.text('This branch ID already exists.'), findsWidgets);
    expect(find.text('North Gym'), findsOneWidget);
  });

  testWidgets(
      'address lookup fills read-only coordinates and address edits invalidate them',
      (tester) async {
    final saves = <Map<String, Object?>>[];
    await _openEditor(tester, (input) async {
      if (input['action'] == 'lookupBranchAddress')
        return {
          'matches': [
            {
              'id': 'one',
              'label': '12 Example Road, George Town',
              'latitude': 5.4,
              'longitude': 100.3
            }
          ]
        };
      if (input['action'] == 'save') saves.add(input);
      return {'records': []};
    });
    await tester.enterText(_field('Branch ID'), 'fixture');
    await tester.enterText(_field('Branch name'), 'Fixture Gym');
    await tester.enterText(_field('Street address'), '12 Example Road');
    final findAddress = find.text('Find location from address');
    await tester.ensureVisible(findAddress);
    await tester.tap(findAddress);
    await tester.pumpAndSettle();
    expect(find.text('5.4'), findsOneWidget);
    expect(find.text('100.3'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(
        tester
            .widget<TextField>(find.descendant(
                of: _field('Latitude'), matching: find.byType(TextField)))
            .readOnly,
        isTrue);
    expect(find.text('Pick Location on Map'), findsNothing);
    await tester.ensureVisible(_field('Street address'));
    await tester.enterText(_field('Street address'), '24 Different Road');
    await tester.pumpAndSettle();
    expect(find.text('5.4'), findsNothing);
    await tester.tap(find.text('Save Branch'));
    await tester.pumpAndSettle();
    expect(saves, isEmpty);
    expect(
        find.text(
            'Find the map location from the current address before saving.'),
        findsWidgets);
    await tester.ensureVisible(findAddress);
    await tester.tap(findAddress);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Branch'));
    await tester.pumpAndSettle();
    expect(saves.single['branch'], containsPair('latitude', 5.4));
    expect((saves.single['branch'] as Map)['locationAddress'],
        contains('24 Different Road'));
  });
  testWidgets('ambiguous address requires selecting a matching address result',
      (tester) async {
    await _openEditor(
        tester,
        (input) async => input['action'] == 'lookupBranchAddress'
            ? {
                'matches': [
                  {
                    'id': 'a',
                    'label': 'Example Road, George Town',
                    'latitude': 5.4,
                    'longitude': 100.3
                  },
                  {
                    'id': 'b',
                    'label': 'Example Road, Butterworth',
                    'latitude': 5.5,
                    'longitude': 100.4
                  },
                ]
              }
            : {'records': []});
    await tester.enterText(_field('Street address'), 'Example Road');
    final lookup = find.text('Find location from address');
    await tester.ensureVisible(lookup);
    await tester.tap(lookup);
    await tester.pumpAndSettle();
    expect(find.text('5.4'), findsNothing);
    final result = find.text('Example Road, Butterworth');
    await tester.ensureVisible(result);
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.text('5.5'), findsOneWidget);
    expect(find.text('100.4'), findsOneWidget);
  });

  testWidgets('renaming preserves the branch ID and persisted schedule',
      (tester) async {
    const originalHours = [
      {'open': '09:00', 'close': '21:00'},
      {'allDay': true},
      {'closed': true},
      {'closed': true},
      {'closed': true},
      {'closed': true},
      {'closed': true},
    ];
    final saves = <Map<String, Object?>>[];
    final saveResponse = Completer<Map<String, dynamic>>();
    await _openEditor(
      tester,
      (input) async => switch (input['action']) {
        'save' => () {
            saves.add(input);
            return saveResponse.future;
          }(),
        'branchStats' => {
            'coaches': 0,
            'equipment': 0,
            'bookings': 0,
            'visits': 0
          },
        _ => {
            'records': [
              {
                'branchId': 'stable-north',
                'displayName': 'Original Gym',
                'address': '123 Fixture Street',
                'status': 'inactive',
                'facilities': ['Rack', 'Studio'],
                'openingHours': originalHours,
                'timeZone': 'Asia/Kuala_Lumpur',
              }
            ],
          },
      },
      action: 'Manage Branch',
    );
    await tester.tap(find.text('Edit Branch'));
    await tester.pumpAndSettle();
    final lockedId = find.descendant(
        of: _field('Branch ID'), matching: find.byType(TextField));
    expect(tester.widget<TextField>(lockedId).readOnly, isTrue);
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('21:00'), findsOneWidget);

    final closingField = tester.widget<TextFormField>(
      find.ancestor(of: find.text('21:00'), matching: find.byType(TextFormField)));
    for (final invalidClose in ['08:00', '09:00']) {
      closingField.controller!.text = invalidClose;
      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      expect(find.text('Closing time must be later than opening time for Monday.'), findsOneWidget);
      expect(saves, isEmpty);
    }
    closingField.controller!.text = '21:00';

    await tester.enterText(_field('Branch name'), 'Renamed Gym');
    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(saves.single['branchId'], 'stable-north');
    expect(saves.single['create'], isFalse);
    final branch = saves.single['branch'] as Map;
    expect(branch, containsPair('displayName', 'Renamed Gym'));
    expect(branch, containsPair('address', '123 Fixture Street'));
    expect(branch, containsPair('status', 'inactive'));
    expect(branch, containsPair('openingHours', originalHours));
    expect(branch, containsPair('facilities', ['Rack', 'Studio']));
    expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Saving…'),
            )
            .onPressed,
        isNull);

    saveResponse.complete(<String, dynamic>{});
    await tester.pumpAndSettle();
    expect(saves, hasLength(1));
    expect(find.text('Save Changes'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final originalStatus in ['active', 'inactive']) {
    testWidgets(
        'existing $originalStatus branch confirms and saves status with edits',
        (tester) async {
      final saves = <Map<String, Object?>>[];
      await _openEditor(tester, (input) async {
        if (input['action'] == 'save') {
          saves.add(input);
          throw const BranchSaveException(code: 'permission-denied');
        }
        if (input['action'] == 'branchStats') {
          return {'coaches': 0, 'equipment': 0, 'bookings': 0, 'visits': 0};
        }
        return {
          'records': [
            {
              'branchId': 'main',
              'displayName': 'Main',
              'status': originalStatus
            }
          ]
        };
      }, action: 'Manage Branch');
      await tester.tap(find.text('Edit Branch'));
      await tester.pumpAndSettle();
      if (originalStatus == 'inactive') {
        tester.view.physicalSize = const Size(390, 780);
        await tester.pumpAndSettle();
      }
      await tester.enterText(_field('Branch name'), 'Edited Main');
      final activate = originalStatus == 'inactive';
      final label = activate ? 'Activate branch' : 'Deactivate branch';
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(AdminDialog), findsOneWidget);
      expect(find.textContaining('current edits'), findsOneWidget);
      expect(saves, isEmpty);
      await tester.tap(find.descendant(
          of: find.byType(AdminDialog), matching: find.text('Cancel')));
      await tester.pumpAndSettle();
      expect(saves, isEmpty);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(
          find.text(activate ? 'Save and activate' : 'Save and deactivate'));
      await tester.pumpAndSettle();
      final data = saves.single['branch'] as Map;
      expect(data['status'], activate ? 'active' : 'inactive');
      expect(data['displayName'], 'Edited Main');
      expect(saves.single['branchId'], 'main');
      expect(find.text('Edited Main'), findsOneWidget);
      expect(find.text('Your account cannot save branches.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'status save is validated and cannot be submitted again while pending',
      (tester) async {
    var saves = 0;
    final pending = Completer<Map<String, dynamic>>();
    await _openEditor(tester, (request) async {
      if (request['action'] == 'save') {
        saves++;
        return pending.future;
      }
      if (request['action'] == 'branchStats') {
        return {'coaches': 0, 'equipment': 0, 'bookings': 0, 'visits': 0};
      }
      return {
        'records': [
          {'branchId': 'main', 'displayName': 'Main', 'status': 'active'}
        ]
      };
    }, action: 'Manage Branch');
    await tester.tap(find.text('Edit Branch'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Branch name'), '');
    await tester.tap(find.text('Deactivate branch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and deactivate'));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(find.text('Enter a branch name of up to 120 characters.'),
        findsWidgets);
    await tester.enterText(_field('Branch name'), 'Main');
    await tester.tap(find.text('Deactivate branch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and deactivate'));
    await tester.pump();
    final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Deactivate branch'));
    expect(button.onPressed, isNull);
    expect(saves, 1);
    pending.completeError(const BranchSaveException(code: 'permission-denied'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.text('Your account cannot save branches.'), findsOneWidget);
    expect(
        tester
            .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Deactivate branch'))
            .onPressed,
        isNotNull);
  });

  testWidgets('new branch defaults Malaysia and validates email before saving',
      (tester) async {
    var saves = 0;
    await _openEditor(tester, (request) async {
      if (request['action'] == 'save') saves++;
      return {'records': []};
    });
    expect(find.text('Malaysia'), findsWidgets);
    await tester.enterText(_field('Branch ID'), 'fixture');
    await tester.enterText(_field('Branch name'), 'Fixture');
    await tester.ensureVisible(_field('Email'));
    await tester.enterText(_field('Email'), 'broken@');
    await tester.tap(find.text('Save Branch'));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(find.text('Enter a valid email address.'), findsWidgets);
    expect(find.text('Save the branch before managing equipment.'),
        findsOneWidget);
  });
  testWidgets('editor stacks at a narrow viewport with large text',
      (tester) async {
    await _openEditor(
      tester,
      (_) async => {'records': []},
      viewport: const Size(390, 780),
      textScale: const TextScaler.linear(1.6),
    );

    expect(find.text('Save Branch').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Map location'));
    await tester.pumpAndSettle();
    expect(find.text('Map location').hitTestable(), findsOneWidget);
    expect(find.text('Save Branch').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
