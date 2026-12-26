# 時刻表・お知らせデータ

- `timetables/<期間>/<路線>/<曜日>.csv` に定義する。期間は `semester`、`summer`、`winter`、`spring`。
- 路線は `station-campus`、`campus-station`、`campus-frc`、`frc-campus`。通常の曜日は `weekday`、`saturday`、`sunday-holiday`。
- 特別ダイヤは期間内の `special.csv` を複数日から参照できる。特定日専用のCSVは `timetables/special/YYYY-MM-DD/<路線>/special.csv` とする。
- 全CSV共通のヘッダーは `departureTime,stopId,wheelchairAccessible,hasConnection,notes`。
- 駅への乗降場所は `kotesashi-north`、`kotesashi-south`。FRCへの乗降場所は `campus-main-gate`、`campus-south-gate`。
- `wheelchairAccessible` は駅・キャンパス間、`hasConnection` はFRC路線で `true` または `false` を指定する。対象外の列は空欄にする。`notes` は配信しない。
- ヘッダーのみのCSVは運休。通常ダイヤのCSVが欠落している場合は検証エラー。
- `calendar.jsonc` は適用期間（開始・終了日を含む）、出典PDF、曜日の表示名、例外日を定義する。特別日には路線ごとに `scheduled`（時刻表を参照）、`noService`（運休）、`pdfOnly`（公式PDFで確認）、`unregistered`（未登録）を指定する。指定のない路線には通常の判定を適用する。
- `notices.jsonc` は単一のお知らせを管理する。

検証・配信用JSON生成:

```sh
python3 -m unittest discover -s scripts -p 'test_*.py'
python3 scripts/build_timetable_data.py
```

生成先は `build/data/timetable.json` と `build/data/notices.json`。GitHub Actionsで検証後に配信し、生成ファイルはGitで管理しない。

公開先:
- 本番: `data/v1/timetable.json`、`data/notices.json`
- 開発: `data/preview/timetable.json`、`data/preview/notices.json`

配信スキーマと互換性のない変更は新しいスキーマバージョン・配信パスを追加する。

開発版をローカル実行する場合:

```sh
flutter run --dart-define=TIMETABLE_DATA_URL=https://twajp.github.io/tokobus/data/preview/timetable.json --dart-define=NOTICES_DATA_URL=https://twajp.github.io/tokobus/data/preview/notices.json
```

指定しない場合は本番データを使用する。アプリは起動時に時刻表を取得し、取得済みデータは実行中のメモリにのみ保持する。取得に失敗した場合は再試行できる。

開発ブランチのiOSビルドは開発用データとバージョン3.0.0を使用する。TestFlight配布時には未使用のビルド番号を指定する。
