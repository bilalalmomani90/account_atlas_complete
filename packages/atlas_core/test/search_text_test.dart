import 'package:atlas_core/atlas_core.dart';
import 'package:test/test.dart';

void main() {
  test('first letters narrow down, English and Arabic', () {
    final names = ['Bilal site', 'Supabase', 'bakery app', 'Chat GPT', 'بلال', 'بيانات', 'أحمد', 'مشروع احمد'];
    expect(searchFilter('b', names, (x) => [x]), ['Bilal site', 'bakery app']);
    expect(searchFilter('bi', names, (x) => [x]), ['Bilal site']);
    expect(searchFilter('ب', names, (x) => [x]), ['بلال', 'بيانات']);
    expect(searchFilter('بل', names, (x) => [x]), ['بلال']);
  });

  test('starts-with first, then word-start, then contains', () {
    final items = ['my supabase', 'supabase one', 'xsupabasex'];
    expect(searchFilter('supa', items, (x) => [x]), ['supabase one', 'my supabase', 'xsupabasex']);
  });

  test('arabic letter variants and diacritics are ignored', () {
    expect(searchScore('احمد', ['أحمد']), 0);
    expect(searchScore('مدرسه', ['مدرسَة']), 0);
    expect(searchScore('علي', ['على']), 0);
  });

  test('several words, fields of different parts, no match', () {
    final f = ['me@mail.com', 'ChatGPT', 'resume helper'];
    expect(searchScore('chat res', f), greaterThanOrEqualTo(0));
    expect(searchScore('chat zzz', f), -1);
    expect(searchScore('mail', f), 1);
    expect(searchScore('', f), 0);
  });
}
