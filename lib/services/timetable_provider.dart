import 'package:nholiday_jp/nholiday_jp.dart';

import '../data/timetable_dataset.dart';

class RouteSchedule {
  const RouteSchedule({required this.route, required this.status, required this.label, this.timetable, this.pdfUrl});
  final BusRoute route;
  final ServiceStatus status;
  final String label;
  final BusTimetable? timetable;
  final String? pdfUrl;
}

class DailyTimetable {
  const DailyTimetable({required this.period, required this.label, required this.pattern, required this.routes});
  final TimetablePeriod? period;
  final String label;
  final String pattern;
  final List<RouteSchedule> routes;
}

DailyTimetable selectDailyTimetable(TimetableDataset dataset, DateTime date) {
  final period = dataset.periodFor(date);
  final key = dateKey(date);
  final holiday = NHolidayJp.getByYear(date.year).any((item) => item.month == date.month && item.date == date.day);
  final isUniversityHoliday = dataset.universityHolidays.contains(key);
  final isClassHoliday = dataset.publicHolidaysWithClasses.contains(key);
  final noService = dataset.noServiceDates.contains(key);
  final rules = dataset.specialSchedules[key] ?? {};
  final String pattern;
  if (isUniversityHoliday || date.weekday == DateTime.sunday || (holiday && !isClassHoliday)) {
    pattern = 'sunday-holiday';
  } else if (date.weekday == DateTime.saturday) {
    pattern = 'saturday';
  } else {
    pattern = 'weekday';
  }
  final normalLabel = period?.patternLabels[pattern] ?? '時刻表未登録';
  final routes = BusRoute.values.map((route) {
    if (noService) return RouteSchedule(route: route, status: ServiceStatus.noService, label: 'バス運休日');
    final rule = rules[route];
    if (rule != null) {
      final table = dataset.timetables[rule.timetableId];
      final label = (table != null && table.id.startsWith('${period?.id}/')) ? period?.patternLabels[table.pattern] ?? '特別' : '特別';
      return RouteSchedule(route: route, status: rule.status, label: label, timetable: table, pdfUrl: rule.pdfUrl);
    }
    final table = dataset.timetables['${period?.id}/${route.id}/$pattern'];
    final status = table == null
        ? ServiceStatus.unregistered
        : table.departures.isEmpty
            ? ServiceStatus.noService
            : ServiceStatus.scheduled;
    return RouteSchedule(route: route, status: status, label: normalLabel, timetable: table, pdfUrl: period?.pdfUrl);
  }).toList(growable: false);

  final String label;
  if (noService) {
    label = 'バス運休日';
  } else if (rules.values.any((rule) => rule.status == ServiceStatus.pdfOnly)) {
    label = '特別ダイヤ';
  } else if (rules.isNotEmpty) {
    final scheduled = routes.where((route) => rules.containsKey(route.route) && route.status == ServiceStatus.scheduled);
    label = scheduled.isNotEmpty ? '${scheduled.first.label}ダイヤ' : '特別ダイヤ';
  } else {
    label = period == null ? '時刻表未登録' : '$normalLabelダイヤ';
  }
  return DailyTimetable(period: period, label: label, pattern: pattern, routes: routes);
}
