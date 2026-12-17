# 決めたこと

| 日付 | 決定 | 理由 |
|---|---|---|
| 2026-12-18 | python-cli のひな形から開始 | box 既定のスタック |
| 2026-12-18 | 言語を Windows PowerShell 5.1 に変更し、Python のひな形（pyproject.toml・src/ip_switcher・tests/test_cli.py）を外した | 対象が Windows の IP 設定で、追加インストールなしで動かしたいため（PowerShell 5.1 と Windows Forms は Windows 標準） |
| 2026-12-18 | IP の変更は netsh、状態の取得は Get-Net* 系コマンドレットで行う | netsh は固定 IP⇔DHCP の切り替えが確実。Get-Net* は管理者権限なしで読める |
| 2026-12-18 | 推奨の置き場所を C:\Program Files\IPSwitcher にし、起動時に置き場所の ACL を確認する | 管理者で動くスクリプトを一般ユーザーが書き換えられると権限の乗っ取りになるため |
| 2026-12-18 | UAC を拒否されたら終了せず閲覧のみモードで起動する | 設定の確認だけなら管理者権限は不要で、黙って終わるより分かりやすい |
| 2026-12-18 | スクリプトは UTF-8 (BOM 付き)・CRLF で保存する | PowerShell 5.1 は BOM なし UTF-8 を ANSI として読み、日本語が化けるため |
| 2026-12-18 | 自動テストは作らず、design.md のチェックリストで手動確認する | GUI と netsh（実際のネットワーク変更）が中心で、自動化の手間に見合わないため |
