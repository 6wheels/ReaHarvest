import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/single_instance.dart';

/// One instance per data folder (SPEC §5.1, #300):
/// `flutter test integration_test/single_instance_test.dart -d windows`.
/// The second launches take the same lock, send the same request and read the
/// same port file as `main()`; the window is only counted.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('reaharvest_it_instance');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  test(
    'a second launch shows the running instance, another folder starts',
    () async {
      final data = p.join(root.path, 'data');
      final other = p.join(root.path, 'other');

      // First launch.
      final shown = Completer<void>();
      final first = InstanceLock.tryAcquire(data)!;
      final server = await ActivationServer.start(data, shown.complete);
      addTearDown(server.close);

      // Second launch, same data folder: refused, asks, then quits.
      // Locks of one process do not exclude each other outside Windows (the
      // unit test holds the lock from a child process).
      if (Platform.isWindows) expect(InstanceLock.tryAcquire(data), isNull);
      expect(await requestActivation(data), isTrue);
      await shown.future.timeout(const Duration(seconds: 5));

      // A copy with its own data folder runs side by side.
      final third = InstanceLock.tryAcquire(other);
      expect(third, isNotNull);
      third!.release();
      first.release();
    },
  );
}
