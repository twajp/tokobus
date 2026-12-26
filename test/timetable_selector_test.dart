import 'package:flutter_test/flutter_test.dart';
import 'package:tokobus/data/timetable_dataset.dart';
import 'package:tokobus/services/code.dart';
import 'package:tokobus/services/timetable_provider.dart';

import 'timetable_fixture.dart';

void main() {
  final dataset = TimetableDataset.fromJson(timetableFixture());

  test('開始日と終了日の両方を含み、終了後は通常ダイヤに戻る', () {
    expect(dataset.periodFor(DateTime(2026, 12, 21, 23, 59))?.id, 'semester');
    expect(dataset.periodFor(DateTime(2026, 12, 22))?.id, 'winter');
    expect(dataset.periodFor(DateTime(2027, 1, 5, 23, 59))?.id, 'winter');
    expect(dataset.periodFor(DateTime(2027, 1, 6))?.id, 'semester');
    expect(dataset.periodFor(DateTime(2000, 1, 1))?.id, 'semester');
    expect(dataset.periodFor(DateTime(1999, 12, 31)), isNull);
  });

  test('授業実施祝日は平日、臨時休業日は日曜・祝日ダイヤを使う', () {
    expect(selectDailyTimetable(dataset, DateTime(2026, 11, 3)).pattern, 'weekday');
    final holiday = selectDailyTimetable(dataset, DateTime(2026, 12, 25));
    expect(holiday.pattern, 'sunday-holiday');
    expect(holiday.routes[BusRoute.campusFrc.index].status, ServiceStatus.noService);
  });

  test('特別ダイヤ・PDF案内を路線単位で優先し、全路線運休日が最優先', () {
    final special = selectDailyTimetable(dataset, DateTime(2027, 1, 30));
    expect(special.routes[0].timetable?.departures.single.departureTime, '10:00');
    expect(special.routes[1].status, ServiceStatus.pdfOnly);
    expect(special.routes[2].status, ServiceStatus.scheduled);
    final holiday = selectDailyTimetable(dataset, DateTime(2027, 1, 1));
    expect(holiday.routes.every((route) => route.status == ServiceStatus.noService), isTrue);
  });

  test('空のCSV相当のダイヤは運休、未定義ダイヤは未登録', () {
    final winter = selectDailyTimetable(dataset, DateTime(2026, 12, 26));
    expect(winter.routes[BusRoute.campusFrc.index].status, ServiceStatus.noService);
    final missing = timetableFixture();
    (missing['timetables'] as Map).remove('semester/station-campus/weekday');
    final selected = selectDailyTimetable(TimetableDataset.fromJson(missing), DateTime(2026, 10, 2));
    expect(selected.routes.first.status, ServiceStatus.unregistered);
  });

  test('一便だけの時刻表・最終便後・PDFのみの路線も安全に表示できる', () {
    final before = code(dataset, now: DateTime(2026, 10, 2, 7, 59));
    expect(before['compactTables'][0][0][0], '-');
    expect(before['compactTables'][0][1][0], '08:00');
    expect(before['compactTables'][0][2][0], '-');
    final after = code(dataset, now: DateTime(2026, 10, 2, 8, 1));
    expect(after['compactTables'][0][0][0], '08:00');
    expect(after['compactTables'][0][1][0], '-');
    final pdf = code(dataset, now: DateTime(2027, 1, 30, 8));
    expect(pdf['routeStatuses'][1], ServiceStatus.pdfOnly);
    expect(pdf['tableInfo']['selectedTableNames'][1], '');
    expect(pdf['compactTables'][1][1][0], '-');
  });

  test('未知のスキーマや無効な日付は拒否する', () {
    final unknown = timetableFixture()..['schemaVersion'] = 2;
    expect(() => TimetableDataset.fromJson(unknown), throwsFormatException);
    expect(() => parseCalendarDate('2026-02-30'), throwsFormatException);
  });
}
