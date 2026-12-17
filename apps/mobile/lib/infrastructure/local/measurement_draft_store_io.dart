import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import '../../features/analytics/application/member_measurements_repository.dart';

Future<MeasurementDraftStore> createMeasurementDraftStore(
        String account) async =>
    FileMeasurementDraftStore(Directory(
        '${(await getApplicationSupportDirectory()).path}/measurement-drafts-v1/${_segment(account)}'));
String _segment(String s) => sha256.convert(utf8.encode(s)).toString();

class FileMeasurementDraftStore implements MeasurementDraftStore {
  FileMeasurementDraftStore(this.directory);
  final Directory directory;
  static final _tails = <String, Future<void>>{};
  Future<T> _exclusive<T>(Future<T> Function() work) {
    final next = (_tails[directory.path] ?? Future.value()).then((_) => work());
    _tails[directory.path] =
        next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  File _file(String key) => File('${directory.path}/${_segment(key)}.json');
  @override
  Future<Map<String, dynamic>?> read(String key) => _exclusive(() async {
        final f = _file(key);
        return await f.exists()
            ? Map<String, dynamic>.from(
                jsonDecode(await f.readAsString()) as Map)
            : null;
      });
  @override
  Future<void> write(String key, Map<String, dynamic>? value) =>
      _exclusive(() async {
        final f = _file(key);
        if (value == null) {
          if (await f.exists()) await f.delete();
          return;
        }
        if (await f.exists()) {
          final existing = jsonDecode(await f.readAsString()) as Map;
          if (existing['requestId'] != value['requestId']) {
            throw StateError('A pending save exists. Retry it first.');
          }
        }
        await directory.create(recursive: true);
        final temp = File('${f.path}.pending');
        await temp.writeAsString(jsonEncode(value), flush: true);
        await temp.rename(f.path);
      });
}
