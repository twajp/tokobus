import '../data/timetable_dataset.dart';
import 'timetable_provider.dart';

String formatRemainingTime(Duration duration) {
  final seconds = duration.isNegative ? (-duration.inMilliseconds / 1000).ceil() : duration.inSeconds;
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  final remainder = seconds % 60;
  final prefix = duration.isNegative ? '-' : '';
  return '$prefix${hours > 0 ? '$hours時間' : ''}${hours > 0 || minutes > 0 ? '$minutes分' : ''}$remainder秒';
}

Map<String, dynamic> _viewTable({required BusRoute route, required BusTimetable? timetable, required String label, required DateTime now}) {
  final midnight = DateTime(now.year, now.month, now.day);
  final rows = <List<dynamic>>[];
  for (final departure in timetable?.departures ?? const <BusDeparture>[]) {
    final busTime = midnight.add(Duration(minutes: departure.minutes));
    final remaining = busTime.difference(now);
    rows.add([departure.minutes ~/ 60, departure.minutes % 60, busTime, remaining, departure.departureTime, formatRemainingTime(remaining), departure.stopLabel, departure.attribute ? '○' : '×']);
  }
  final nextIndex = rows.indexWhere((row) => (row[3] as Duration) > Duration.zero);
  return {
    'table': rows,
    'dayOfWeek': label,
    'tableFormat': route.index,
    'nextBusIndex': nextIndex == -1 ? rows.length : nextIndex,
    'status': timetable == null
        ? ServiceStatus.unregistered
        : rows.isEmpty
            ? ServiceStatus.noService
            : ServiceStatus.scheduled,
  };
}

List<List<String>> _compactRows(Map<String, dynamic>? table) {
  final rows = table?['table'] as List<List<dynamic>>? ?? const <List<dynamic>>[];
  final next = table?['nextBusIndex'] as int? ?? 0;
  return [
    for (final index in [next - 1, next, next + 1])
      if (index >= 0 && index < rows.length) rows[index].sublist(4, 8).cast<String>() else ['-', '-', '-', '-'],
  ];
}

// View adapter: the existing timetable widgets keep their layout, while the
// data source and calendar selection use the typed remote dataset.
Map<String, dynamic> code(TimetableDataset dataset, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final day = selectDailyTimetable(dataset, current);
  final period = day.period;
  final fullTables = <String, Map<String, dynamic>>{};
  const viewPatterns = {'weekday': 'Weekdays', 'saturday': 'Saturdays', 'sunday-holiday': 'SundaysHolidays', 'special': 'Special'};
  const fallbackLabels = {'weekday': '平日', 'saturday': '土曜日', 'sunday-holiday': '日曜日/祝日', 'special': '特別'};

  for (final route in BusRoute.values) {
    for (final entry in viewPatterns.entries) {
      final table = dataset.timetables['${period?.id}/${route.id}/${entry.key}'];
      if (entry.key == 'special' && table == null) continue;
      fullTables['${route.viewName}${entry.value}'] = _viewTable(route: route, timetable: table, label: period?.patternLabels[entry.key] ?? fallbackLabels[entry.key]!, now: current);
    }
  }

  final selectedNames = <String>[];
  final compactTables = <List<List<String>>>[];
  final routeStatuses = <ServiceStatus>[];
  final routePdfUrls = <String?>[];
  for (final selected in day.routes) {
    String name = '';
    if (selected.status == ServiceStatus.scheduled && selected.timetable != null) {
      final table = selected.timetable!;
      name = '${selected.route.viewName}${viewPatterns[table.pattern]}';
      // A date-specific special table must not overwrite a reusable table in the drawer.
      if (table.id != '${period?.id}/${selected.route.id}/${table.pattern}') {
        name = 'selectedSpecial${selected.route.index}';
      }
      fullTables[name] = _viewTable(route: selected.route, timetable: table, label: selected.label, now: current);
    }
    selectedNames.add(name);
    compactTables.add(_compactRows(fullTables[name]));
    routeStatuses.add(selected.status);
    routePdfUrls.add(selected.pdfUrl);
  }
  final specialPdf = <DateTime, String>{
    for (final selected in day.routes)
      if (selected.status == ServiceStatus.pdfOnly && selected.pdfUrl != null) DateTime(current.year, current.month, current.day): selected.pdfUrl!,
  };
  const universityUrl = 'https://www.waseda.jp/fhum/hum/facility/bus-parking/';
  return {
    'dataset': dataset,
    'fullTables': fullTables,
    'compactTables': compactTables,
    'routeStatuses': routeStatuses,
    'routePdfUrls': routePdfUrls,
    'tableInfo': {
      for (final route in BusRoute.values) route.index: {'title': route.title, 'string0': '発車時刻', 'string1': '残り時間', 'string2': route.stopHeader, 'string3': route.attributeHeader},
      'tableVer': period?.label ?? '未登録',
      'dayOfWeek': day.label,
      'selectedTableNames': selectedNames,
    },
    'url': {'waseda_bus_page': universityUrl, 'default_pdf': specialPdf.isNotEmpty ? specialPdf.values.first : period?.pdfUrl ?? universityUrl, 'special_pdf': specialPdf},
  };
}
