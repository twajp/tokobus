import 'package:flutter_test/flutter_test.dart';
import 'package:tokobus/services/timetable_provider.dart';

List selectedTables(Map timetable) => timetable['tableInfo']['selectedTableNames'];
List departures(Map timetable, int route) => timetable['fullTables'][selectedTables(timetable)[route]]['table'];

void main() {
  test('冬ダイヤの期間前後は秋学期ダイヤを使用し、12月の特別ダイヤリンクを維持する', () {
    final before = timetableProvider(date: DateTime(2026, 12, 21, 23, 59));
    final after = timetableProvider(date: DateTime(2027, 1, 6));
    expect(before['tableInfo']['tableVer'], '2026年度秋学期');
    expect(after['tableInfo']['tableVer'], '2026年度秋学期');
    expect(after['url']['special_pdf'], before['url']['special_pdf']);
    for (final day in [12, 13]) {
      final date = DateTime(2026, 12, day);
      expect(timetableProvider(date: date)['url']['special_pdf'][date], isNotNull);
    }
  });

  test('12月22日0時から24日まで、スクールバスとシャトルバスの両方向が運行する', () {
    for (int day = 22; day <= 24; day++) {
      final timetable = timetableProvider(date: DateTime(2026, 12, day));
      expect(timetable['tableInfo']['tableVer'], '2026年度冬季休業期間');
      expect(timetable['tableInfo']['dayOfWeek'], '12/22〜12/24ダイヤ');
      expect(departures(timetable, 0).first, [7, 45, '北口', '×']);
      expect(departures(timetable, 0), contains(equals([9, 45, '北口', '○'])));
      expect(departures(timetable, 1).last, [22, 0, '南口', '×']);
      expect(departures(timetable, 2).first, [8, 25, '正門', '×']);
      expect(departures(timetable, 3), contains(equals([20, 55, '南門', '×'])));
    }
  });

  test('12月25日から28日までは曜日によらずスクールバスのみ運行する', () {
    for (int day = 25; day <= 28; day++) {
      final timetable = timetableProvider(date: DateTime(2026, 12, day));
      expect(timetable['tableInfo']['dayOfWeek'], '12/25〜12/28ダイヤ');
      expect(departures(timetable, 0).first, [8, 15, '北口', '×']);
      expect(departures(timetable, 0), contains(equals([12, 15, '北口', '×'])));
      expect(departures(timetable, 1), contains(equals([11, 55, '北口', '×'])));
      expect(departures(timetable, 1).last, [21, 0, '南口', '×']);
      expect(departures(timetable, 2), isEmpty);
      expect(departures(timetable, 3), isEmpty);
    }
  });

  test('12月29日から1月5日まで全路線が運休する', () {
    for (int offset = 0; offset < 8; offset++) {
      final timetable = timetableProvider(date: DateTime(2026, 12, 29 + offset, 23, 59));
      expect(timetable['tableInfo']['dayOfWeek'], 'バス運休日');
      expect(selectedTables(timetable), ['', '', '', '']);
    }
  });
}
