import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'ward_database.g.dart';

class ProjectsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get projectJson => text()();
  TextColumn get thumbnailPath => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus => text().withDefault(const Constant('local'))();
  TextColumn get remoteId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [ProjectsTable])
class WardDatabase extends _$WardDatabase {
  WardDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'ward_cut_db'));

  @override
  int get schemaVersion => 1;

  Stream<List<ProjectsTableData>> watchAllProjects() {
    return (select(projectsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .watch();
  }

  Future<ProjectsTableData?> getProjectRow(String id) {
    return (select(projectsTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<void> upsertProject(ProjectsTableCompanion entry) {
    return into(projectsTable).insertOnConflictUpdate(entry);
  }

  Future<void> deleteProjectRow(String id) {
    return (delete(projectsTable)..where((t) => t.id.equals(id))).go();
  }
}
