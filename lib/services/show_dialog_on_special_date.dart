import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showDialogOnSpecialDate({required BuildContext context, required timetable}) async {
  DateTime currentDate = DateTime.now();
  String url = timetable['url']['default_pdf'];
  if (timetable['url']['special_pdf'].containsKey(DateTime(currentDate.year, currentDate.month, currentDate.day))) {
    url = timetable['url']['special_pdf'][DateTime(currentDate.year, currentDate.month, currentDate.day)];
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('本日は特別ダイヤです'),
          content: const Text('対象路線の時刻表は大学公式PDFで確認してください。'),
          actions: [
            TextButton(
              child: Text(
                '閉じる',
                style: TextStyle(color: Theme.of(context).colorScheme.onSecondary),
              ),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              onPressed: () async {
                final navigator = Navigator.of(context);
                final uri = Uri.parse(url);
                if (!await launchUrl(uri)) {
                  throw Exception('Could not launch $url');
                }
                if (navigator.canPop()) {
                  navigator.pop();
                }
              },
              child: Text(
                '開く',
                style: TextStyle(color: Theme.of(context).colorScheme.onSecondary),
              ),
            ),
          ],
        );
      },
    );
  }
}
