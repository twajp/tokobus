# XCUIAutomation 撮影検証

この実験ブランチは、Xcode 27.3 / iOS 27.3 の公開 API で iPhone Duo の8パターン（外側・内側 × 縦・横 × ライト・ダーク）を撮影できるか検証する。従来の20枚撮影ワークフローは `experiment/iphone-duo-screenshots` に保持している。

- 開閉：`XCUIDevice.shared.hinge.angle`
- 回転：`XCUIDevice.shared.orientation`
- テーマ・画面撮影：Xcode 標準の `simctl ui appearance` / `simctl io screenshot --display`

最初の検証では iOS 27.3 ランタイム、XCTest のビルド、ヒンジ API、外側の縦・ライト画像の撮影に成功した。一方、`XCUIScreen.screens` は非アクティブなディスプレイを含み、その `screenshot()` を呼ぶとテストが中断した。このため XCTest は公開 API による姿勢制御に限定し、ホストでアクティブなディスプレイを明示して撮影する。非公開 HID API は呼び出さない。

撮影結果は `ios-screenshots-xcui-duo` に `iphone-duo/outer/` と `iphone-duo/inner/` の構成で保存する。各フォルダには `portrait-light.png`、`portrait-dark.png`、`landscape-light.png`、`landscape-dark.png` が入る。途中の画像と診断ログも取得できる。

既存の撮影用 Dart エントリーポイント、生成用 XCTest ターゲット、画像検証処理を再利用する。従来の非公開 API ヘルパーは実験ブランチに残っているがこのワークフローでは実行しない。本番アプリは変更しない。

全8パターンを確認できたら、通常機種にも適用し、不要になった処理を整理する。

参考：[Xcode 27.3 リリースノート](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes)・[XCUIHinge](https://developer.apple.com/documentation/xcuiautomation/xcuihinge)。
