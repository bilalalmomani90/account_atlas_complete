import 'package:atlas_core/atlas_core.dart';
import 'package:test/test.dart';

void main() {
  test('custom fields: define, set, validate, clear, restore, delete definition', () async {
    final r = AtlasRepo(AtlasDatabase(openInMemory()));
    final p = await r.addPlatform('P');
    final a = await r.addAccount(platformId: p, displayName: 'acc');
    final plan = await r.addFieldDef('account', 'Plan', valueType: 'choice', options: ['free', 'pro']);
    final seats = await r.addFieldDef('account', 'Seats', valueType: 'number');
    final due = await r.addFieldDef('account', 'Renews', valueType: 'date');
    final paid = await r.addFieldDef('account', 'Paid', valueType: 'bool');
    await r.addFieldDef('platform', 'Other entity', valueType: 'text');

    var f = await r.watchFields('account', a).first;
    expect(f.map((x) => x.name), ['Plan', 'Seats', 'Renews', 'Paid']);
    expect(f.every((x) => x.value == null), isTrue);
    expect(f.first.options, ['free', 'pro']);

    await r.setFieldValue(plan, a, 'pro');
    await r.setFieldValue(seats, a, '3,5');
    await r.setFieldValue(due, a, '2027-01-31');
    await r.setFieldValue(paid, a, 'true');
    f = await r.watchFields('account', a).first;
    expect(f.map((x) => x.value), ['pro', '3.5', '2027-01-31', 'true']);

    await expectLater(r.setFieldValue(plan, a, 'gold'), throwsA(isA<FieldValueError>()));
    await expectLater(r.setFieldValue(seats, a, 'abc'), throwsA(isA<FieldValueError>()));
    await expectLater(r.setFieldValue(due, a, '31/01/2027'), throwsA(isA<FieldValueError>()));
    await expectLater(r.setFieldValue(due, a, '2027-02-30'), throwsA(isA<FieldValueError>()));
    await expectLater(r.setFieldValue(paid, a, 'yes'), throwsA(isA<FieldValueError>()));

    await r.setFieldValue(seats, a, ''); // clear -> tombstone, row kept
    f = await r.watchFields('account', a).first;
    expect(f[1].value, isNull);
    expect((await r.dumpTable('custom_field_values')).length, 4);
    await r.setFieldValue(seats, a, '7'); // set again -> same row restored, no duplicate
    expect((await r.dumpTable('custom_field_values')).length, 4);
    expect((await r.watchFields('account', a).first)[1].value, '7');

    // another record of the same entity is independent
    final b = await r.addAccount(platformId: p, displayName: 'other');
    expect((await r.watchFields('account', b).first).every((x) => x.value == null), isTrue);

    await r.removeFieldDef(paid);
    expect((await r.watchFields('account', a).first).map((x) => x.name), ['Plan', 'Seats', 'Renews']);
    await expectLater(r.addFieldDef('account', ' ', valueType: 'text'), throwsArgumentError);
    await expectLater(r.addFieldDef('account', 'x', valueType: 'choice'), throwsArgumentError);
    await expectLater(r.addFieldDef('nope', 'x'), throwsArgumentError);
  });
}
