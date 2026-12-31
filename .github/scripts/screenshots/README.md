# Mobile screenshots

GitHub Actions の [Capture Mobile Screenshots](../../workflows/capture_screenshots.yml) を手動実行する。ワークフロー・撮影スクリプト変更時にも自動実行する（README のみの変更、通常のアプリ変更・タグ作成は対象外）。

## 撮影対象

| OS | 機種・画面 | 枚数 |
| --- | --- | ---: |
| iOS 27.3 | iPhone 18 Pro / Pro Max / iPad Pro 13-inch (M5) | 各4 |
| iOS 27.3 | iPhone Duo（外側・内側） | 各4 |
| Android 17 (API 37) | Pixel 8 / Pixel Tablet | 各4 |

縦・横 × ライト・ダークの計28枚。ユニットテスト成功後、6つの独立した撮影ジョブを実行する。

## アーティファクト

全機種の撮影に成功すると、`mobile-screenshots` に統合される。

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

各フォルダには `portrait-light.png`、`portrait-dark.png`、`landscape-light.png`、`landscape-dark.png` が入る。個別の撮影画像と診断ログも保持するため、一部のジョブが失敗しても取得済み画像を確認できる。

## ファイル構成

| ファイル | 役割 |
| --- | --- |
| `capture.py` | 撮影の実行、リトライ、保存、枚数・パスの最終検証 |
| `appium_session.py` | ローカルAppiumサーバー・ドライバーの起動、セッション管理、終了 |
| `devices.py` | 端末・画面の選択、回転、テーマ・ステータスバーの設定、Duoの対応 |
| `image_validation.py` | PNG形式、解像度、向き、黒画面、ライト・ダークの差の検証 |
| `prepare-ios-simulator.sh` | iOSランタイム・シミュレーターの準備 |
| `screenshot_main.dart` | 撮影専用エントリーポイント（CI実行時のみ使用） |
| `requirements.txt` | Python依存関係の固定 |
| `test_capture.py` | 撮影パス、画像検証、端末固有の挙動、セッション終了のユニットテスト |

```sh
python -m pip install -r .github/scripts/screenshots/requirements.txt
python -m unittest discover -s .github/scripts/screenshots -p 'test_*.py'
```

## 端末固有の処理

- iPhone Duo：開閉後にディスプレイIDを再取得し、解像度で撮影画面を選択する。内側の画像が縦横とも1px小さい場合に限り、同じ画面を `simctl` で撮影し直す。上流修正後は `devices.py` の `TODO(appium-duo-resolution)` にある手順に従って回避処理を削除する。
- Android：ADBで取得した物理解像度から標準の向きを判定する。横向きが標準の端末（Pixel Tabletなど）にも対応する。テーマはローカルADBの `cmd uimode night` で切り替える。
- iOS：ステータスバーはAppiumセッション開始後に `simctl status_bar` で統一する。設定に失敗した場合は警告を記録し、撮影を続行する。

撮影したPNGは加工せず保存し、解像度・向きの検証は緩和しない。画像検証は表示品質そのものを判定するものではない。

Android SDK・エミュレーターの管理はAndroid Emulator Runnerに任せる。Appium、各ドライバー、Xcode、Android APIレベルはワークフローで固定する。アプリ本体とリリース用の署名設定は変更しない。

参考：[iPhone Duo Automation](https://appium.github.io/appium-xcuitest-driver/latest/guides/duo/)・[UiAutomator2 Driver](https://github.com/appium/appium-uiautomator2-driver)・[Android Emulator Runner](https://github.com/ReactiveCircus/android-emulator-runner)。
