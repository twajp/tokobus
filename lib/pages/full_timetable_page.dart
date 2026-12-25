import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/timetable_dataset.dart';
import '../services/code.dart';

class FullTimetablePage extends StatefulWidget {
  final Map timetable;
  final double deviceHeight;
  final double deviceWidth;
  final String tableName;
  final int? currentRouteIndex;

  const FullTimetablePage({super.key, required this.timetable, required this.deviceHeight, required this.deviceWidth, required this.tableName, this.currentRouteIndex});

  @override
  State<FullTimetablePage> createState() => _FullTimetablePageState();
}

class _FullTimetablePageState extends State<FullTimetablePage> {
  // 状態を管理する変数
  late Map timetable;
  late double deviceHeight;
  late double deviceWidth;
  late String tableName;

  final _key = GlobalKey();
  double scrollViewHeight = 0;

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 受け取ったデータを状態を管理する変数に格納
    timetable = widget.timetable;
    deviceHeight = widget.deviceHeight;
    deviceWidth = widget.deviceWidth;
    tableName = widget.tableName;
    final dataset = widget.timetable['dataset'] as TimetableDataset;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        timetable = code(dataset);
        final routeIndex = widget.currentRouteIndex;
        if (routeIndex != null) tableName = timetable['tableInfo']['selectedTableNames'][routeIndex] as String;
      });
    });

    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => scrollViewHeight = _key.currentContext?.size?.height ?? 0);
    });
  }

  double setInitialScrollOffset({required Key key, required int nextBusIndex}) {
    double initialScrollOffset = 0;
    final numberOfBuses = timetable['fullTables'][tableName]['table'].length;
    final rowHeight = deviceHeight * 0.05;
    if ((nextBusIndex - 1) * deviceHeight * 0.05 < 0) {
      //　始発前
      initialScrollOffset = 0;
      // print('1 $initialScrollOffset');
    } else if ((numberOfBuses - nextBusIndex) * rowHeight + 50 > scrollViewHeight) {
      initialScrollOffset = (nextBusIndex - 1) * rowHeight;
      // print('2 $initialScrollOffset');
    } else {
      // last - nextBusIndex > key
      initialScrollOffset = numberOfBuses * rowHeight - scrollViewHeight;
      // print('3 $initialScrollOffset');
    }
    return initialScrollOffset < 0 ? 0 : initialScrollOffset;
  }

  @override
  Widget build(BuildContext context) {
    final table = timetable['fullTables'][tableName] as Map?;
    final routeIndex = widget.currentRouteIndex;
    final status = routeIndex == null ? (table?['status'] as ServiceStatus? ?? ServiceStatus.unregistered) : timetable['routeStatuses'][routeIndex] as ServiceStatus;
    if (table == null || status != ServiceStatus.scheduled) {
      final titleIndex = routeIndex ?? table?['tableFormat'] as int?;
      final title = titleIndex == null ? '時刻表' : timetable['tableInfo'][titleIndex]['title'] as String;
      final pdfUrl = routeIndex == null ? null : timetable['routePdfUrls'][routeIndex] as String?;
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: status == ServiceStatus.pdfOnly && pdfUrl != null
              ? TextButton(
                  onPressed: () async {
                    if (await launchUrl(Uri.parse(pdfUrl))) return;
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('公式PDFを開けませんでした。')));
                  },
                  child: Text(status.message),
                )
              : Text(status.message),
        ),
      );
    }
    final int tableFormat = table['tableFormat'];
    return Dismissible(
      direction: DismissDirection.down,
      key: const Key('key'),
      onDismissed: (_) => Navigator.of(context).pop(),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            timetable['tableInfo'][tableFormat]['title'],
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
        body: SafeArea(
          child: Container(
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      alignment: AlignmentDirectional.center,
                      height: deviceHeight * 0.05,
                      width: deviceWidth * 0.2,
                      child: Text(
                        timetable['tableInfo'][tableFormat]['string0'],
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    Container(
                      alignment: AlignmentDirectional.center,
                      height: deviceHeight * 0.05,
                      width: deviceWidth * 0.4,
                      child: Text(
                        timetable['tableInfo'][tableFormat]['string1'],
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    Container(
                      alignment: AlignmentDirectional.center,
                      height: deviceHeight * 0.05,
                      width: deviceWidth * 0.2,
                      child: Text(
                        timetable['tableInfo'][tableFormat]['string2'],
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    Container(
                      alignment: AlignmentDirectional.center,
                      height: deviceHeight * 0.05,
                      width: deviceWidth * 0.16,
                      child: Text(
                        timetable['tableInfo'][tableFormat]['string3'],
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: _key,
                    controller: ScrollController(initialScrollOffset: setInitialScrollOffset(key: _key, nextBusIndex: timetable['fullTables'][tableName]['nextBusIndex'])),
                    child: Column(
                      children: [
                        for (int i = 0; i < timetable['fullTables'][tableName]['table'].length; i++) ...{
                          if (i == timetable['fullTables'][tableName]['nextBusIndex']) ...{
                            OneRow(timetable: timetable, deviceHeight: deviceHeight, deviceWidth: deviceWidth, textStyle: Theme.of(context).textTheme.bodyLarge, backgroundColor: Theme.of(context).colorScheme.primary, tableName: tableName, rowIndex: i),
                          } else if (i < timetable['fullTables'][tableName]['nextBusIndex']) ...{
                            OneRow(timetable: timetable, deviceHeight: deviceHeight, deviceWidth: deviceWidth, textStyle: Theme.of(context).primaryTextTheme.bodyLarge, backgroundColor: Theme.of(context).colorScheme.surface, tableName: tableName, rowIndex: i),
                          } else ...{
                            OneRow(timetable: timetable, deviceHeight: deviceHeight, deviceWidth: deviceWidth, textStyle: Theme.of(context).textTheme.bodyLarge, backgroundColor: Theme.of(context).colorScheme.surface, tableName: tableName, rowIndex: i)
                          },
                        },
                        Container(
                          alignment: Alignment.center,
                          height: 50,
                          child: Text(
                            '${timetable['fullTables'][tableName]['dayOfWeek']}ダイヤ   時刻表Ver: ${timetable['tableInfo']['tableVer']}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).primaryTextTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class OneRow extends StatelessWidget {
  final Map timetable;
  final double deviceHeight;
  final double deviceWidth;
  final TextStyle? textStyle;
  final Color backgroundColor;
  final String tableName;
  final int rowIndex;

  const OneRow({super.key, required this.timetable, required this.deviceHeight, required this.deviceWidth, required this.textStyle, required this.backgroundColor, required this.tableName, required this.rowIndex});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          alignment: AlignmentDirectional.center,
          height: deviceHeight * 0.05,
          width: deviceWidth * 0.2,
          color: backgroundColor,
          child: Text(
            timetable['fullTables'][tableName]['table'][rowIndex][4],
            style: textStyle,
            softWrap: false,
          ),
        ),
        Container(
          alignment: AlignmentDirectional.center,
          height: deviceHeight * 0.05,
          width: deviceWidth * 0.4,
          color: backgroundColor,
          child: Text(
            timetable['fullTables'][tableName]['table'][rowIndex][5],
            style: textStyle,
            softWrap: false,
          ),
        ),
        Container(
          alignment: AlignmentDirectional.center,
          height: deviceHeight * 0.05,
          width: deviceWidth * 0.2,
          color: backgroundColor,
          child: Text(
            timetable['fullTables'][tableName]['table'][rowIndex][6],
            style: textStyle,
            softWrap: false,
          ),
        ),
        Container(
          alignment: AlignmentDirectional.center,
          height: deviceHeight * 0.05,
          width: deviceWidth * 0.16,
          color: backgroundColor,
          child: Text(
            timetable['fullTables'][tableName]['table'][rowIndex][7],
            style: textStyle,
            softWrap: false,
          ),
        ),
      ],
    );
  }
}
