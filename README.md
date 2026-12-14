# 連携PoC（iOS・サイドロード版 v1）

Phase 0検証用アプリを、Apple Developer有料登録なしで梅のiPhoneにだけ入れるための一式。
App Store / TestFlightには出さない。ビルドはGitHub Actions（macOS）で未署名IPAを作り、
署名とインストールは無料Apple ID + SideStoreで行う。

## このv1で検証できること / できないこと

できること:

- 通話検知（CXCallObserver）: 着信・発信・接続・終了と通話時間。相手の番号は取得しない
- 位置（バックグラウンド含む）: 更新間隔、滞在（visit）検出、位置更新ごとの
  ロック状態サンプル（lockstate-sample）
- 電池: 残量・充電状態の変化
- ロック解除推定: protectedDataの可用性通知の取りこぼし率

できないこと（後回し）:

- **画面使用時間の推定は後回し**。FamilyControls / DeviceActivityは無料署名で
  通るか不確実なため、v1からは外した。有料登録するか、無料署名で通るか
  別途試してから追加する
- プッシュ通知は無料Apple IDでは使えない（PoCでは不要）
- App Groupも使わない。ログは通常のUserDefaultsに保存する

## 制限（無料Apple IDの仕様）

- 署名は**7日で失効**する。失効前にSideStoreで更新（Refresh）する。
  更新すればアプリとログはそのまま残る
- 同時に入れられるサイドロードアプリは**3本まで**（SideStore自体も1枠使う。
  つまり実質あと2本）
- App IDは7日間で10個まで。拡張なしの1ターゲット構成なので消費は最小

## 手順

### 1. GitHubにprivateリポジトリを作ってpushする

このフォルダの中身をリポジトリのルートに置く（`.github/workflows/` が
ルート直下に来る形）。リポジトリ作成とpushは梅の承認後に行う。

注意: privateリポジトリのmacOSランナーはActions無料枠の消費が大きい
（Linux換算で10倍）。1回のビルドは数分程度なので、頻繁に回さなければ枠内に収まる。

### 2. ActionsでIPAを取得する

1. GitHubのリポジトリ → Actionsタブ → 「Build unsigned IPA」→ Run workflow
   （mainにpushした時も自動で走る）
2. 完了したら実行結果ページ下部のArtifactsから `CouplePoC-unsigned-ipa` を
   ダウンロードし、zipを解凍して `CouplePoC-unsigned.ipa` を取り出す
3. IPAファイルをiPhoneに渡す（AirDrop、iCloud Drive、ファイルAppなど）

### 3. Windows PCでSideStoreを初期セットアップする（初回のみ）

1. iPhoneにApp Storeから **LocalDevVPN** を入れ、起動してConnectをタップ
   （VPN構成の追加を許可する）
2. Windows PCにiTunesを入れる（Apple公式サイト版。デバイスドライバ用）
3. Windows PCに **iloader** を入れる
   （https://github.com/nab138/iloader/releases の `iloader-windows-x64.msi`）
4. iPhoneをUSBケーブルでPCに接続し、iPhone側で「このコンピュータを信頼」を許可
5. iloaderで無料Apple IDにサインインし、接続したiPhoneを選んで
   「SideStore (Stable)」をインストールする（2ファクタ認証コードの入力あり）
6. iPhoneの設定 → 一般 → VPNとデバイス管理 → デベロッパアプリの項目 →
   信頼する → 許可
7. iPhoneの設定 → プライバシーとセキュリティ → デベロッパモード → オン →
   再起動 → 再起動後に「有効にする」→ パスコード入力
8. LocalDevVPNをConnectした状態でSideStoreを開き、iloaderと同じApple IDで
   サインインする

Apple IDのパスワードはiloaderとSideStoreに直接入力する。Museに渡さないこと。

### 4. IPAをインストールする

1. LocalDevVPNがConnect状態か確認する（インストール・更新のたびに必要。
   Wi-Fi接続推奨）
2. SideStore → My Apps → ＋ → `CouplePoC-unsigned.ipa` を選ぶ
3. 署名とインストールが終わるとホーム画面に「連携PoC」が出る
4. アプリを開いて「検証開始」を押す。位置情報の確認は2回出る:
   1回目は「アプリの使用中は許可」、直後の2回目で「常に許可」を選ぶ
   （iOSの仕様で、最初から「常に許可」は選べない）

### 5. 7日ごとの更新

- SideStore → My Apps → Refresh All（LocalDevVPN接続中・Wi-Fi推奨）
- 残り日数が表示されるので、切れる前に（5〜6日目安で）更新する
- 失効してしまった場合は、同じIPAをSideStoreから入れ直せば復旧する
  （ログはアプリのデータとして残る想定だが、失効前に共有ボタンで
  ログを書き出しておくのが安全）

## 検証の進め方

- 通話: フォアグラウンド / バックグラウンド / アプリをスワイプで消した状態で、
  着信・発信・LINE通話をそれぞれ試し、ログに残るか見る
- 位置: 1日持ち歩いて更新間隔・滞在検出・電池消費
  （設定 → バッテリーで本アプリの割合）を見る
- ロック解除推定: 実際の解除回数（スクリーンタイム表示）と
  ログの `unlock-estimate` 件数を比べる
- ログの書き出し: アプリ右上の共有ボタンからテキストで送る

## 構成

- `project.yml` — XcodeGen定義（アプリ1ターゲットのみ、拡張なし、
  bundle ID `com.ume.couplepoc`、iOS 16以上）
- `Sources/CouplePoCApp.swift` — アプリ本体（SwiftUI）
- `Info.plist` — 位置情報の利用目的文言、`UIBackgroundModes=location`
- `.github/workflows/build-ipa.yml` — macOSランナーで未署名IPAをビルドし
  artifactに上げる
