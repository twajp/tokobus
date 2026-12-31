# Mobile screenshots (Appium)

[Capture Mobile Screenshots (Appium)](../../workflows/capture_screenshots.yml) を手動で実行する。撮影ワークフローやスクリプトの変更時にも自動実行する。通常のアプリ変更・タグ作成では実行しない。

## 撮影対象

| OS | 機種・画面 | 枚数 |
| --- | --- | ---: |
| iOS 27.3 | iPhone 18 Pro / Pro Max / iPad Pro 13-inch (M5) | 各4 |
| iOS 27.3 | iPhone Duo（外側・内側） | 各4 |
| Android 17 (API 37) | Pixel 8 / Pixel Tablet | 各4 |

各画面で縦・横 × ライト・ダークの4枚、合計28枚。6つの独立した撮影ジョブで実行する。成功時の統合アーティファクトは `mobile-screenshots`。

```
ios/
  iphone-18-pro/
  iphone-18-pro-max/
  ipad-pro-13-inch-m5/
  iphone-duo/
    outer/
    inner/
android/
  pixel-8/
  pixel-tablet/
```

各画面のフォルダには `portrait-light.png`、`portrait-dark.png`、`landscape-light.png`、`landscape-dark.png` が入る。元のPNGを加工せず保存する。Duo内側について、Appiumがネイティブ解像度より縦横とも1px小さい画像を返す既知のケースに限り、同じディスプレイを `simctl` で撮影し直す。解像度の検証は緩和しない。 上流のXCUITestドライバー/WebDriverAgentが内側4枚すべてを正しいサイズで返すようになったら、`capture.py` の `TODO(appium-duo-resolution)` に記載した手順に従って回避処理と対応するテストを削除する。各機種の画像と診断ログも個別に保持するため、一部のジョブが失敗しても取得済み画像を確認できる。

## 実装

- `capture.py`：公式Appium Python Clientでセッションを開始し、アプリ起動・回転・撮影を共通化する。Duoの開閉と画面選択にはXCUITestドライバーの `mobile: setSimulatedHingeAngle`・`mobile: getSimulatedHingeAngle`・`mobile: listDisplays`・`currentDisplayId` を使う。ディスプレイのIDは固定せず、解像度から選択する。iOSの明暗切替はAppium、AndroidはローカルADBの `cmd uimode night` を使う。Appiumのリモートシェル機能は有効にしない。iOSのステータスバー（9:41、バッテリー100%など）はAppiumセッション開始後に `simctl status_bar` で統一する。90秒以内に完了しない場合などは警告を記録して撮影を続ける。
- `prepare-ios-simulator.sh`：指定のiOSランタイムと対応機種を準備する。AndroidのSDK準備・起動・終了はAndroid Emulator Runnerに任せる。APKのビルドはSDK準備後、エミュレーター起動前のフックで実行する。API 37のSDKパッケージ識別子は `37.0`。
- `screenshot_main.dart`：CI専用エントリーポイント。本番の向き制限と初回案内を回避し、システムのテーマ設定に従う。ランナー上でのみ `lib/` にコピーする。
- `requirements.txt`：Appiumクライアントと画像検証用Pillowの直接依存バージョン。
- `test_capture.py`：モックによるパス・枚数・画面選択・画像検証のユニットテスト。`python -m unittest discover -s .github/scripts/screenshots -p 'test_*.py'` で実行できる。

Appiumサーバーはランナーのループバックにのみバインドする。撮影時と撮影後に正しい解像度・向き・黒画面でないこと・ライトとダークの明るさの差を検証する。AndroidではADBの `wm size` が報告するエミュレーター解像度を使用する。横向きが標準の端末ではUiAutomator2の縦横指定が実際の向きと逆になるため、物理解像度から標準の向きを判定してから回転を指定する。画像そのものは回転せず、撮影結果の向きを検証する。画像検証はアプリの表示品質そのものを判定するものではない。

Appiumサーバー・各ドライバー・Xcode・AndroidのAPIレベルはワークフローで固定する。アプリ本体やリリース用の署名設定は変更しない。

参考：[iPhone Duo Automation](https://appium.github.io/appium-xcuitest-driver/latest/guides/duo/)・[UiAutomator2 Driver](https://github.com/appium/appium-uiautomator2-driver)・[Android Emulator Runner](https://github.com/ReactiveCircus/android-emulator-runner)。
