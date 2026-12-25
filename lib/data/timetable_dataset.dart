enum BusRoute {
  stationCampus('station-campus', 'stationCampus', '小手指駅 → キャンパス', '乗車場所', true),
  campusStation('campus-station', 'campusStation', 'キャンパス → 小手指駅', '降車場所', true),
  campusFrc('campus-frc', 'campusFRC', 'キャンパス → FRC', '乗車場所', false),
  frcCampus('frc-campus', 'frcCampus', 'FRC → キャンパス', '降車場所', false);

  const BusRoute(this.id, this.viewName, this.title, this.stopHeader, this.isStationRoute);
  final String id;
  final String viewName;
  final String title;
  final String stopHeader;
  final bool isStationRoute;
  String get attributeHeader => isStationRoute ? '車椅子' : '接続';

  static BusRoute fromId(String id) => values.firstWhere((route) => route.id == id, orElse: () => throw FormatException('Unknown route: $id'));
}

enum ServiceStatus {
  scheduled,
  noService,
  pdfOnly,
  unregistered;

  String get message => switch (this) {
        scheduled => '',
        noService => '運休',
        pdfOnly => '公式PDFで確認',
        unregistered => '時刻表未登録',
      };
}

String dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime parseCalendarDate(String value) {
  final date = DateTime.tryParse(value);
  if (date == null || dateKey(date) != value) throw FormatException('Invalid calendar date: $value');
  return date;
}

Map<String, dynamic> _object(Object? value, String name) {
  if (value is! Map<String, dynamic>) throw FormatException('Expected object: $name');
  return value;
}

List<dynamic> _list(Object? value, String name) {
  if (value is! List) throw FormatException('Expected list: $name');
  return value;
}

String _string(Object? value, String name) {
  if (value is! String || value.isEmpty) throw FormatException('Expected string: $name');
  return value;
}

String _httpsUrl(Object? value, String name) {
  final text = _string(value, name);
  final url = Uri.tryParse(text);
  if (url == null || url.scheme != 'https' || url.host.isEmpty) throw FormatException('Expected HTTPS URL: $name');
  return text;
}

Set<String> _dates(Object? value, String name) {
  return _list(value, name).map((date) {
    final text = _string(date, name);
    parseCalendarDate(text);
    return text;
  }).toSet();
}

class BusDeparture {
  const BusDeparture({required this.departureTime, required this.minutes, required this.stopId, required this.attribute, required this.sourceIndex});

  final String departureTime;
  final int minutes;
  final String stopId;
  final bool attribute;
  final int sourceIndex;

  String get stopLabel => switch (stopId) {
        'kotesashi-north' => '北口',
        'kotesashi-south' => '南口',
        'campus-main-gate' => '正門',
        'campus-south-gate' => '南門',
        _ => throw FormatException('Unknown stop: $stopId'),
      };

  factory BusDeparture.fromJson(Map<String, dynamic> json, BusRoute route, int sourceIndex) {
    final time = _string(json['departureTime'], 'departureTime');
    if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) throw FormatException('Invalid departure time: $time');
    final stop = _string(json['stopId'], 'stopId');
    final allowedStops = route.isStationRoute ? const ['kotesashi-north', 'kotesashi-south'] : const ['campus-main-gate', 'campus-south-gate'];
    final attribute = json[route.isStationRoute ? 'wheelchairAccessible' : 'hasConnection'];
    if (!allowedStops.contains(stop) || attribute is! bool) throw FormatException('Invalid departure for ${route.id}');
    return BusDeparture(departureTime: time, minutes: int.parse(time.substring(0, 2)) * 60 + int.parse(time.substring(3)), stopId: stop, attribute: attribute, sourceIndex: sourceIndex);
  }
}

class BusTimetable {
  const BusTimetable({required this.id, required this.route, required this.pattern, required this.departures});

  final String id;
  final BusRoute route;
  final String pattern;
  final List<BusDeparture> departures;

  factory BusTimetable.fromJson(String id, Map<String, dynamic> json) {
    final route = BusRoute.fromId(_string(json['routeId'], 'routeId'));
    final pattern = _string(json['patternId'], 'patternId');
    if (!const ['weekday', 'saturday', 'sunday-holiday', 'special'].contains(pattern)) throw FormatException('Invalid pattern: $pattern');
    final source = _list(json['departures'], 'departures');
    final departures = [
      for (var i = 0; i < source.length; i++) BusDeparture.fromJson(_object(source[i], 'departure'), route, i),
    ]..sort((a, b) {
        final difference = a.minutes.compareTo(b.minutes);
        return difference == 0 ? a.sourceIndex.compareTo(b.sourceIndex) : difference;
      });
    return BusTimetable(id: id, route: route, pattern: pattern, departures: List.unmodifiable(departures));
  }
}

class TimetablePeriod {
  const TimetablePeriod({required this.id, required this.label, required this.startDate, required this.endDate, required this.pdfUrl, required this.patternLabels});

  final String id;
  final String label;
  final DateTime startDate;
  final DateTime? endDate;
  final String pdfUrl;
  final Map<String, String> patternLabels;

  factory TimetablePeriod.fromJson(String id, Map<String, dynamic> json) {
    final start = parseCalendarDate(_string(json['startDate'], 'startDate'));
    final end = json['endDate'] == null ? null : parseCalendarDate(_string(json['endDate'], 'endDate'));
    if (end != null && end.isBefore(start)) throw FormatException('Invalid period: $id');
    final labels = _object(json['patternLabels'], 'patternLabels').map((key, value) => MapEntry(key, _string(value, 'pattern label')));
    for (final pattern in const ['weekday', 'saturday', 'sunday-holiday']) {
      if (!labels.containsKey(pattern)) throw FormatException('Missing pattern label: $pattern');
    }
    return TimetablePeriod(id: id, label: _string(json['label'], 'label'), startDate: start, endDate: end, pdfUrl: _httpsUrl(json['pdfUrl'], 'pdfUrl'), patternLabels: Map.unmodifiable(labels));
  }
}

class SpecialRouteRule {
  const SpecialRouteRule({required this.status, required this.pdfUrl, this.timetableId});
  final ServiceStatus status;
  final String pdfUrl;
  final String? timetableId;
}

class TimetableDataset {
  const TimetableDataset._({required this.periods, required this.timetables, required this.publicHolidaysWithClasses, required this.universityHolidays, required this.noServiceDates, required this.specialSchedules});

  final List<TimetablePeriod> periods;
  final Map<String, BusTimetable> timetables;
  final Set<String> publicHolidaysWithClasses;
  final Set<String> universityHolidays;
  final Set<String> noServiceDates;
  final Map<String, Map<BusRoute, SpecialRouteRule>> specialSchedules;

  factory TimetableDataset.fromJson(Map<String, dynamic> json) {
    if (json['schemaVersion'] != 1) throw const FormatException('Unsupported timetable schema');
    final calendar = _object(json['calendar'], 'calendar');
    final periods = _object(calendar['periods'], 'periods').entries.map((entry) => TimetablePeriod.fromJson(entry.key, _object(entry.value, 'period'))).toList()..sort((a, b) => b.startDate.compareTo(a.startDate));
    final timetables = _object(json['timetables'], 'timetables').map((id, value) => MapEntry(id, BusTimetable.fromJson(id, _object(value, 'timetable'))));
    for (final period in periods) {
      for (final route in BusRoute.values) {
        for (final pattern in const ['weekday', 'saturday', 'sunday-holiday', 'special']) {
          final table = timetables['${period.id}/${route.id}/$pattern'];
          if (table != null && (table.route != route || table.pattern != pattern)) throw FormatException('Invalid timetable reference: ${table.id}');
        }
      }
    }
    final overrides = _object(calendar['overrides'], 'overrides');
    final specialSchedules = <String, Map<BusRoute, SpecialRouteRule>>{};
    for (final item in _list(overrides['specialSchedules'], 'specialSchedules')) {
      final entry = _object(item, 'specialSchedule');
      final days = _dates(entry['dates'], 'special dates');
      final pdfUrl = _httpsUrl(entry['pdfUrl'], 'special PDF');
      for (final routeEntry in _object(entry['routes'], 'special routes').entries) {
        final route = BusRoute.fromId(routeEntry.key);
        final rule = _object(routeEntry.value, 'special route');
        final status = ServiceStatus.values.firstWhere((status) => status.name == rule['status'], orElse: () => throw const FormatException('Invalid special status'));
        final timetableId = status == ServiceStatus.scheduled ? _string(rule['timetableId'], 'timetableId') : null;
        if (timetableId != null) {
          final table = timetables[timetableId];
          if (table == null || table.route != route || table.departures.isEmpty) throw FormatException('Invalid special timetable: $timetableId');
        }
        for (final day in days) {
          final rules = specialSchedules.putIfAbsent(day, () => {});
          if (rules.containsKey(route)) throw FormatException('Conflicting special schedules: $day/${route.id}');
          rules[route] = SpecialRouteRule(status: status, pdfUrl: pdfUrl, timetableId: timetableId);
        }
      }
    }
    return TimetableDataset._(
      periods: List.unmodifiable(periods),
      timetables: Map.unmodifiable(timetables),
      publicHolidaysWithClasses: Set.unmodifiable(_dates(overrides['publicHolidaysWithClasses'], 'publicHolidaysWithClasses')),
      universityHolidays: Set.unmodifiable(_dates(overrides['universityHolidays'], 'universityHolidays')),
      noServiceDates: Set.unmodifiable(_dates(overrides['noServiceDates'], 'noServiceDates')),
      specialSchedules: Map.unmodifiable(specialSchedules.map((day, rules) => MapEntry(day, Map<BusRoute, SpecialRouteRule>.unmodifiable(rules)))),
    );
  }

  TimetablePeriod? periodFor(DateTime now) {
    final date = DateTime(now.year, now.month, now.day);
    for (final period in periods) {
      if (!date.isBefore(period.startDate) && (period.endDate == null || !date.isAfter(period.endDate!))) return period;
    }
    return null;
  }
}
