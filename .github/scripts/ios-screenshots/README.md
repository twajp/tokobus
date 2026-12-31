# XCUIAutomation 撮影検証

この実験ブランチは、Xcode 27.3 / iOS 27.3 の公開 API で iPhone Duo の8パターン（外側・内側 × 縦・横 × ライト・ダーク）を撮影できるか検証する。従来の20枚撮影ワークフローは `experiment/iphone-duo-screenshots` に保持している。

- 開閉：`XCUIDevice.shared.hinge.angle`
- 回転：`XCUIDevice.shared.orientation`
- テーマ：`XCUIDevice.shared.appearance`
- 撮影：`XCUIScreen.screens` / `screenshot()`

実験では非公開 HID API を一切呼び出さない。iOS 27.3 の対応ランタイムがなければダウンロードを試み、利用できない場合は失敗として記録する。

撮影結果は `ios-screenshots-xcui-duo` に `iphone-duo/outer/` と `iphone-duo/inner/` の構成で保存する。各フォルダには `portrait-light.png`、`portrait-dark.png`、`landscape-light.png`、`landscape-dark.png` が入る。途中の画像と診断ログも取得できる。

既存の撮影用 Dart エントリーポイント、生成用 XCTest ターゲット、画像検証処理を再利用する。従来のヘルパーは実験ブランチに残っているがこのワークフローでは実行しない。本番アプリは変更しない。

公開 API の実際の回転・画面切り替え・撮影が確認できたら、通常機種にも適用し、不要になった処理を整理する。

参考：[Xcode 27.3 リリースノート](https://developer.apple.com/documentation/xcode-release-notes/xcode-27_3-release-notes)・[XCUIHinge](https://developer.apple.com/documentation/xcuiautomation/xcuihinge)・[XCUIScreen](https://developer.apple.com/documentation/xcuiautomation/xcuiscreen)。
