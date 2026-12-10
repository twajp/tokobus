import 'package:flutter_test/flutter_test.dart';
import 'package:tokobus/services/timetable_selector.dart';

void main() {
  final semester = {'startDate': DateTime(2026, 10, 1)};
  final winter = {'startDate': DateTime(2026, 12, 22), 'endDate': DateTime(2027, 1, 6)};

  test('開始日が新しい有効なダイヤを選ぶ', () {
    expect(selectTimetable([semester, winter], DateTime(2026, 12, 21, 23, 59)), same(semester));
    expect(selectTimetable([semester, winter], DateTime(2026, 12, 22)), same(winter));
    expect(selectTimetable([semester, winter], DateTime(2027, 1, 5, 23, 59)), same(winter));
  });

  test('終了日時ちょうどに、ひとつ前のダイヤへ戻る', () {
    expect(selectTimetable([winter, semester], DateTime(2027, 1, 6)), same(semester));
  });

  test('連続して期限切れの候補があればさらに前のダイヤを探す', () {
    final intervening = {'startDate': DateTime(2026, 12, 1), 'endDate': DateTime(2026, 12, 22)};
    expect(selectTimetable([intervening, semester, winter], DateTime(2027, 1, 6)), same(semester));
  });

  test('終了日なしのダイヤは従来どおり、開始日時を過ぎたら選ぶ', () {
    final older = {'startDate': DateTime(2026, 4, 1)};
    expect(selectTimetable([older, semester], DateTime(2026, 10, 1)), same(older));
    expect(selectTimetable([older, semester], DateTime(2026, 10, 1, 0, 0, 1)), same(semester));
  });

  test('有効なダイヤがなければ選ばない', () {
    expect(selectTimetable([winter], DateTime(2026, 12, 21)), isNull);
    expect(selectTimetable([winter], DateTime(2027, 1, 6)), isNull);
  });
}
