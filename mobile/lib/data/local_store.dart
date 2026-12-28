import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';
import '../domain/voice_prefs.dart';

class PendingBatch {
  const PendingBatch({required this.trip, required this.points, required this.lastId});

  final Map<String, dynamic> trip;
  final List<Map<String, dynamic>> points;
  final int? lastId;
}

class DownloadedAxis {
  const DownloadedAxis({required this.axisId, required this.version, required this.name, required this.savedAt});

  final int axisId;
  final int version;
  final String name;
  final DateTime savedAt;
}

/// Stockage local (SQLite) : paquets hors ligne, préférences, et file d'envoi
/// des traces et signalements (envoyés quand le réseau revient).
class LocalStore {
  Database? _db;

  Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'wakajam.db'),
        version: 2,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE packages (
              axis_id INTEGER PRIMARY KEY,
              version INTEGER NOT NULL,
              name TEXT NOT NULL,
              json TEXT NOT NULL,
              saved_at TEXT NOT NULL
            )''');
          await db.execute('CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await _createQueues(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createQueues(db);
        },
      );

  static Future<void> _createQueues(Database db) async {
    await db.execute('CREATE TABLE trips (id TEXT PRIMARY KEY, json TEXT NOT NULL)');
    await db.execute('''
      CREATE TABLE pending_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trip_id TEXT NOT NULL,
        json TEXT NOT NULL
      )''');
    await db.execute('CREATE INDEX idx_pending_points_trip ON pending_points (trip_id, id)');
    await db.execute('CREATE TABLE pending_reports (client_id TEXT PRIMARY KEY, json TEXT NOT NULL)');
  }

  // --- File d'envoi : trajets et points -----------------------------------

  Future<void> saveTrip(Map<String, dynamic> trip) async {
    await (await db).insert(
      'trips',
      {'id': trip['id'], 'json': jsonEncode(trip)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> addPoint(String tripId, Map<String, dynamic> point) async {
    await (await db).insert('pending_points', {'trip_id': tripId, 'json': jsonEncode(point)});
  }

  /// Prochain lot à envoyer : un trajet et au plus [limit] de ses points.
  Future<PendingBatch?> nextBatch({int limit = 500}) async {
    final d = await db;
    final first = await d.query('pending_points', columns: ['trip_id'], orderBy: 'id', limit: 1);
    String? tripId;
    if (first.isNotEmpty) {
      tripId = first.first['trip_id'] as String;
    } else {
      // Pas de point en attente : un trajet terminé dont la fin n'a pas encore été envoyée
      for (final t in await d.query('trips')) {
        final saved = jsonDecode(t['json'] as String) as Map<String, dynamic>;
        if (saved['ended_at'] != null) {
          tripId = t['id'] as String;
          break;
        }
      }
      if (tripId == null) return null;
    }
    final tripRows = await d.query('trips', where: 'id = ?', whereArgs: [tripId]);
    if (tripRows.isEmpty) {
      await d.delete('pending_points', where: 'trip_id = ?', whereArgs: [tripId]);
      return null;
    }
    final rows = await d.query(
      'pending_points',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'id',
      limit: limit,
    );
    return PendingBatch(
      trip: jsonDecode(tripRows.first['json'] as String) as Map<String, dynamic>,
      points: [for (final r in rows) jsonDecode(r['json'] as String) as Map<String, dynamic>],
      lastId: rows.isEmpty ? null : rows.last['id'] as int,
    );
  }

  /// Supprime les points envoyés ; oublie le trajet s'il est terminé et entièrement envoyé.
  Future<void> ackBatch(PendingBatch b) async {
    final d = await db;
    final tripId = b.trip['id'] as String;
    if (b.lastId != null) {
      await d.delete('pending_points', where: 'trip_id = ? AND id <= ?', whereArgs: [tripId, b.lastId]);
    }
    final left = Sqflite.firstIntValue(
      await d.rawQuery('SELECT COUNT(*) FROM pending_points WHERE trip_id = ?', [tripId]),
    );
    final trip = await d.query('trips', where: 'id = ?', whereArgs: [tripId]);
    if ((left ?? 0) == 0 && trip.isNotEmpty) {
      final saved = jsonDecode(trip.first['json'] as String) as Map<String, dynamic>;
      if (saved['ended_at'] != null) await d.delete('trips', where: 'id = ?', whereArgs: [tripId]);
    }
  }

  Future<int> pendingPointCount() async =>
      Sqflite.firstIntValue(await (await db).rawQuery('SELECT COUNT(*) FROM pending_points')) ?? 0;

  // --- File d'envoi : signalements ----------------------------------------

  Future<void> addReport(Map<String, dynamic> report) async {
    await (await db).insert(
      'pending_reports',
      {'client_id': report['client_id'], 'json': jsonEncode(report)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> pendingReports() async {
    final rows = await (await db).query('pending_reports');
    return [for (final r in rows) jsonDecode(r['json'] as String) as Map<String, dynamic>];
  }

  Future<void> removeReport(String clientId) async {
    await (await db).delete('pending_reports', where: 'client_id = ?', whereArgs: [clientId]);
  }

  Future<AxisPackage> savePackage(String json) async {
    final pkg = AxisPackage.fromJson(jsonDecode(json) as Map<String, dynamic>);
    await (await db).insert(
      'packages',
      {
        'axis_id': pkg.axisId,
        'version': pkg.version,
        'name': pkg.axisName,
        'json': json,
        'saved_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return pkg;
  }

  Future<AxisPackage?> loadPackage(int axisId) async {
    final rows = await (await db).query('packages', where: 'axis_id = ?', whereArgs: [axisId]);
    if (rows.isEmpty) return null;
    return AxisPackage.fromJson(jsonDecode(rows.first['json'] as String) as Map<String, dynamic>);
  }

  Future<Map<int, DownloadedAxis>> downloaded() async {
    final rows = await (await db).query('packages', columns: ['axis_id', 'version', 'name', 'saved_at']);
    return {
      for (final r in rows)
        r['axis_id'] as int: DownloadedAxis(
          axisId: r['axis_id'] as int,
          version: r['version'] as int,
          name: r['name'] as String,
          savedAt: DateTime.parse(r['saved_at'] as String),
        ),
    };
  }

  Future<void> savePrefs(VoicePrefs prefs) async {
    await (await db).insert(
      'kv',
      {'key': 'voice_prefs', 'value': jsonEncode(prefs.toJson())},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<bool> hasPrefs() async =>
      (await (await db).query('kv', where: 'key = ?', whereArgs: ['voice_prefs'])).isNotEmpty;

  Future<VoicePrefs> loadPrefs() async {
    final rows = await (await db).query('kv', where: 'key = ?', whereArgs: ['voice_prefs']);
    if (rows.isEmpty) return const VoicePrefs();
    return VoicePrefs.fromJson(jsonDecode(rows.first['value'] as String) as Map<String, dynamic>);
  }

  /// Choix du conducteur sur le partage de ses trajets : null tant qu'il n'a pas répondu.
  Future<bool?> loadTelemetryConsent() async {
    final rows = await (await db).query('kv', where: 'key = ?', whereArgs: ['telemetry_consent']);
    if (rows.isEmpty) return null;
    return rows.first['value'] == 'true';
  }

  Future<void> saveTelemetryConsent(bool value) async {
    await (await db).insert(
      'kv',
      {'key': 'telemetry_consent', 'value': value ? 'true' : 'false'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Affichage choisi pendant la conduite : 'route' (vue route, par défaut) ou 'simple'.
  Future<String> loadDriveView() async {
    final rows = await (await db).query('kv', where: 'key = ?', whereArgs: ['drive_view']);
    if (rows.isEmpty) return 'route';
    return rows.first['value'] as String;
  }

  Future<void> saveDriveView(String value) async {
    await (await db).insert(
      'kv',
      {'key': 'drive_view', 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<bool> onboardingDone() async =>
      (await (await db).query('kv', where: 'key = ?', whereArgs: ['onboarding_done'])).isNotEmpty;

  Future<void> saveOnboardingDone() async {
    await (await db).insert(
      'kv',
      {'key': 'onboarding_done', 'value': 'true'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removePackage(int axisId) async {
    await (await db).delete('packages', where: 'axis_id = ?', whereArgs: [axisId]);
  }

  /// Efface ce qui appartient au compte. Les axes et la préparation du téléphone restent.
  Future<void> clearAccountData() async {
    final d = await db;
    await d.delete('pending_points');
    await d.delete('trips');
    await d.delete('pending_reports');
    await d.delete('kv', where: 'key IN (?, ?)', whereArgs: ['telemetry_consent', 'voice_prefs']);
  }
}
