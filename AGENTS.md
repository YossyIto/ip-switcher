# ip-switcher（AI 向けのルール）

まず box 共通のルール `../../AGENTS.md` を読む（Codex はこの repo の外を自動では読まないため）。
ここにはこのツール固有のことだけを書く。

- 目的・構成：[docs/design.md](docs/design.md)
- 決めたこと：[docs/decisions.md](docs/decisions.md)（決めたら1行追記）
- 利用者向け手順書：[docs/manual.md](docs/manual.md)（画面や操作を変えたら合わせて直す）
- ユースケース：[docs/usecases.md](docs/usecases.md)（機能を足すときはどのユースケースのためかを確かめ、対応状況と改善候補を直す）
- コードは `src/IPSwitcher.ps1` の1ファイルと、起動用の `src/IPSwitcher.bat`（PowerShell を `-ExecutionPolicy Bypass -WindowStyle Hidden` で呼ぶだけ。昇格は ps1 側が行う）。Python ではなく Windows PowerShell 5.1 で書く（理由は decisions.md）。
- **`src/IPSwitcher.ps1` は UTF-8 (BOM 付き)・改行 CRLF を保つ。** BOM が消えると PowerShell 5.1 で日本語が化けて動かない。編集後は先頭 3 バイトが `EF BB BF` か確認する。
- **`src/IPSwitcher.bat` は ASCII だけ・CRLF を保つ。** 日本語を入れると文字コードの違いで壊れるため、コメントも英語にする。`%~dp0` を使い、括弧ブロックの中でパスを展開しない（`C:\Program Files (x86)` の `)` で壊れる）。
- 変数名は大文字小文字を区別しない（PowerShell）。`$C` と `$c` のような名前の衝突に注意。
- IP を変える処理は管理者権限が前提。閲覧のみモードで変更処理を呼ばない（`Confirm-Admin` を通す）。
- 版を上げたら、スクリプト先頭のコメントの版番号と README・manual の版表記を合わせる。
