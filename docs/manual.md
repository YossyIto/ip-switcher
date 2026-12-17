# IP切替ツール 取扱手順書（IPSwitcher v1.3）

ボタンを1回押すだけで、Windows の IP アドレス設定を切り替えるツールの手順書です。
導入から日常の操作、困ったときの対処、アンインストールまでを、この資料だけで完結するようにまとめています。

| 項目 | 内容 |
|---|---|
| 対象 OS | Windows 10 / 11 |
| 必要なもの | Windows 標準の PowerShell 5.1（追加インストールは不要） |
| 必要な権限 | 管理者権限（IP の変更に必須。設定の確認だけなら不要） |
| ツール本体 | `IPSwitcher.ps1`（v1.3、配布されたファイル） |
| 設定の保存先 | ツールと同じフォルダーの `ipswitcher_profiles.json` |

> 注意：このツールは Windows 実機での動作確認がまだ済んでいません。最初は、切り替えても困らない環境（自宅の PC、検証用の PC など）で試してください。

---

## 目次

0. はじめに：管理者権限について
1. 導入する（初回だけ）
2. 起動する
3. 画面の見方
4. IP を切り替える
5. ボタンを登録する
6. ボタンを編集・並べ替え・削除する
7. ネットワーク設定の詳細を確認する
8. 使うときの注意
9. 困ったとき
10. バックアップと移行
11. アンインストール
12. 参考：UAC の確認を省く（上級者向け）

---

## 0. はじめに：管理者権限について

IP アドレスの変更は、Windows では**管理者権限がないとできない操作**です。この手順書では、管理者権限が必要な手順に **【管理者】** と付けています。

### 0-1. 管理者権限が必要な手順

| 章 | 手順 | 管理者権限 | 方法 |
|---|---|---|---|
| 1-1 | ツールを取り出す・BOM を付け直す | 不要 | 通常の PowerShell またはメモ帳 |
| 1-2 | `C:\Program Files\IPSwitcher` に置く | **必要** | 管理者の PowerShell（0-2） |
| 1-3 | ショートカットを作る | 不要 | エクスプローラー |
| 2 | ツールを起動する | **必要** | 起動時の UAC の確認で「はい」 |
| 4〜6 | IP の切替、ボタンの登録・編集・削除 | **必要** | 管理者モードで起動していれば、追加の操作は不要 |
| 7 | ネットワーク設定の詳細を見る・コピーする | 不要 | 閲覧のみモードでも使える |
| 10 | ツールの更新、設定ファイルの上書き | **必要** | 管理者の PowerShell（0-2） |
| 11 | アンインストール | **必要** | 管理者の PowerShell（0-2） |
| 12 | UAC 省略用タスクの登録・削除 | **必要** | 管理者の PowerShell（0-2） |
| 12 | 登録したタスクからの起動 | 不要 | ショートカットから起動 |

### 0-2. 管理者の PowerShell の開き方

どちらか一方で開きます。

- スタートボタンを**右クリック** →「**ターミナル (管理者)**」
- スタートメニューで「PowerShell」と入力 →「**管理者として実行**」

どちらも UAC の確認が出るので「はい」を押します。

### 0-3. 管理者権限で動いているかの確認

- PowerShell のウィンドウのタイトルに「**管理者:**」と付いていれば OK
- コマンドで確認する場合（`True` なら管理者）：
  ```powershell
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  ```
- ツールの場合は、画面右上が「**管理者モード**」（緑）なら OK、「閲覧のみ」（黄）なら管理者権限なし

### 0-4. 管理者権限なしで実行したときのエラー例

次のようなエラーが出たら、管理者の PowerShell（0-2）で実行し直してください。

| 操作 | エラーの例 |
|---|---|
| `C:\Program Files` へのコピー・削除 | パス 'C:\Program Files\IPSwitcher' へのアクセスが拒否されました。 |
| IP の変更（netsh） | 要求された操作には管理者特権が必要です。 |
| タスクの登録 | アクセスが拒否されました。 |

### 0-5. 標準ユーザー（管理者でないアカウント）で使う場合

- 起動するたびに、UAC の画面で**管理者アカウントのユーザー名とパスワード**の入力が必要です
- このとき、ツールは**入力した管理者アカウントとして**動きます。`C:\Program Files\IPSwitcher` に置いておけば、どのアカウントからでも同じボタンを使えます
- 管理者アカウントを使えない場合は、PC の管理者（会社なら情報システム部門）に相談してください

---

## 1. 導入する（初回だけ）

### 1-1. ツールを取り出す
1. 配布された `IPSwitcher.ps1` を「ダウンロード」フォルダーに置く（全文をテキストで受け取った場合は、メモ帳に貼り付ける）
2. **「UTF-8 (BOM 付き)」で保存する**
   - メモ帳の場合：「名前を付けて保存」→ エンコードで「UTF-8 (BOM 付き)」→ ファイル名 `IPSwitcher.ps1`
   - BOM がないと、画面の文字化けや起動エラーになります
   - ダウンロードしたファイルに BOM を付け直す方法（PowerShell）：
     ```powershell
     $p = "$env:USERPROFILE\Downloads\IPSwitcher.ps1"
     $t = Get-Content -Path $p -Raw -Encoding UTF8
     [IO.File]::WriteAllText($p, $t, (New-Object Text.UTF8Encoding $true))
     ```

### 1-2. 決まった場所に置く【管理者】
管理者の PowerShell（0-2）を開き、次を実行します。

```powershell
$dst = "C:\Program Files\IPSwitcher"
New-Item -ItemType Directory -Path $dst -Force | Out-Null
Copy-Item "$env:USERPROFILE\Downloads\IPSwitcher.ps1" $dst -Force
Unblock-File "$dst\IPSwitcher.ps1"
```

> **置き場所は必ず `C:\Program Files\IPSwitcher`** にしてください。
> このツールは管理者権限で動きます。誰でも書き換えられる場所（デスクトップ、`C:\Tools` など）に置くと、書き換えられた内容がそのまま管理者権限で実行されてしまいます。

### 1-3. ショートカットを作る
1. デスクトップで右クリック →「新規作成」→「ショートカット」
2. 項目の場所に次を貼り付けて「次へ」
   ```
   %SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Program Files\IPSwitcher\IPSwitcher.ps1"
   ```
3. 名前を「IP切替」にして「完了」
4. （任意）アイコンの変更：ショートカットのプロパティ →「アイコンの変更」→ `C:\Windows\System32\netshell.dll`
5. （任意）タスクバーにピン留めする

---

## 2. 起動する【管理者】

1. ショートカット「IP切替」をダブルクリック
2. UAC の確認（「このアプリがデバイスに変更を加えることを許可しますか？」）で **「はい」**
3. ツールの画面が開く

| 右上の表示 | 状態 | できること |
|---|---|---|
| **管理者モード**（緑） | 通常の状態 | すべての操作 |
| **閲覧のみ ▶ 管理者で開く**（黄） | UAC で「いいえ」を押したときなど | 現在の設定の確認だけ。黄色いバッジを押すと管理者で開き直せる |

初めて起動すると、「自動取得（DHCP）」のボタンが1つだけある状態で始まります。

---

## 3. 画面の見方

```
┌────────────────────────────────────────┐
│ ① ネットワーク [イーサネット（接続中）…▼] [最新の状態に更新]  ② [管理者モード] │
│ ③ ▌ 現在の設定                                                      │
│    ▌ 社内LAN                                                         │
│    ▌ IPアドレス 192.168.10.50 /24  ゲートウェイ 192.168.10.1 …       │
├────────────────────────────────────────┤
│ ④ 切り替えボタン                                                    │
│   [自動取得（DHCP） |編集▼] [● 社内LAN 使用中 |編集▼] [検証機直結 |編集▼] │
├──────────── ⑤ 境目（ドラッグで上下に調整）───────────────┤
│ ⑥ ネットワーク設定の詳細                                            │
│   項目               │ 値                                           │
│   接続 ─────────────────────────                     │
│     状態             │ 接続中                                       │
│     …                                                               │
├────────────────────────────────────────┤
│ ⑦ [＋ 新しいボタンを追加] [今の設定をボタンにする] [詳細を隠す▼] [詳細をまとめてコピー] │
│ ⑧ ✔ 「社内LAN」に切り替えました（05:20:11）                         │
└────────────────────────────────────────┘
```

| 番号 | 名前 | 内容 |
|---|---|---|
| ① | ネットワーク | 切り替える対象のアダプター（有線・Wi-Fi・USB-LAN など）。接続状態も表示 |
| ② | モード表示 | 管理者モード／閲覧のみ |
| ③ | 現在の設定 | 今の設定に一致するボタンのタイトルを大きく表示。左の帯の色で状態が分かる（下表） |
| ④ | 切り替えボタン | 登録した設定。押すとすぐ切り替わる。使用中のボタンは緑色で「● 使用中」と表示 |
| ⑤ | 境目 | ドラッグして、ボタン欄と詳細欄の広さを調整 |
| ⑥ | ネットワーク設定の詳細 | IP・DNS・DHCP・IPv6 などの一覧（7章） |
| ⑦ | 操作ボタン | ボタンの追加・登録、詳細の表示切替、コピー |
| ⑧ | メッセージ帯 | 操作の結果を色で表示（下表） |

**③の色の意味**

| 色 | 意味 | すること |
|---|---|---|
| 緑 | 登録済みのボタンと一致している | なし |
| オレンジ | どのボタンとも一致しない | 必要なら「今の設定をボタンにする」で登録 |
| 赤 | IP アドレスを取得できていない | 接続先・ケーブル・DHCP サーバーを確認 |
| グレー | 未接続、または状態を取得できない | ケーブル・Wi-Fi を確認 |

**⑧の色の意味**

| 色 | 意味 |
|---|---|
| 緑 | 成功（例：「✔ 『社内LAN』に切り替えました」） |
| 赤 | 失敗（エラー内容がダイアログでも表示される） |
| 黄 | 注意（設定は送ったが、まだ反映されていない など） |
| グレー | 操作の案内 |

---

## 4. IP を切り替える

1. ①で、切り替えたいアダプターが選ばれていることを確認する（通常は1回選べば記憶される）
2. ④で、切り替えたいボタンを**押す**
3. 数秒待つ（DHCP のときは約4秒、固定 IP のときは約2秒）
4. ⑧が緑の「✔ ～に切り替えました」になり、③に押したボタンのタイトルが表示されれば完了

| こうなったら | 対処 |
|---|---|
| ⑧が黄色「まだ反映されていないようです」 | 数秒後に「最新の状態に更新」を押す |
| ⑧が赤＋エラーダイアログ | 9章「困ったとき」を参照 |
| 「管理者権限が必要です」と出る | 閲覧のみモードで起動している。「はい」を押すと管理者で開き直す |

> **元に戻すとき**は「自動取得（DHCP）」ボタンを押します。普段のネットワークは、ほとんどの場合これで元に戻ります。

---

## 5. ボタンを登録する

### 5-1. 今の設定をそのまま登録する（いちばん簡単）
「いつもの設定は分かっているが、入力が面倒」なときに使います。

1. いつもの方法で一度だけ IP を設定する（またはその環境に接続する）
2. ⑦の **「今の設定をボタンにする」** を押す
3. IP 欄に今の値が入った状態で登録画面が開くので、**タイトル**（必須）と**メモ**（任意）を入力する
4. 「保存」を押す

### 5-2. 手で入力して登録する
1. ⑦の **「＋ 新しいボタンを追加」** を押す
2. 登録画面に入力して「保存」を押す

```
┌ 新しいボタンを追加 ─────────────────────┐
│┌ ボタンの表示 ──────────────────┐│
││ タイトル  [社内LAN      ]  例: 社内LAN（必須）  ││
││ メモ      [3F会議室     ]  例: 3F会議室（任意） ││
│└───────────────────────────┘│
│┌ IPアドレスの決め方 ─────────────────┐│
││ ○ 自動で取得する（DHCP）                         ││
││ ● 手動で指定する（固定IP）                       ││
│└───────────────────────────┘│
│┌ 手動で指定する内容 ─────────────────┐│
││ IPアドレス       [192.168.10.50]                 ││
││ サブネットマスク [255.255.255.0 (/24)▼]          ││
││ ゲートウェイ     [192.168.10.1 ]  空欄可         ││
││ 優先 DNS         [192.168.10.1 ]  空欄可         ││
││ 代替 DNS         [8.8.8.8      ]  空欄可         ││
│└───────────────────────────┘│
│                               [ 保存 ] [キャンセル] │
└─────────────────────────────┘
```

| 欄 | 入力 | ポイント |
|---|---|---|
| タイトル | 必須・30文字まで | ボタンに大きく表示される。短く分かりやすく |
| メモ | 任意・40文字まで | 場所や用途などの補足 |
| IPアドレスの決め方 | 自動 or 手動 | 自動を選ぶと、手動の欄は入力できなくなる |
| IPアドレス | 手動のとき必須 | 例：`192.168.1.10` |
| サブネットマスク | 手動のとき必須 | プルダウンから選ぶ。`24` や `/24` と入力してもよい |
| ゲートウェイ | 空欄可 | 機器と直結するだけなら空欄で OK |
| 優先 DNS／代替 DNS | 空欄可 | インターネットを使わないなら空欄で OK |

- 入力に誤りがあると、その欄が赤くなり、メッセージで知らせます
- ゲートウェイが IP アドレスと別のネットワークになっている場合は、保存前に確認が出ます（入力ミスの防止）

### 5-3. タイトルの付け方の例

| タイトル | メモ | 用途 |
|---|---|---|
| 自動取得（DHCP） | 普段使い | 元に戻す用 |
| 社内LAN | 3F会議室 | 固定 IP が必要な社内ネットワーク |
| PLC直結 | ラインA 制御盤 | 機器と直結して設定する |
| ルーター初期設定 | 192.168.0.1 にアクセス用 | 新しい機器の初期設定 |

---

## 6. ボタンを編集・並べ替え・削除する

各ボタンの右にある **「編集 ▼」**（またはボタンを右クリック）からメニューを開きます。

| メニュー | 動作 |
|---|---|
| この設定に切り替える | ボタンを押したときと同じ |
| 編集（タイトル・IP）... | 登録画面を開いて内容を変更 |
| 複製 | 同じ内容のボタンを「～ のコピー」として追加。似た設定を作るときに便利 |
| 上へ移動／下へ移動 | ボタンの並び順を変更 |
| 削除 | 確認のあと削除（元に戻せない） |

- ボタンにマウスを乗せると、そのボタンの IP・マスク・ゲートウェイ・DNS がポップアップで表示されます
- 変更は自動で保存されます（「保存」操作は不要）

---

## 7. ネットワーク設定の詳細を確認する

画面下部⑥に、選択中のアダプターの詳細が表示されます（10秒ごとに自動更新、「最新の状態に更新」で即時更新）。

| グループ | 主な項目 |
|---|---|
| 接続 | アダプター名、状態、リンク速度、MACアドレス、ネットワークの種類、インターネットへの接続状態 |
| IPv4 | 取得方法、IPアドレス、サブネットマスク、デフォルトゲートウェイ、一致するボタン |
| DNS | 優先 DNS、代替 DNS、DNSサフィックス |
| DHCP | DHCPサーバー、リース取得日時、リース期限（DHCP のときだけ表示） |
| IPv6 | IPv6アドレス |
| その他 | MTU、インターフェイスメトリック、インターフェイス番号 |

| やりたいこと | 操作 |
|---|---|
| 1つの値だけコピー | その行を**ダブルクリック** |
| 全部をテキストでコピー | 「詳細をまとめてコピー」（問い合わせ時の貼り付け用） |
| 詳細を閉じてボタン欄を広げる | 「詳細を隠す ▼」（もう一度押すと表示） |
| 広さを調整 | ボタン欄と詳細欄の境目をドラッグ |

- 値が「(なし)」「(不明)」の行はグレー、IP を取得できていない行（`169.254.x.x`）は赤で表示されます

---

## 8. 使うときの注意

- **リモートデスクトップで操作中に切り替えない**：切り替えた瞬間に接続が切れることがあります
- **同じ IP を他の機器が使っていないか確認する**：IP が重なると、どちらも通信できなくなります
- **会社のネットワークで固定 IP を使うとき**は、割り当てられた値を使ってください（勝手に決めない）
- **作業が終わったら「自動取得（DHCP）」に戻す**と、次に使うときに困りません
- Wi-Fi で固定 IP を使うと、別の Wi-Fi に接続したときにつながらなくなることがあります（Wi-Fi は基本 DHCP で使う）

---

## 9. 困ったとき

| 症状 | 原因 | 対処 |
|---|---|---|
| ダブルクリックしても何も出ない | UAC で「いいえ」を押した／エラーで終了した | もう一度起動する。それでも出ない場合は、ショートカットのリンク先から `-WindowStyle Hidden` を消して起動するとエラーが見える |
| 画面の日本語が文字化けしている | `IPSwitcher.ps1` が BOM なしで保存されている | 1-1 の手順で「UTF-8 (BOM 付き)」で保存し直す |
| 「閲覧のみ」で起動する | UAC で「いいえ」を押した | 右上の黄色いバッジを押して、管理者で開き直す |
| 「ネットワークドライブ上のスクリプトは～」と出る | `Z:` などのネットワークドライブに置いている | 1-2 の手順で `C:\Program Files\IPSwitcher` に置く |
| 起動時に「一般ユーザーでも書き換えできる場所にあります」と出る | 置き場所が安全でない | 1-2 の手順で `C:\Program Files\IPSwitcher` に移す |
| 切り替えに失敗する（赤い表示） | アダプターが無効／ケーブル未接続／入力値の誤り | エラーダイアログの内容を確認。①の状態が「接続中」か確認 |
| DHCP に戻したのに③が赤（`169.254.x.x`） | DHCP サーバーから IP をもらえていない | 接続先・ケーブルを確認し、数秒後に「最新の状態に更新」。だめならもう一度 DHCP ボタンを押す |
| どのボタンも緑にならない | 今の設定がどのボタンとも一致しない | 問題がなければそのままでよい。よく使う設定なら「今の設定をボタンにする」で登録 |
| 目的のアダプターが一覧にない | ドライバー未導入、または無効になっている | Windows の「設定」→「ネットワークとインターネット」でアダプターを有効にして「最新の状態に更新」 |
| 「設定ファイルが読めなかった」と出る | `ipswitcher_profiles.json` が壊れた | 自動で `.bak` に退避して初期化される。必要なら `.bak` を直して戻す |
| 「不正な値があったため～読み込みませんでした」と出る | 設定ファイルの値がおかしい | 表示されたボタンを登録し直す |
| 会社 PC で起動できない | グループポリシーでスクリプトの実行が制限されている | 情報システム部門に相談する |
| DHCP サーバーやリース日時が「(不明)」 | WMI の取得が制限されている | 表示だけの問題。切替には影響しない |

---

## 10. バックアップと移行

登録したボタンはすべて `C:\Program Files\IPSwitcher\ipswitcher_profiles.json` に入っています。

- **バックアップ**：このファイルを別の場所にコピーしておく
- **別の PC に移す**：新しい PC で1章の導入を済ませてから、このファイルを同じフォルダーに上書きコピーする（管理者権限が必要）
- **ツールを新しい版に更新する【管理者】**：`IPSwitcher.ps1` だけを上書きする。ボタンはそのまま引き継がれる

```powershell
# 管理者の PowerShell（0-2）で実行（ツールの更新）
Copy-Item "$env:USERPROFILE\Downloads\IPSwitcher.ps1" "C:\Program Files\IPSwitcher\" -Force
Unblock-File "C:\Program Files\IPSwitcher\IPSwitcher.ps1"
```

---

## 11. アンインストール【管理者】

1. 必要なら「自動取得（DHCP）」ボタンを押して、IP を元に戻しておく
2. 管理者の PowerShell（0-2）で次を実行する
   ```powershell
   # ツールとボタンの設定を削除
   Remove-Item "C:\Program Files\IPSwitcher" -Recurse -Force

   # 12章のタスクを登録していた場合のみ
   Unregister-ScheduledTask -TaskName "IPSwitcher" -Confirm:$false
   ```
3. デスクトップのショートカットとタスクバーのピン留めを削除する

Windows のレジストリやシステム設定には何も残りません（IP の設定そのものは、最後に切り替えた状態のまま残ります）。

---

## 12. 参考：UAC の確認を省く（上級者向け）【管理者】

毎回の UAC の確認を省きたい場合の方法です。**ツールが `C:\Program Files\IPSwitcher` にあり、起動時に置き場所の警告が出ていないこと**が前提です。前提を満たさずに設定すると、PC を使う誰でも UAC なしで管理者権限を得られる状態になります。会社 PC では、セキュリティ規程に触れないか事前に確認してください。

管理者の PowerShell（0-2）で1回だけ実行：

```powershell
$ps  = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Program Files\IPSwitcher\IPSwitcher.ps1"'
$action    = New-ScheduledTaskAction -Execute $ps -Argument $arg
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName "IPSwitcher" -Action $action -Principal $principal -Force
```

ショートカットのリンク先を次に変更：

```
%SystemRoot%\System32\schtasks.exe /run /tn "IPSwitcher"
```

---

## 参考文献（Microsoft 公式資料）

- Microsoft Learn「ユーザー アカウント制御のしくみ」 https://learn.microsoft.com/ja-jp/windows/security/application-security/application-control/user-account-control/how-it-works
- Microsoft Learn「about_Character_Encoding」 https://learn.microsoft.com/ja-jp/powershell/module/microsoft.powershell.core/about/about_character_encoding
- Microsoft Learn「about_Execution_Policies」 https://learn.microsoft.com/ja-jp/powershell/module/microsoft.powershell.core/about/about_execution_policies
- Microsoft Learn「Unblock-File」 https://learn.microsoft.com/ja-jp/powershell/module/microsoft.powershell.utility/unblock-file
- Microsoft Learn「Netsh コマンドの構文、コンテキスト、および書式設定」 https://learn.microsoft.com/ja-jp/windows-server/networking/technologies/netsh/netsh-contexts
- Microsoft Learn「Get-NetAdapter」 https://learn.microsoft.com/ja-jp/powershell/module/netadapter/get-netadapter
- Microsoft Learn「Get-NetIPAddress」 https://learn.microsoft.com/ja-jp/powershell/module/nettcpip/get-netipaddress
- Microsoft Learn「Register-ScheduledTask」 https://learn.microsoft.com/ja-jp/powershell/module/scheduledtasks/register-scheduledtask
- Microsoft Learn「Unregister-ScheduledTask」 https://learn.microsoft.com/ja-jp/powershell/module/scheduledtasks/unregister-scheduledtask
- Microsoft Learn「WindowsPrincipal.IsInRole メソッド」 https://learn.microsoft.com/ja-jp/dotnet/api/system.security.principal.windowsprincipal.isinrole
- Microsoft Learn「Mapped drives are not available from an elevated prompt when UAC is configured to "Prompt for credentials"」 https://learn.microsoft.com/en-us/troubleshoot/windows-client/networking/mapped-drives-not-available-from-elevated-command
