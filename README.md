---
name: ip-switcher
status: 試作中        # 試作中 / 使用中 / 休止 / 終了
created: 2026-12-18
stack: powershell
related: []          # 例：box_thought:draft/xxx.md / box_research:research/yyy.md
---

# ip-switcher

Windows の IP アドレス設定を、登録したボタンを1回押すだけで切り替える GUI ツール（PowerShell + Windows Forms）。

- 本体：[src/IPSwitcher.ps1](src/IPSwitcher.ps1)（v1.5）
- 起動用バッチ：[src/IPSwitcher.bat](src/IPSwitcher.bat)（本体と同じフォルダーに置いてダブルクリック）
- 取扱手順書：[docs/manual.md](docs/manual.md)
- ユースケース：[docs/usecases.md](docs/usecases.md)
- 設計メモ：[docs/design.md](docs/design.md) / 決めたこと：[docs/decisions.md](docs/decisions.md)

## 動作環境

- Windows 10 / 11、Windows PowerShell 5.1（標準搭載。追加インストール不要）
- IP の変更には管理者権限が必要（起動時に UAC で昇格。拒否すると閲覧のみモード）
- **Windows 実機での動作確認はまだ（2026-12-18 時点）**

## 使い方（要約）

1. `src/IPSwitcher.ps1`（**UTF-8 (BOM 付き)** のまま）と `src/IPSwitcher.bat` を Windows にコピーし、`C:\Program Files\IPSwitcher\` に置く（管理者の PowerShell で）
   ```powershell
   $dst = "C:\Program Files\IPSwitcher"
   New-Item -ItemType Directory -Path $dst -Force | Out-Null
   Copy-Item ".\IPSwitcher.ps1", ".\IPSwitcher.bat" $dst -Force
   Unblock-File "$dst\IPSwitcher.ps1", "$dst\IPSwitcher.bat"
   ```
2. `C:\Program Files\IPSwitcher\IPSwitcher.bat` をダブルクリック（デスクトップにショートカットを作っておくと楽）
3. 起動 → UAC で「はい」→ 右上の「ロック中」を押して解除 → ボタンを押すと切り替わる（解除・切り替えのあと 30 秒で自動ロック。「設定」で秒数の変更やロックなしも可）

ボタンの設定は同じフォルダーの `ipswitcher_profiles.json` に自動保存される。

## テスト

自動テストはなし（GUI と netsh を使うため）。Windows 実機で手動確認する。確認項目は [docs/design.md](docs/design.md) の「動作確認」。
