# iOS screenshots

[Capture iOS Screenshots](../../workflows/capture_screenshots.yml) を Actions から手動で実行する。
撮影用のワークフローやスクリプトの変更時にも実行する。
通常のアプリ変更・タグ作成では自動実行しない。

## 撮影対象

- iPhone 18 Pro
- iPhone 18 Pro Max
- iPad Pro 13-inch (M5)
- iPhone Duo（外側・内側）

各画面について縦・横 × ライト・ダークの4枚、計20枚を撮影する。
全ジョブ成功後、統合アーティファクト `ios-screenshots` に以下の構成で保存する。

```
iphone-18-pro/
iphone-18-pro-max/
ipad-pro-13-inch-m5/
iphone-duo/outer/
iphone-duo/inner/
```

各フォルダには `portrait-light.png`、`portrait-dark.png`、
`landscape-light.png`、`landscape-dark.png` が入る。
途中で失敗した場合も撮影済みの画像と診断ログを確認できる。
失敗したジョブだけを再実行できるよう、機種ごとのアーティファクトは統合後も保持する。

## 実装

- `prepare-simulator.sh`：指定ランタイム・機種の Simulator を選択または作成する。
- `screenshot_main.dart`：撮影用エントリーポイント。初回案内と本番の縦向き制限を回避し、システムのテーマ設定に従う。
- `capture.sh` / `run-with-timeout.py`：アプリ起動・姿勢変更・撮影を実行し、各 Simulator 操作のタイムアウトと再試行を管理する。
- `prepare-xctest.sh` / `configure-xctest.rb` / `ScreenshotUITests.swift`：通常機種の横向き撮影用 XCTest を一時的に構成する。
- `duo-pose.m` / `duo-pose-entitlements.plist`：Duo の開閉・回転を制御する Simulator 専用ヘルパー。
- `check-duo-image.swift` / `verify-screenshots.swift`：画面の向き、寸法、黒画面、ライト・ダークの差、枚数を検証する。

撮影用の Dart エントリーポイント、XCTest ターゲット、Scheme はランナー上でのみ生成・変更し、本番アプリには含めない。

## Xcode / iOS の更新

ワークフローに Xcode と iOS のバージョンを固定している。
iPhone Duo は同じ iOS バージョンでも専用のランタイム識別子を使用する。
Duo の姿勢制御は Simulator の非公開 HID API に依存するため、
Xcode / iOS 更新時は外側・内側の解像度と回転を再検証する。
実装の参照先：[Appium #81](https://github.com/appium/appium-ios/pull/81)、
[Appium #156](https://github.com/appium/appium-ios/pull/156)。
