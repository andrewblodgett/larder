import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/platform/whole_file.dart';

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('larder_whole_file'));
  tearDown(() => folder.deleteSync(recursive: true));

  test('quick writes land in order, the last one winning', () async {
    final file = WholeFile(File('${folder.path}/a.json'));
    await Future.wait([for (var n = 0; n < 20; n++) file.write('$n')]);
    expect(file.file.readAsStringSync(), '19');
  });

  test('a failed write does not stop the ones after it', () async {
    final missing = Directory('${folder.path}/later');
    final file = WholeFile(File('${missing.path}/a.json'));
    await expectLater(file.write('lost'), throwsA(isA<FileSystemException>()));
    missing.createSync();
    await file.write('kept');
    expect(file.file.readAsStringSync(), 'kept');
  });
}
