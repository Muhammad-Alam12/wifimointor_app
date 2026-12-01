import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local SQLite database. All history stays on the device.
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const _version = 1;

  /// Opens the app database. Tests pass an FFI [factory] and an in-memory [path].
  static Future<AppDatabase> open({String name = 'wifi_monitor.db', DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), name);
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: _version, onCreate: (db, v) async => _create(db)),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();

  static Future<void> _create(Database db) async {
    final b = db.batch();
    b.execute('''
      CREATE TABLE speed_tests(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        started_at INTEGER NOT NULL,
        download_mbps REAL, upload_mbps REAL, ping_ms REAL, jitter_ms REAL,
        duration_ms INTEGER, server_name TEXT, server_location TEXT,
        connection_type TEXT, ssid TEXT,
        downloaded_bytes INTEGER, uploaded_bytes INTEGER, error TEXT)''');
    b.execute('''
      CREATE TABLE devices(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        network_key TEXT NOT NULL, identity TEXT NOT NULL,
        ip TEXT NOT NULL, mac TEXT, hostname TEXT, custom_name TEXT,
        vendor TEXT, model TEXT, sources TEXT, open_ports TEXT,
        first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
        UNIQUE(network_key, identity))''');
    b.execute('''
      CREATE TABLE device_events(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        network_key TEXT NOT NULL, identity TEXT NOT NULL, label TEXT NOT NULL,
        kind TEXT NOT NULL, source TEXT NOT NULL, at INTEGER NOT NULL)''');
    b.execute('CREATE INDEX idx_events_at ON device_events(at)');
    b.execute('CREATE TABLE scan_runs(network_key TEXT NOT NULL, source TEXT NOT NULL, at INTEGER NOT NULL)');
    b.execute('''
      CREATE TABLE usage_samples(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL,
        rx INTEGER NOT NULL, tx INTEGER NOT NULL,
        network_type TEXT NOT NULL, ssid TEXT)''');
    b.execute('CREATE INDEX idx_usage_start ON usage_samples(start_ms)');
    b.execute('''
      CREATE TABLE router_usage(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        router_id TEXT NOT NULL, mac TEXT NOT NULL, at INTEGER NOT NULL,
        rx INTEGER NOT NULL, tx INTEGER NOT NULL)''');
    b.execute('CREATE INDEX idx_router_usage ON router_usage(router_id, mac, at)');
    b.execute('''
      CREATE TABLE router_totals(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        router_id TEXT NOT NULL, at INTEGER NOT NULL,
        rx INTEGER NOT NULL, tx INTEGER NOT NULL)''');
    b.execute('CREATE INDEX idx_router_totals ON router_totals(router_id, at)');
    await b.commit(noResult: true);
  }
}
