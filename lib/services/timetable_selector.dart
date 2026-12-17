// 開始日が新しい順に、現在時刻が適用期間内の時刻表を選ぶ。
Map? selectTimetable(List<Map> timetables, DateTime now) {
  final candidates = [...timetables]..sort((a, b) => (b['startDate'] as DateTime).compareTo(a['startDate'] as DateTime));
  for (final timetable in candidates) {
    final startDate = timetable['startDate'] as DateTime;
    final endDate = timetable['endDate'] as DateTime?;
    // 終了日を指定しない既存のダイヤでは、従来の開始日時の判定を維持する。
    if (endDate == null ? now.isAfter(startDate) : !now.isBefore(startDate) && now.isBefore(endDate)) {
      return timetable;
    }
  }
  return null;
}
