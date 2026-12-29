import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// A small database of its own for something the app learns, opened when it
/// is first needed and then kept open.
class LearningDatabase {
  LearningDatabase(this.name, this.version, this.onCreate);

  final String name;
  final int version;
  final OnDatabaseCreateFn onCreate;
  Future<Database>? _opening;

  Future<Database> open() => _opening ??= () async {
    try {
      return await openDatabase(
        p.join(await getDatabasesPath(), name),
        version: version,
        onCreate: onCreate,
      );
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }();
}
