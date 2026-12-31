# iOS screenshots

[Capture iOS Screenshots](../../workflows/capture_screenshots.yml) を Actions から手動で実行する。撮影用ワークフローやスクリプトの変更時にも自動実行する。通常のアプリ変更・タグ作成では実行しない。

## 撮影対象

- iPhone 18 Pro
- iPhone 18 Pro Max
- iPad Pro 13-inch (M5)
- iPhone Duo（外側・内側）

各画面について縦・横 × ライト・ダークの4枚、合計20枚を撮影する。各機種の撮影ジョブが成功すると `ios-screenshots` に統合する。

```
iphone-18-pro/
iphone-18-pro-max/
ipad-pro-13-inch-m5/
iphone-duo/outer/
iphone-duo/inner/
```

各フォルダには `portrait-light.png`、`portrait-dark.png`、`landscape-light.png`、`landscape-dark.png` が入る。途中で失敗した場合も取得済み画像と診断ログを保存する。失敗した機種だけ再実行できるよう、個別のアーティファクトも保持する。

## 実装

- `prepare-simulator.sh`：指定バージョンの対応ランタイムと機種を選択・準備する。
- `screenshot_main.dart`：撮影専用エントリーポイント。本番の向き制限と初回案内を回避し、システムのテーマ設定に従う。
- `capture.sh` / `run-with-timeout.py`：テストセッション、撮影、タイムアウトと再試行を管理する。
- `prepare-xctest.sh` / `configure-xctest.rb` / `ScreenshotUITests.swift`：ランナー上で一時的なUIテストを構成し、公開のXCUIAutomation APIでアプリ起動・回転・Duoの開閉を制御する。
- `verify-screenshots.swift`：撮影中および撮影後に解像度・向き・黒画面・ライトとダークの差を検証する。

撮影とテーマ変更はXcode標準の `simctl` を使用する。Duoは撮影対象のディスプレイを明示し、画像の実寸で確認する。非公開APIや専用権限は使用しない。

撮影用エントリーポイント・XCTestターゲット・Schemeはランナー上でのみ生成・変更し、本番アプリには含めない。

## Xcode / iOS の更新

Xcode 27.3以降の公開API `XCUIHinge` を使用する。バージョンはワークフローで固定し、必要なランタイムが未インストールの場合は取得する。XcodeまたはiOSを更新するときは、全20枚の画像と回転・開閉・明暗の検証結果を確認する。

参考：[XCUIHinge](https://developer.apple.com/documentation/xcuiautomation/xcuihinge)・[Xcode 27.3 リリースノート](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes)。
