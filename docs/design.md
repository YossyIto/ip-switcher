# ip-switcher 設計メモ

## 目的
現場で機器の設定や検証のたびに、Windows の「ネットワーク接続」画面から IP を手入力で切り替えるのが面倒。よく使う設定をボタンとして登録し、1クリックで切り替えられるようにする。

## 要件
- IP 設定（DHCP／固定 IP・マスク・ゲートウェイ・DNS 2 つ）をボタンとして登録・編集・複製・並べ替え・削除できる
- ボタンにタイトル（必須）とメモ（任意）を付けられる
- 「今の設定」をそのままボタンにできる
- 今どのボタンの設定か、ひと目で分かる（一致するボタンを強調）
- 画面下部にネットワーク設定の詳細（接続・IPv4・DNS・DHCP・IPv6・その他）を一覧表示し、コピーできる
- 追加インストール不要（Windows 標準の PowerShell 5.1 だけで動く）
- 管理者権限まわりを安全に扱う（下記）

## やらないこと
- IPv6 の設定変更（表示のみ）
- 複数アダプターの同時切り替え
- プロキシや Wi-Fi の接続先の切り替え

## 構成
- `src/IPSwitcher.ps1`：本体（1 ファイル、約 1,250 行）
  - 管理者権限：起動時に管理者でなければ `Start-Process -Verb RunAs` で昇格し直す。拒否されたら閲覧のみモード
  - IP の変更：`netsh interface ipv4 set address / set dnsservers / add dnsservers`
  - 状態の取得：`Get-NetAdapter` / `Get-NetIPInterface` / `Get-NetIPAddress` / `Get-NetRoute` / `Get-DnsClientServerAddress` / `Get-DnsClient` / `Get-NetConnectionProfile` / `Win32_NetworkAdapterConfiguration`
  - 画面：Windows Forms（ヘッダー＝現在の設定、中央上＝ボタン、中央下＝詳細の ListView、下＝操作ボタンとメッセージ帯）
- 設定ファイル：スクリプトと同じフォルダーの `ipswitcher_profiles.json`（実行時に作成。git 管理外）

## 安全面
- 推奨の置き場所は `C:\Program Files\IPSwitcher`（一般ユーザーが書き換えられない場所）。起動時に ACL を確認し、危ない置き場所なら警告する
- `powershell.exe` はフルパスで起動（PATH の偽物対策）
- 設定ファイルの値は読み込み時にも検証してから netsh に渡す
- ネットワークドライブ上では昇格し直せない（UAC の仕様）ため検出して案内する

## 管理者権限が必要な処理
| 処理 | 管理者 |
|---|---|
| netsh の set / add、`Remove-NetRoute` | 必要 |
| `ipswitcher_profiles.json` の保存（Program Files 配下） | 必要 |
| `Get-*` による状態の取得、クリップボード | 不要 |

## 動作確認（Windows 実機・未実施）
- [ ] UTF-8 (BOM 付き) で配置して起動できる／文字化けしない
- [ ] UAC「はい」で管理者モード、「いいえ」で閲覧のみモード
- [ ] 固定 IP ボタン → 切り替わり、上部が緑・ボタンが「使用中」になる
- [ ] DHCP ボタン → 元に戻る（固定 IP 時代のゲートウェイが残らない）
- [ ] ボタンの追加・今の設定を登録・編集・複製・並べ替え・削除
- [ ] 入力ミス（IP・マスク・GW・DNS）で赤く表示される／別サブネットの GW で確認が出る
- [ ] 下部の詳細表示・ダブルクリックでコピー・まとめてコピー・詳細を隠す
- [ ] `C:\Tools` などに置いたとき置き場所の警告が出る
- [ ] 高 DPI（125%／150%）で表示が崩れない
