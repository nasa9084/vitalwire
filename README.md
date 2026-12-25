# Vitalwire

iPhone のヘルスケアのデータを、自分で用意した OTLP の受け口（OpenTelemetry Collector、Prometheus、Grafana Cloud など）へメトリクスとして送るアプリ。名前は vital と wire から（仮）。

- 送る項目: 心拍・血中酸素・体重・歩数・エネルギー・睡眠など24種類（`Core/Sources/VitalCore/HealthCatalog.swift`）
- 形式: OTLP/HTTP、protobuf、POST。protobuf はライブラリを使わず `ProtobufWriter` で書き出す
- 計測値（心拍など）はサンプルごとのゲージ、1日の合計（歩数など）は1時間ごとの累積 Sum（その日の0時から、cumulative、単調増加）、睡眠はサンプルの長さ（秒）を段階の属性つきで
- 送れた分だけ HealthKit のアンカー（1日の合計は送った時刻）を進める。失敗した分は次回に送り直す
- ロック中はヘルスケアを読めない（Apple の仕様）。ロック解除後か、次のバックグラウンド更新で送る
- 無料: アプリを開いたとき・「今すぐ送る」、過去1日分。課金（非消耗型 `tech.web_apps.vitalwire.automatic`）: バックグラウンドでの自動送信と、過去90日分まで
- 開発者は何も集めない。送り先の秘密はキーチェーン（この端末のみ）

## 構成

| 場所 | 中身 |
| --- | --- |
| `Core/` | UI と HealthKit のない部分（Swift package `VitalCore`）: 項目の対応表、OTLP の組み立てと protobuf 化、1日の合計、送信結果の扱い、送り先の検証。`swift test --package-path Core` でテスト |
| `Sources/App/` | 画面、HealthKit の読み取り（`HealthTypes`・`HealthReader`）、送信（`SyncEngine`）、バックグラウンド（`BackgroundSync`）、課金（`Purchases`） |
| `tools/golden_bytes.py` | テストが期待する protobuf のバイト列を公式の opentelemetry-proto で作るスクリプト |
| `project.yml` | XcodeGen の定義（`.xcodeproj` はコミットしない） |

Bundle ID は `tech.web-apps.vitalwire`、チーム N39449B642。iPhone のみ、iOS 17 以上。ウィジェットはないので App Group も使わない。

## ビルド

公開リポジトリなので、GitHub Actions の macOS ランナーを無料で使える。

- **GitHub Actions（`.github/workflows/build.yml`）:** プルリクエストと main で、署名なしのシミュレーター向けビルドと `VitalCore` のテストを回す。秘密の値は使わない
- **TestFlight への配布（`.github/workflows/testflight.yml`）:** main への push と手動実行で、署名して TestFlight へ送る。プルリクエストでは動かない。App Store Connect の API キーを GitHub Environment `testflight` の secrets（`ASC_KEY_ID` / `ASC_ISSUER_ID` / `ASC_KEY_P8`）に入れ、Environment を main ブランチだけに絞る。secrets がそろうまでは何もせずに終わる。ビルド番号は実行番号+1

- **手元:** Mac で `xcodegen generate` して `Vitalwire.xcodeproj` を開く。テストは ⌘U（`VitalCore` のテスト）
- バックグラウンド配信はシミュレーターでは動かないので、実機（TestFlight）で確かめる

リポジトリは SHA-1 形式にしておく（SHA-256 だと Xcode Cloud を設定できなかった。Gaudget、2026-12）。

### TestFlight の最初の設定

1. Apple Developer の Identifiers で App ID `tech.web-apps.vitalwire` を作り、HealthKit をオンにする（バックグラウンド配信は App ID に項目がなく、Entitlements の設定でプロファイルに入る）
2. App Store Connect でアプリを登録する（名前 Vitalwire、Bundle ID `tech.web-apps.vitalwire`）
3. App Store Connect の「ユーザとアクセス → 統合 → App Store Connect API」でチームキーを「管理（Admin）」で作り、.p8 をダウンロードする
4. GitHub の Settings → Environments で `testflight` を作り、Deployment branches を main だけにして、上の3つの secrets を入れる
5. Actions の TestFlight を手動で実行する

## 受け手の設定

- **OpenTelemetry Collector:** OTLP/HTTP レシーバー（既定ポート4318）。アドレスは `https://<host>:4318/v1/metrics`
- **Prometheus:** `--web.enable-otlp-receiver` で起動。アドレスは `https://<host>/api/v1/otlp/v1/metrics`。ロック解除後に数時間前の点がまとめて届くので、`storage.tsdb.out_of_order_time_window`（例: `7d`）が要る
- **Grafana Cloud:** `https://otlp-gateway-prod-<region>.grafana.net/otlp/v1/metrics`、Basic 認証（インスタンス ID とトークン）

## まだやっていないこと

- gzip 圧縮、送り先の複数化
- ワークアウト、心電図
- ショートカットで任意の数値を送るアクション（自動送信を主にし、これは後から足す）

## ライセンス

MIT（`LICENSE`）。
