import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/timetable_dataset.dart';

const timetableDataUrl = String.fromEnvironment('TIMETABLE_DATA_URL', defaultValue: 'https://twajp.github.io/tokobus/data/v1/timetable.json');
const noticesDataUrl = String.fromEnvironment('NOTICES_DATA_URL', defaultValue: 'https://twajp.github.io/tokobus/data/notices.json');
const dataRequestTimeout = Duration(seconds: 10);

Future<TimetableDataset> fetchTimetableData({http.Client? client}) async {
  final url = Uri.parse(timetableDataUrl);
  final response = await (client?.get(url) ?? http.get(url)).timeout(dataRequestTimeout);
  if (response.statusCode != 200) throw FormatException('Failed to load timetable: ${response.statusCode}');
  final decoded = jsonDecode(utf8.decode(response.bodyBytes));
  if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid timetable JSON');
  return TimetableDataset.fromJson(decoded);
}
