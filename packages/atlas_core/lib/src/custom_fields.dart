import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';
import 'phase2.dart';
import 'repositories.dart';

const fieldTypes = ['text', 'number', 'date', 'bool', 'choice'];

class FieldRow {
  FieldRow(this.defId, this.name, this.type, this.options, this.value);
  final String defId, name, type;
  final List<String> options;

  /// Always a string (or null when unset): 'true'/'false' for bool, yyyy-mm-dd for date.
  final String? value;
}

class FieldValueError implements Exception {
  FieldValueError(this.reason);
  final String reason; // number | date | bool | choice
  @override
  String toString() => 'invalid $reason value';
}

String? _validate(String type, List<String> options, String? v) {
  if (v == null || v.isEmpty) return null;
  switch (type) {
    case 'number':
      if (double.tryParse(v.replaceAll(',', '.')) == null) throw FieldValueError('number');
      return v.replaceAll(',', '.');
    case 'date':
      final d = DateTime.tryParse(v);
      // Dart rolls 2027-02-30 over to March 2nd, so compare the round trip.
      String two(int n) => n.toString().padLeft(2, '0');
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v) || d == null || '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}' != v) {
        throw FieldValueError('date');
      }
      return v;
    case 'bool':
      if (v != 'true' && v != 'false') throw FieldValueError('bool');
      return v;
    case 'choice':
      if (!options.contains(v)) throw FieldValueError('choice');
      return v;
    default:
      return v;
  }
}

extension AtlasCustomFields on AtlasRepo {
  /// [entity] is the singular entity name ('account', 'platform', ...).
  Future<String> addFieldDef(String entity, String name,
      {String valueType = 'text', List<String> options = const []}) async {
    if (!entityTables.containsKey(entity)) throw ArgumentError('unknown entity $entity');
    if (!fieldTypes.contains(valueType)) throw ArgumentError('unknown type $valueType');
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('empty name');
    if (valueType == 'choice' && options.isEmpty) throw ArgumentError('choice needs options');
    final row = await db.into(db.customFieldDefs).insertReturning(CustomFieldDefsCompanion.insert(
        entityType: entity,
        name: n,
        valueType: Value(valueType),
        options: Value(valueType == 'choice' ? jsonEncode(options) : null)));
    await logEvent('custom_field_def', row.id, 'create', after: await rowOf('custom_field_def', row.id));
    return row.id;
  }

  /// Sets (or, with null/empty, clears) one field value. Clearing is a soft delete,
  /// setting again restores the row, so history and sync stay consistent.
  Future<void> setFieldValue(String defId, String entityId, String? value) async {
    final def = await (db.select(db.customFieldDefs)..where((t) => t.id.equals(defId))).getSingle();
    final opts = def.options == null ? <String>[] : [for (final o in jsonDecode(def.options!) as List) '$o'];
    final v = _validate(def.valueType, opts, value?.trim());
    final existing = await (db.select(db.customFieldValues)
          ..where((t) => t.defId.equals(defId) & t.entityId.equals(entityId)))
        .getSingleOrNull();
    if (existing == null) {
      if (v == null) return;
      final row = await db.into(db.customFieldValues).insertReturning(
          CustomFieldValuesCompanion.insert(defId: defId, entityId: entityId, valueJson: jsonEncode(v)));
      await logEvent('custom_field_value', row.id, 'create', after: await rowOf('custom_field_value', row.id));
      return;
    }
    final alive = existing.deletedAt == null;
    if (v == null) {
      if (alive) await softDelete('custom_field_value', existing.id);
      return;
    }
    if (!alive) await restore('custom_field_value', existing.id);
    if (jsonDecode(existing.valueJson) != v) {
      await updateFields('custom_field_value', existing.id, {'value_json': jsonEncode(v)});
    }
  }

  /// Every field defined for [entity] with this record's value (null when unset).
  Stream<List<FieldRow>> watchFields(String entity, String entityId) => db
      .customSelect(
          'SELECT d.id AS def_id, d.name, d.value_type, d.options, v.value_json FROM custom_field_defs d '
          'LEFT JOIN custom_field_values v ON v.def_id = d.id AND v.entity_id = ? AND v.deleted_at IS NULL '
          'WHERE d.entity_type = ? AND d.deleted_at IS NULL ORDER BY d.created_at, d.rowid',
          variables: [Variable<String>(entityId), Variable<String>(entity)],
          readsFrom: {db.customFieldDefs, db.customFieldValues})
      .watch()
      .map((rows) => [
            for (final r in rows)
              FieldRow(
                  r.read<String>('def_id'),
                  r.read<String>('name'),
                  r.read<String>('value_type'),
                  r.readNullable<String>('options') == null
                      ? const []
                      : [for (final o in jsonDecode(r.read<String>('options')) as List) '$o'],
                  r.readNullable<String>('value_json') == null
                      ? null
                      : jsonDecode(r.read<String>('value_json')) as String?)
          ]);

  Future<void> removeFieldDef(String defId) => softDelete('custom_field_def', defId);
}
