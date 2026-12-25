import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tokobus/main.dart';
import 'package:tokobus/services/theme_provider.dart';

import 'timetable_fixture.dart';

void main() {
  setUp(() async {
    // SharedPreferencesのモック設定
    SharedPreferences.setMockInitialValues({
      'lastShownBuild': 9999, // イントロ画面をスキップするために大きな値を設定
    });
    // PackageInfoのモック設定
    PackageInfo.setMockInitialValues(
      appName: 'TokoBus',
      packageName: 'jp.twa.tokobus',
      version: '1.0.0',
      buildNumber: '9999',
      buildSignature: '',
    );
  });

  testWidgets('App smoke test', (WidgetTester tester) async {
    // ネットワークリクエストのモック化
    final mockClient = MockClient((request) async => mockDataResponse(request));
    addTearDown(mockClient.close);

    // アプリをビルドしてフレームをトリガーする
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
        child: MyApp(httpClient: mockClient),
      ),
    );

    // 非同期の初期化処理（SharedPreferencesなど）を待つ
    await tester.pump();
    // タイマーや非同期処理が進むのを待つ
    await tester.pump(const Duration(milliseconds: 500));

    // 「時刻表Ver:」というテキストが含まれるウィジェットが存在することを確認
    expect(find.textContaining('時刻表Ver:'), findsOneWidget);

    // AppBarのメニューボタン（Icons.more_vert）が存在することを確認
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('時刻表取得失敗時に再試行でき、取得成功後は毎秒再通信しない', (tester) async {
    int requests = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/timetable.json')) {
        requests++;
        if (requests == 1) return http.Response('', 503);
      }
      return mockDataResponse(request);
    });
    addTearDown(client.close);
    await tester.pumpWidget(ChangeNotifierProvider(create: (_) => ThemeProvider(), child: MyApp(httpClient: client)));
    await tester.pumpAndSettle();
    expect(find.text('時刻表を取得できませんでした。'), findsOneWidget);
    expect(find.text('再試行'), findsOneWidget);
    await tester.tap(find.text('再試行'));
    await tester.pumpAndSettle();
    expect(find.textContaining('時刻表Ver:'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(requests, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
