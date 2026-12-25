import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tokobus/data/timetable_dataset.dart';

const fixturePdf = 'https://example.com/timetable.pdf';

Map<String, dynamic> timetableFixture() {
  final tables = <String, dynamic>{};
  for (final period in ['semester', 'winter']) {
    for (final route in BusRoute.values) {
      for (final pattern in ['weekday', 'saturday', 'sunday-holiday']) {
        tables['$period/${route.id}/$pattern'] = {
          'routeId': route.id,
          'patternId': pattern,
          'departures': [
            if (route.isStationRoute || (pattern != 'sunday-holiday' && !(period == 'winter' && pattern == 'saturday')))
              {
                'departureTime': '08:00',
                'stopId': route.isStationRoute ? 'kotesashi-north' : 'campus-main-gate',
                if (route.isStationRoute) 'wheelchairAccessible': true else 'hasConnection': false,
              },
          ],
        };
      }
    }
  }
  tables['special/2027-01-30/station-campus/special'] = {
    'routeId': 'station-campus',
    'patternId': 'special',
    'departures': [
      {'departureTime': '10:00', 'stopId': 'kotesashi-south', 'wheelchairAccessible': false},
    ],
  };
  return {
    'schemaVersion': 1,
    'calendar': {
      'periods': {
        'semester': {
          'label': '学期中',
          'startDate': '2000-01-01',
          'pdfUrl': fixturePdf,
          'patternLabels': {'weekday': '平日', 'saturday': '土曜日', 'sunday-holiday': '日曜日/祝日'},
        },
        'winter': {
          'label': '冬季休業',
          'startDate': '2026-12-22',
          'endDate': '2027-01-05',
          'pdfUrl': fixturePdf,
          'patternLabels': {'weekday': '平日', 'saturday': '土曜日', 'sunday-holiday': '日曜日/祝日'},
        },
      },
      'overrides': {
        'publicHolidaysWithClasses': ['2026-11-03'],
        'universityHolidays': ['2026-12-25'],
        'noServiceDates': ['2027-01-01'],
        'specialSchedules': [
          {
            'dates': ['2027-01-30', '2027-01-01'],
            'pdfUrl': fixturePdf,
            'routes': {
              'station-campus': {'status': 'scheduled', 'timetableId': 'special/2027-01-30/station-campus/special'},
              'campus-station': {'status': 'pdfOnly'},
            },
          },
        ],
      },
    },
    'timetables': tables,
  };
}

http.Response mockDataResponse(http.Request request) {
  final data = request.url.path.endsWith('/timetable.json')
      ? timetableFixture()
      : {'id': 0, 'flag': false, 'title': '', 'content': '', 'url': ''};
  return http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});
}
