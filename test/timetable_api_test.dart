import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tokobus/data/timetable_dataset.dart';
import 'package:tokobus/services/code.dart';
import 'package:tokobus/services/timetable_api.dart';

import 'timetable_fixture.dart';

void main() {
  test('オンライン取得で時刻表を読み込む', () async {
    final client = MockClient((request) async {
      expect(request.url, Uri.parse(timetableDataUrl));
      return mockDataResponse(request);
    });
    addTearDown(client.close);
    final dataset = await fetchTimetableData(client: client);
    expect(dataset.timetables, isNotEmpty);
  });

  test('HTTPエラーや無効なJSONは失敗として扱う', () async {
    final unavailable = MockClient((_) async => http.Response('', 503));
    final invalid = MockClient((_) async => http.Response('{}', 200));
    addTearDown(unavailable.close);
    addTearDown(invalid.close);
    await expectLater(fetchTimetableData(client: unavailable), throwsFormatException);
    await expectLater(fetchTimetableData(client: invalid), throwsFormatException);
  });

  final generated = File('build/data/timetable.json');
  test('管理用データから生成されたJSONを読み込み、すべての適用期間の時刻表を選択できる', () async {
    final client = MockClient((_) async => http.Response.bytes(await generated.readAsBytes(), 200));
    addTearDown(client.close);
    final dataset = await fetchTimetableData(client: client);
    expect(dataset.periods, isNotEmpty);
    expect(dataset.timetables, isNotEmpty);
    for (final period in dataset.periods) {
      final view = code(dataset, now: period.startDate);
      expect(view['routeStatuses'], hasLength(BusRoute.values.length));
    }
  }, skip: generated.existsSync() ? false : 'Generate data using scripts/build_timetable_data.py first.');
}
