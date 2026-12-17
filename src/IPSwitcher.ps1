<#
  IPSwitcher.ps1  -  ボタン登録式 IP切替ツール  v1.4
  対象: Windows 10 / 11 (Windows PowerShell 5.1)

  ・ボタンごとに「タイトル」「メモ」「IP設定」を登録して、押すだけで切替
  ・画面上部に「今どの設定か」を大きく表示、下部にネットワーク設定の詳細
  ・各ボタンの「編集 ▼」から編集・複製・並べ替え・削除（右クリックでも可）
  ・誤操作防止のロック：ロック中は IP の切り替えができない（右上のボタンで解除／ロック）
  ・プロファイルは同じフォルダの ipswitcher_profiles.json に自動保存
  ・管理者で起動できなかったとき（UAC で「いいえ」等）は閲覧のみモードで起動
  ※ このファイルは「UTF-8 (BOM 付き)」で保存すること
  ※ 推奨配置先: C:\Program Files\IPSwitcher\ （一般ユーザーが書き換えられない場所）
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

if (-not $PSCommandPath) {
    [void][Windows.Forms.MessageBox]::Show('このスクリプトはファイルとして保存し、ショートカットから実行してください。', 'IP切替ツール')
    exit
}

# ============================================================
#  管理者権限
# ============================================================
# PATH 上の偽 powershell.exe を拾わないよう、フルパスで指定する
$script:PsExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Test-IsAdmin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Start-Elevated {
    try {
        Start-Process -FilePath $script:PsExe -Verb RunAs -WindowStyle Hidden -ErrorAction Stop -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
        return $true
    } catch {
        return $false   # UAC で「いいえ」を押した場合など
    }
}

# ネットワークドライブ（Z: など）上だと、昇格後のプロセスからはドライブ文字が見えず起動に失敗する
function Test-OnMappedDrive {
    $root = [IO.Path]::GetPathRoot($PSCommandPath)
    if ($root -notmatch '^[A-Za-z]:\\$') { return $false }
    try { return ((New-Object IO.DriveInfo $root).DriveType -eq [IO.DriveType]::Network) } catch { return $false }
}

$script:IsAdmin    = Test-IsAdmin
$script:CanElevate = -not (Test-OnMappedDrive)
if (-not $script:IsAdmin -and $script:CanElevate) {
    if (Start-Elevated) { exit }
}

# ============================================================
#  状態・見た目
# ============================================================
$script:ConfigPath   = Join-Path $PSScriptRoot 'ipswitcher_profiles.json'
$script:Adapter      = ''
$script:AdapterNames = @()
$script:Profiles     = New-Object System.Collections.ArrayList
$script:Loading      = $false
$script:LastMatch    = -1
$script:DetailText   = ''
$script:Locked       = $true    # 切り替えのロック（初回はロック中で始まる。状態は設定ファイルに保存）

$FontName  = 'Yu Gothic UI'
$UiFont    = New-Object Drawing.Font($FontName, 10)
$UiBold    = New-Object Drawing.Font($FontName, 10, [Drawing.FontStyle]::Bold)
$SmallFont = New-Object Drawing.Font($FontName, 9)
$TitleFont = New-Object Drawing.Font($FontName, 12, [Drawing.FontStyle]::Bold)
$BigFont   = New-Object Drawing.Font($FontName, 17, [Drawing.FontStyle]::Bold)
$MonoFont  = New-Object Drawing.Font('MS Gothic', 10)

$Clr = @{
    Green     = [Drawing.Color]::FromArgb(46, 160, 67)
    GreenDark = [Drawing.Color]::FromArgb(20, 110, 40)
    GreenBg   = [Drawing.Color]::FromArgb(220, 245, 225)
    Orange    = [Drawing.Color]::FromArgb(220, 130, 10)
    OrangeBg  = [Drawing.Color]::FromArgb(255, 243, 205)
    Red       = [Drawing.Color]::FromArgb(205, 45, 45)
    RedBg     = [Drawing.Color]::FromArgb(253, 225, 225)
    Gray      = [Drawing.Color]::FromArgb(150, 150, 150)
    GrayBg    = [Drawing.Color]::FromArgb(238, 238, 238)
    Border    = [Drawing.Color]::FromArgb(205, 205, 205)
    Text      = [Drawing.Color]::FromArgb(30, 30, 30)
    SubText   = [Drawing.Color]::FromArgb(105, 105, 105)
    White     = [Drawing.Color]::White
    FormBg    = [Drawing.Color]::FromArgb(247, 247, 247)
}

# ============================================================
#  共通関数
# ============================================================
function New-Profile($Title, $Dhcp, $IP, $Mask, $Gateway, $Dns, $Memo) {
    [pscustomobject]@{
        Name    = [string]$Title          # ボタンのタイトル（設定ファイル互換のため Name のまま）
        Memo    = [string]$Memo
        Dhcp    = [bool]$Dhcp
        IP      = [string]$IP
        Mask    = [string]$Mask
        Gateway = [string]$Gateway
        Dns     = @($Dns | Where-Object { $_ } | ForEach-Object { [string]$_ })
    }
}

function ConvertTo-Mask([int]$Length) {
    $bits = ('1' * $Length).PadRight(32, '0')
    (0..3 | ForEach-Object { [Convert]::ToInt32($bits.Substring($_ * 8, 8), 2) }) -join '.'
}

function ConvertTo-PrefixLength([string]$mask) {
    (($mask.Split('.') | ForEach-Object { [Convert]::ToString([int]$_, 2) }) -join '').Replace('0', '').Length
}

function Test-IPv4([string]$s) {
    if ($s -notmatch '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$') { return $false }
    foreach ($i in 1..4) { if ([int]$Matches[$i] -gt 255) { return $false } }
    return $true
}

function Test-Mask([string]$s) {
    if (-not (Test-IPv4 $s)) { return $false }
    $bits = ($s.Split('.') | ForEach-Object { [Convert]::ToString([int]$_, 2).PadLeft(8, '0') }) -join ''
    return ($bits -match '^1+0*$')
}

function ConvertTo-UInt32([string]$ip) {
    $b = ([ipaddress]$ip).GetAddressBytes()
    [Array]::Reverse($b)
    [BitConverter]::ToUInt32($b, 0)
}

function Test-SameSubnet([string]$ip, [string]$gw, [string]$mask) {
    $m = [int64](ConvertTo-UInt32 $mask)
    return (([int64](ConvertTo-UInt32 $ip) -band $m) -eq ([int64](ConvertTo-UInt32 $gw) -band $m))
}

function Get-ProfileSubText($p) {
    if ($p.Dhcp) { return '自動取得（DHCP）' }
    $t = "固定IP  $($p.IP) /$(ConvertTo-PrefixLength $p.Mask)"
    if ($p.Gateway) { $t += "   GW $($p.Gateway)" }
    return $t
}

function Get-ProfileSummary($p) {
    $L = New-Object System.Collections.Generic.List[string]
    $L.Add("タイトル: $($p.Name)")
    if ($p.Memo) { $L.Add("メモ: $($p.Memo)") }
    if ($p.Dhcp) {
        $L.Add('取得方法: 自動（DHCP）')
    } else {
        $L.Add('取得方法: 手動（固定IP）')
        $L.Add("IPアドレス: $($p.IP)")
        $L.Add("サブネットマスク: $($p.Mask) (/$(ConvertTo-PrefixLength $p.Mask))")
        $L.Add('ゲートウェイ: ' + $(if ($p.Gateway) { $p.Gateway } else { '(なし)' }))
        $L.Add('DNS: ' + $(if (@($p.Dns).Count) { @($p.Dns) -join ', ' } else { '(なし)' }))
    }
    $L.Add('')
    $L.Add($(if ($script:Locked) { 'ロック中のため切り替えできません（右上のボタンで解除）' } else { 'クリックでこの設定に切り替えます' }))
    $L -join "`r`n"
}

function New-UiLabel([string]$text, [int]$x, [int]$y, [switch]$Sub) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text
    $l.AutoSize = $true
    $l.Location = New-Object Drawing.Point($x, $y)
    if ($Sub) { $l.ForeColor = $Clr.SubText; $l.Font = $SmallFont }
    return $l
}

function Show-Message([string]$text, [string]$icon = 'Information') {
    [void][Windows.Forms.MessageBox]::Show($text, 'IP切替ツール',
        [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::$icon)
}

# 画面下の帯にメッセージを表示（info / ok / warn / error で色が変わる）
function Set-Status([string]$text, [string]$kind = 'info') {
    switch ($kind) {
        'ok'    { $bg = $Clr.GreenBg;  $fg = $Clr.GreenDark }
        'error' { $bg = $Clr.RedBg;    $fg = [Drawing.Color]::FromArgb(140, 20, 20) }
        'warn'  { $bg = $Clr.OrangeBg; $fg = [Drawing.Color]::FromArgb(120, 70, 0) }
        default { $bg = $Clr.GrayBg;   $fg = [Drawing.Color]::FromArgb(60, 60, 60) }
    }
    $banner.BackColor   = $bg
    $lblBanner.ForeColor = $fg
    $lblBanner.Text      = $text
}

# 閲覧のみモードで変更操作をしようとしたら、管理者での再起動を提案する
function Confirm-Admin {
    if ($script:IsAdmin) { return $true }
    if (-not $script:CanElevate) {
        Show-Message ("ネットワークドライブ上のスクリプトは管理者で起動し直せません。`r`n" +
                      "ローカルのフォルダー（推奨: C:\Program Files\IPSwitcher）に置いてから起動してください。") 'Warning'
        return $false
    }
    $r = [Windows.Forms.MessageBox]::Show("この操作には管理者権限が必要です。`r`n管理者として起動し直しますか？",
        'IP切替ツール', [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Question)
    if ($r -eq [Windows.Forms.DialogResult]::Yes) {
        if (Start-Elevated) {
            $timer.Stop()
            $form.Close()
        } else {
            Show-Message '管理者として起動できませんでした（UAC で「いいえ」が選ばれた可能性があります）。' 'Warning'
        }
    }
    return $false
}

# 管理者で動くスクリプトを一般ユーザー（や昇格前の自分）が書き換えられる配置になっていないか確認する
function Test-UnsafeLocation {
    $riskySids = @(
        'S-1-1-0',        # Everyone
        'S-1-5-11',       # Authenticated Users
        'S-1-5-32-545',   # Users
        'S-1-5-4',        # INTERACTIVE
        [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    )
    # WriteData, AppendData, DeleteSubdirectoriesAndFiles, Delete, ChangePermissions, TakeOwnership, GENERIC_ALL, GENERIC_WRITE
    $writeMask = 0x2 -bor 0x4 -bor 0x40 -bor 0x10000 -bor 0x40000 -bor 0x80000 -bor 0x10000000 -bor 0x40000000

    foreach ($path in @($PSCommandPath, $PSScriptRoot, $script:ConfigPath)) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try { $acl = Get-Acl -LiteralPath $path } catch { continue }
        foreach ($ace in $acl.Access) {
            if ($ace.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { continue }
            if ($ace.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) { continue }
            try { $sid = $ace.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { continue }
            if ($riskySids -notcontains $sid) { continue }
            if (([int64]$ace.FileSystemRights -band $writeMask) -ne 0) { return $true }
        }
    }
    return $false
}

# ============================================================
#  設定ファイル
# ============================================================
function Test-ProfileValue($p) {
    if (-not $p.Name) { return $false }
    if ($p.Dhcp) { return $true }
    if (-not (Test-IPv4 $p.IP))   { return $false }
    if (-not (Test-Mask $p.Mask)) { return $false }
    if ($p.Gateway -and -not (Test-IPv4 $p.Gateway)) { return $false }
    foreach ($x in @($p.Dns)) { if (-not (Test-IPv4 $x)) { return $false } }
    return $true
}

function Import-Config {
    $script:Profiles.Clear()
    if (Test-Path $script:ConfigPath) {
        try {
            $json = Get-Content -Path $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $script:Adapter = [string]$json.Adapter
            $script:Locked  = if ($null -eq $json.Locked) { $true } else { [bool]$json.Locked }
            $skipped = @()
            foreach ($p in @($json.Profiles)) {
                if ($null -eq $p) { continue }
                $np = New-Profile $p.Name $p.Dhcp $p.IP $p.Mask $p.Gateway @($p.Dns) $p.Memo
                # 管理者権限で netsh に渡す値なので、読み込み時にも形式をチェックする
                if (Test-ProfileValue $np) { [void]$script:Profiles.Add($np) } else { $skipped += $np.Name }
            }
            if ($skipped.Count -gt 0) {
                Show-Message ("設定ファイルに不正な値があったため、次のボタンを読み込みませんでした。`r`n`r`n" + ($skipped -join "`r`n")) 'Warning'
            }
            return
        } catch {
            Copy-Item $script:ConfigPath "$($script:ConfigPath).bak" -Force -ErrorAction SilentlyContinue
            Show-Message "設定ファイルが読めなかったため初期化します。`r`n元のファイルは .bak として残しています。`r`n`r`n$($_.Exception.Message)" 'Warning'
        }
    }
    [void]$script:Profiles.Add((New-Profile '自動取得（DHCP）' $true '' '' '' @() '普段使い・社内や家庭のネットワーク'))
}

function Export-Config {
    if (-not $script:IsAdmin) { return }   # 閲覧のみモードでは保存しない
    $obj = [ordered]@{ Adapter = $script:Adapter; Locked = $script:Locked; Profiles = @($script:Profiles) }
    try {
        $obj | ConvertTo-Json -Depth 5 | Set-Content -Path $script:ConfigPath -Encoding UTF8 -ErrorAction Stop
    } catch {
        Show-Message "設定ファイルを保存できませんでした。`r`n$($_.Exception.Message)" 'Error'
    }
}

# ============================================================
#  IP変更（netsh）
# ============================================================
function Invoke-Netsh {
    param([switch]$IgnoreError, [Parameter(ValueFromRemainingArguments = $true)][string[]]$NetshArgs)
    $out = & netsh.exe @NetshArgs | Out-String
    if ($LASTEXITCODE -ne 0 -and -not $IgnoreError) {
        throw "netsh $($NetshArgs -join ' ')`r`n$($out.Trim())"
    }
}

function Set-IPProfile([string]$a, $p) {
    if ($p.Dhcp) {
        # 固定IP時代のゲートウェイが残らないよう、保存済みの既定ルートを消す
        Get-NetRoute -InterfaceAlias $a -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -PolicyStore PersistentStore -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue
        $ipif = Get-NetIPInterface -InterfaceAlias $a -AddressFamily IPv4 -ErrorAction Stop
        if ($ipif.Dhcp -ne 'Enabled') { Invoke-Netsh interface ipv4 set address $a dhcp }
        Invoke-Netsh -IgnoreError interface ipv4 set dnsservers $a dhcp
        return
    }

    $gw = if ($p.Gateway) { $p.Gateway } else { 'none' }
    Invoke-Netsh interface ipv4 set address $a static $p.IP $p.Mask $gw

    $dns = @($p.Dns)
    if ($dns.Count -gt 0) {
        Invoke-Netsh interface ipv4 set dnsservers $a static $dns[0] primary validate=no
        for ($i = 1; $i -lt $dns.Count; $i++) {
            Invoke-Netsh interface ipv4 add dnsservers $a $dns[$i] "index=$($i + 1)" validate=no
        }
    } else {
        Invoke-Netsh interface ipv4 set dnsservers $a static none
    }
}

# ============================================================
#  現在の設定の取得・表示
# ============================================================
function Get-NicSnapshot([string]$a) {
    $na    = Get-NetAdapter -Name $a -ErrorAction Stop
    $ipif  = Get-NetIPInterface -InterfaceAlias $a -AddressFamily IPv4 -ErrorAction SilentlyContinue
    $addr  = @(Get-NetIPAddress -InterfaceAlias $a -AddressFamily IPv4 -ErrorAction SilentlyContinue)
    $addr6 = @(Get-NetIPAddress -InterfaceAlias $a -AddressFamily IPv6 -ErrorAction SilentlyContinue)
    $gw    = @(Get-NetRoute -InterfaceAlias $a -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
               Select-Object -ExpandProperty NextHop -Unique)
    $dns   = @((Get-DnsClientServerAddress -InterfaceAlias $a -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses |
               Where-Object { $_ })
    $prof  = Get-NetConnectionProfile -InterfaceAlias $a -ErrorAction SilentlyContinue | Select-Object -First 1
    $dnsc  = Get-DnsClient -InterfaceAlias $a -ErrorAction SilentlyContinue | Select-Object -First 1
    $cfg   = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter "InterfaceIndex=$($na.ifIndex)" -ErrorAction SilentlyContinue |
             Select-Object -First 1
    [pscustomobject]@{
        Adapter = $na; IpIf = $ipif; Dhcp = ($ipif.Dhcp -eq 'Enabled')
        Addr = $addr; Addr6 = $addr6; Gateway = $gw; Dns = $dns
        Profile = $prof; DnsClient = $dnsc; Cim = $cfg
    }
}

function Find-MatchIndex($snap) {
    $ips = @($snap.Addr | ForEach-Object { $_.IPAddress })
    for ($i = 0; $i -lt $script:Profiles.Count; $i++) {
        $p = $script:Profiles[$i]
        if ($p.Dhcp -and $snap.Dhcp) { return $i }
        if ((-not $p.Dhcp) -and (-not $snap.Dhcp) -and ($ips -contains $p.IP)) { return $i }
    }
    return -1
}

function Format-Line([string]$label, [string]$value) {
    $w = 0
    foreach ($ch in $label.ToCharArray()) { if ([int]$ch -gt 255) { $w += 2 } else { $w += 1 } }
    $label + (' ' * [Math]::Max(1, 28 - $w)) + ': ' + $value
}

function Format-Lease($dt) {
    if (-not $dt) { return '(なし)' }
    try { return ([datetime]$dt).ToString('yyyy/MM/dd HH:mm:ss') } catch { return [string]$dt }
}

# 下部「ネットワーク設定の詳細」に出す行（グループ, 項目, 値）を作る
function Get-DetailRows($s, [string]$matchName) {
    $rows = New-Object System.Collections.Generic.List[object]
    $add  = { param($g, $k, $v) $rows.Add(@([string]$g, [string]$k, [string]$v)) }
    $n    = $s.Adapter

    # 接続
    $st = switch ([string]$n.Status) {
        'Up'           { '接続中' }
        'Disconnected' { '未接続（ケーブル・Wi-Fi を確認）' }
        'Disabled'     { '無効' }
        default        { [string]$n.Status }
    }
    & $add '接続' 'アダプター名' $n.Name
    & $add '接続' '説明' $n.InterfaceDescription
    & $add '接続' '状態' $st
    & $add '接続' 'リンク速度' $n.LinkSpeed
    & $add '接続' 'MACアドレス' $n.MacAddress
    if ($s.Profile) {
        $cat = switch ([string]$s.Profile.NetworkCategory) {
            'Public'              { 'パブリック' }
            'Private'             { 'プライベート' }
            'DomainAuthenticated' { 'ドメイン' }
            default               { [string]$s.Profile.NetworkCategory }
        }
        $con = switch ([string]$s.Profile.IPv4Connectivity) {
            'Internet'     { 'インターネットに接続' }
            'LocalNetwork' { 'ローカルネットワークのみ' }
            'Subnet'       { '同じサブネットのみ' }
            'NoTraffic'    { '通信なし' }
            default        { [string]$s.Profile.IPv4Connectivity }
        }
        & $add '接続' 'ネットワーク名' $s.Profile.Name
        & $add '接続' 'ネットワークの種類' $cat
        & $add '接続' 'IPv4 の接続状態' $con
    }

    # IPv4
    & $add 'IPv4' '取得方法' $(if ($s.Dhcp) { '自動（DHCP）' } else { '手動（固定IP）' })
    $v4 = @($s.Addr)
    if ($v4.Count -eq 0) { & $add 'IPv4' 'IPアドレス' '(なし)' }
    foreach ($x in $v4) {
        $label = if ($x.IPAddress -like '169.254.*') { 'IPアドレス（自動割当・取得失敗）' } else { 'IPアドレス' }
        & $add 'IPv4' $label ('{0} /{1}' -f $x.IPAddress, $x.PrefixLength)
        & $add 'IPv4' 'サブネットマスク' (ConvertTo-Mask $x.PrefixLength)
    }
    & $add 'IPv4' 'デフォルトゲートウェイ' $(if ($s.Gateway.Count) { $s.Gateway -join ', ' } else { '(なし)' })
    & $add 'IPv4' '一致するボタン' $(if ($matchName) { $matchName } else { '(なし)' })

    # DNS
    if ($s.Dns.Count -eq 0) { & $add 'DNS' 'DNSサーバー' '(なし)' }
    for ($i = 0; $i -lt $s.Dns.Count; $i++) {
        $label = if ($i -eq 0) { '優先 DNS' } elseif ($i -eq 1) { '代替 DNS' } else { "DNS $($i + 1)" }
        & $add 'DNS' $label $s.Dns[$i]
    }
    $suffix = '(なし)'
    if ($s.DnsClient -and $s.DnsClient.ConnectionSpecificSuffix) { $suffix = $s.DnsClient.ConnectionSpecificSuffix }
    elseif ($s.Cim -and $s.Cim.DNSDomain) { $suffix = $s.Cim.DNSDomain }
    & $add 'DNS' 'DNSサフィックス' $suffix

    # DHCP
    if ($s.Dhcp) {
        & $add 'DHCP' 'DHCPサーバー' $(if ($s.Cim -and $s.Cim.DHCPServer) { $s.Cim.DHCPServer } else { '(不明)' })
        & $add 'DHCP' 'リース取得日時' (Format-Lease $s.Cim.DHCPLeaseObtained)
        & $add 'DHCP' 'リース期限' (Format-Lease $s.Cim.DHCPLeaseExpires)
    }

    # IPv6
    $v6 = @($s.Addr6 | Where-Object { [string]$_.AddressState -ne 'Invalid' })
    if ($v6.Count -eq 0) { & $add 'IPv6' 'IPv6アドレス' '(なし)' }
    foreach ($x in $v6) {
        $label = if ($x.IPAddress -like 'fe80*') { 'IPv6（リンクローカル）' } else { 'IPv6アドレス' }
        & $add 'IPv6' $label ('{0} /{1}' -f $x.IPAddress, $x.PrefixLength)
    }

    # その他
    & $add 'その他' 'MTU' $(if ($s.IpIf) { "$($s.IpIf.NlMtu) バイト" } else { '(不明)' })
    & $add 'その他' 'インターフェイスメトリック' $(if ($s.IpIf) { $s.IpIf.InterfaceMetric } else { '(不明)' })
    & $add 'その他' 'インターフェイス番号' $n.ifIndex

    return , $rows
}

function Format-DetailText($rows) {
    $L = New-Object System.Collections.Generic.List[string]
    $last = ''
    foreach ($r in $rows) {
        if ($r[0] -ne $last) {
            if ($last) { $L.Add('') }
            $L.Add("【$($r[0])】")
            $last = $r[0]
        }
        $L.Add('  ' + (Format-Line $r[1] $r[2]))
    }
    $L -join "`r`n"
}

# 下部の一覧を更新（内容が変わったときだけ描き直す）
function Update-DetailList($rows, [string]$message) {
    $sig = if ($rows) { Format-DetailText $rows } else { $message }
    if ($script:DetailText -eq $sig) { return }
    $script:DetailText = $sig

    $lv.BeginUpdate()
    $lv.Items.Clear()
    $lv.Groups.Clear()
    if ($rows) {
        $groups = @{}
        foreach ($r in $rows) {
            if (-not $groups.ContainsKey($r[0])) {
                $grp = New-Object Windows.Forms.ListViewGroup($r[0], [Windows.Forms.HorizontalAlignment]::Left)
                [void]$lv.Groups.Add($grp)
                $groups[$r[0]] = $grp
            }
            $it = New-Object Windows.Forms.ListViewItem([string]$r[1])
            [void]$it.SubItems.Add([string]$r[2])
            $it.Group = $groups[$r[0]]
            if ($r[2] -like '(なし)*' -or $r[2] -like '(不明)*') { $it.ForeColor = $Clr.Gray }
            if ($r[1] -like '*取得失敗*') { $it.ForeColor = $Clr.Red }
            [void]$lv.Items.Add($it)
        }
    } else {
        $it = New-Object Windows.Forms.ListViewItem('状態')
        [void]$it.SubItems.Add($message)
        [void]$lv.Items.Add($it)
    }
    $lv.EndUpdate()
}

function Resize-DetailColumns {
    if ($lv.Columns.Count -lt 2) { return }
    $cw = $lv.ClientSize.Width - $lv.Columns[0].Width - 4
    if ($cw -gt 120) { $lv.Columns[1].Width = $cw }
}

# 画面上部の「現在の設定」表示
function Update-Header($snap, [int]$idx, [string]$errorText) {
    if ($errorText) {
        $color = $Clr.Gray; $name = '状態を取得できません'; $detail = $errorText
    } elseif ([string]$snap.Adapter.Status -ne 'Up') {
        $color = $Clr.Gray; $name = '未接続'; $detail = 'ケーブルやWi-Fiがつながっているか確認してください'
    } else {
        $x     = $snap.Addr | Where-Object { $_.PrefixOrigin -ne 'WellKnown' } | Select-Object -First 1
        $apipa = $snap.Addr | Where-Object { $_.IPAddress -like '169.254.*' } | Select-Object -First 1
        $ipText = if ($x) { "$($x.IPAddress) /$($x.PrefixLength)" } elseif ($apipa) { $apipa.IPAddress } else { 'なし' }
        $gwText = if ($snap.Gateway.Count) { $snap.Gateway[0] } else { 'なし' }
        $mode   = if ($snap.Dhcp) { '自動（DHCP）' } else { '手動（固定IP）' }
        $detail = "IPアドレス  $ipText      ゲートウェイ  $gwText      $mode      $($snap.Adapter.LinkSpeed)"

        if (-not $x) {
            $color = $Clr.Red; $name = 'IPアドレスを取得できていません'
            $detail += "`r`nDHCPサーバーから応答がない可能性があります。接続先を確認してください"
        } elseif ($idx -ge 0) {
            $color = $Clr.Green; $name = $script:Profiles[$idx].Name
            if ($script:Profiles[$idx].Memo) { $detail = "$($script:Profiles[$idx].Memo)`r`n$detail" }
        } else {
            $color = $Clr.Orange; $name = 'ボタンに登録されていない設定'
            $detail += "`r`n下の「今の設定をボタンにする」で登録できます"
        }
    }
    $pnlIndicator.BackColor = $color
    $lblNowName.ForeColor   = $color
    $lblNowName.Text        = $name
    $lblNowDetail.Text      = $detail
}

function Update-Current {
    $idx = -1; $snap = $null; $err = ''
    if (-not $script:Adapter) {
        $err = '上の「ネットワーク」で使うアダプターを選んでください'
    } else {
        try {
            $snap = Get-NicSnapshot $script:Adapter
            $idx  = Find-MatchIndex $snap
        } catch {
            $err = $_.Exception.Message
        }
    }
    $script:LastMatch = $idx
    Update-Header $snap $idx $err

    if ($snap) {
        $rows = Get-DetailRows $snap $(if ($idx -ge 0) { $script:Profiles[$idx].Name } else { '' })
        Update-DetailList $rows ''
    } else {
        Update-DetailList $null $err
    }
    Update-CardHighlight
}

function Get-CurrentAsProfile([string]$a) {
    $s = Get-NicSnapshot $a
    $x = $s.Addr | Where-Object { $_.PrefixOrigin -ne 'WellKnown' } | Select-Object -First 1
    $ip = ''; $mask = ''
    if ($x) { $ip = $x.IPAddress; $mask = ConvertTo-Mask $x.PrefixLength }
    $gw    = if ($s.Gateway.Count) { $s.Gateway[0] } else { '' }
    $title = if ($s.Dhcp) { '自動取得（DHCP）' } else { '' }
    New-Profile $title $s.Dhcp $ip $mask $gw $s.Dns "$(Get-Date -Format 'yyyy/MM/dd') に登録"
}

# ============================================================
#  ボタン（タイトル・メモ・IP）の登録／編集ダイアログ
# ============================================================
function Show-ProfileDialog($p, [string]$caption) {
    $d = New-Object Windows.Forms.Form
    $d.Text            = $caption
    $d.Font            = $UiFont
    $d.FormBorderStyle = 'FixedDialog'
    $d.MaximizeBox     = $false
    $d.MinimizeBox     = $false
    $d.ShowInTaskbar   = $false
    $d.StartPosition   = 'CenterParent'
    $d.ClientSize      = New-Object Drawing.Size(490, 500)

    # --- タイトル・メモ ---
    $grpBtn = New-Object Windows.Forms.GroupBox
    $grpBtn.Text = 'ボタンの表示'
    $grpBtn.Location = New-Object Drawing.Point(16, 10)
    $grpBtn.Size = New-Object Drawing.Size(458, 96)
    $grpBtn.Controls.Add((New-UiLabel 'タイトル' 16 28))
    $txtTitle = New-Object Windows.Forms.TextBox
    $txtTitle.Location = New-Object Drawing.Point(140, 24)
    $txtTitle.Width = 180
    $txtTitle.MaxLength = 30
    $grpBtn.Controls.Add($txtTitle)
    $grpBtn.Controls.Add((New-UiLabel '例: 社内LAN（必須）' 328 28 -Sub))
    $grpBtn.Controls.Add((New-UiLabel 'メモ' 16 62))
    $txtMemo = New-Object Windows.Forms.TextBox
    $txtMemo.Location = New-Object Drawing.Point(140, 58)
    $txtMemo.Width = 180
    $txtMemo.MaxLength = 40
    $grpBtn.Controls.Add($txtMemo)
    $grpBtn.Controls.Add((New-UiLabel '例: 3F会議室（任意）' 328 62 -Sub))
    $d.Controls.Add($grpBtn)

    # --- 取得方法 ---
    $grpMode = New-Object Windows.Forms.GroupBox
    $grpMode.Text = 'IPアドレスの決め方'
    $grpMode.Location = New-Object Drawing.Point(16, 116)
    $grpMode.Size = New-Object Drawing.Size(458, 84)
    $rbDhcp = New-Object Windows.Forms.RadioButton
    $rbDhcp.Text = '自動で取得する（DHCP）　… 普段のネットワーク向け'
    $rbDhcp.AutoSize = $true
    $rbDhcp.Location = New-Object Drawing.Point(16, 24)
    $rbStatic = New-Object Windows.Forms.RadioButton
    $rbStatic.Text = '手動で指定する（固定IP）　… 機器の設定・検証向け'
    $rbStatic.AutoSize = $true
    $rbStatic.Location = New-Object Drawing.Point(16, 52)
    $grpMode.Controls.Add($rbDhcp)
    $grpMode.Controls.Add($rbStatic)
    $d.Controls.Add($grpMode)

    # --- 手動設定 ---
    $grpS = New-Object Windows.Forms.GroupBox
    $grpS.Text = '手動で指定する内容'
    $grpS.Location = New-Object Drawing.Point(16, 210)
    $grpS.Size = New-Object Drawing.Size(458, 222)
    $fields = @{}
    $rows = @(
        @('IP',      'IPアドレス',       28,  '例: 192.168.1.10'),
        @('Mask',    'サブネットマスク', 64,  '「24」だけでもOK'),
        @('Gateway', 'ゲートウェイ',     100, '空欄可'),
        @('Dns1',    '優先 DNS',         136, '空欄可'),
        @('Dns2',    '代替 DNS',         172, '空欄可')
    )
    foreach ($r in $rows) {
        $grpS.Controls.Add((New-UiLabel $r[1] 16 ($r[2] + 4)))
        if ($r[0] -eq 'Mask') {
            $c = New-Object Windows.Forms.ComboBox
            $c.DropDownStyle = 'DropDown'
            $c.Items.AddRange([object[]]@(
                '255.255.255.0 (/24)', '255.255.0.0 (/16)', '255.0.0.0 (/8)',
                '255.255.255.128 (/25)', '255.255.255.192 (/26)', '255.255.255.240 (/28)', '255.255.255.252 (/30)'))
        } else {
            $c = New-Object Windows.Forms.TextBox
        }
        $c.Location = New-Object Drawing.Point(140, $r[2])
        $c.Width = 180
        $grpS.Controls.Add($c)
        $grpS.Controls.Add((New-UiLabel $r[3] 328 ($r[2] + 4) -Sub))
        $fields[$r[0]] = $c
    }
    $d.Controls.Add($grpS)

    # --- 保存／キャンセル ---
    $ok = New-Object Windows.Forms.Button
    $ok.Text = '保存'
    $ok.Font = $UiBold
    $ok.Location = New-Object Drawing.Point(276, 448)
    $ok.Size = New-Object Drawing.Size(94, 38)
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'キャンセル'
    $cancel.Location = New-Object Drawing.Point(380, 448)
    $cancel.Size = New-Object Drawing.Size(94, 38)
    $cancel.DialogResult = [Windows.Forms.DialogResult]::Cancel
    $d.Controls.Add($ok)
    $d.Controls.Add($cancel)
    $d.AcceptButton = $ok
    $d.CancelButton = $cancel

    # --- 初期値 ---
    if ($p) {
        $txtTitle.Text = $p.Name
        $txtMemo.Text  = $p.Memo
        if ($p.Dhcp) { $rbDhcp.Checked = $true } else { $rbStatic.Checked = $true }
        $fields['IP'].Text      = $p.IP
        $fields['Mask'].Text    = $(if (Test-Mask $p.Mask) { "$($p.Mask) (/$(ConvertTo-PrefixLength $p.Mask))" } else { $p.Mask })
        $fields['Gateway'].Text = $p.Gateway
        $dns = @($p.Dns)
        if ($dns.Count -ge 1) { $fields['Dns1'].Text = $dns[0] }
        if ($dns.Count -ge 2) { $fields['Dns2'].Text = $dns[1] }
    } else {
        $rbStatic.Checked = $true
        $fields['Mask'].Text = '255.255.255.0 (/24)'
    }

    $toggle = { $grpS.Enabled = $rbStatic.Checked }
    $rbStatic.Add_CheckedChanged($toggle)
    & $toggle

    $ok.Add_Click({
        $txtTitle.BackColor = [Drawing.SystemColors]::Window
        foreach ($c in $fields.Values) { $c.BackColor = [Drawing.SystemColors]::Window }
        $err = @(); $bad = @()

        $title  = $txtTitle.Text.Trim()
        $memo   = $txtMemo.Text.Trim()
        $ip     = $fields['IP'].Text.Trim()
        $maskIn = (($fields['Mask'].Text.Trim() -split '\s+')[0]).TrimStart('/')
        $mask   = if ($maskIn -match '^\d{1,2}$' -and [int]$maskIn -le 32) { ConvertTo-Mask ([int]$maskIn) } else { $maskIn }
        $gw     = $fields['Gateway'].Text.Trim()
        $dns1   = $fields['Dns1'].Text.Trim()
        $dns2   = $fields['Dns2'].Text.Trim()

        if (-not $title) { $err += 'ボタンのタイトルを入力してください'; $bad += $txtTitle }
        if ($rbStatic.Checked) {
            if (-not (Test-IPv4 $ip))              { $err += 'IPアドレスの形式が正しくありません（例: 192.168.1.10）'; $bad += $fields['IP'] }
            if (-not (Test-Mask $mask))            { $err += 'サブネットマスクが正しくありません（例: 255.255.255.0 または 24）'; $bad += $fields['Mask'] }
            if ($gw   -and -not (Test-IPv4 $gw))   { $err += 'ゲートウェイの形式が正しくありません'; $bad += $fields['Gateway'] }
            if ($dns1 -and -not (Test-IPv4 $dns1)) { $err += '優先 DNS の形式が正しくありません'; $bad += $fields['Dns1'] }
            if ($dns2 -and -not (Test-IPv4 $dns2)) { $err += '代替 DNS の形式が正しくありません'; $bad += $fields['Dns2'] }
        }
        if ($err.Count -gt 0) {
            foreach ($b in $bad) { $b.BackColor = $Clr.RedBg }
            Show-Message ($err -join "`r`n") 'Warning'
            [void]$bad[0].Focus()
            return
        }

        if ($rbStatic.Checked -and $gw -and -not (Test-SameSubnet $ip $gw $mask)) {
            $r = [Windows.Forms.MessageBox]::Show(
                "ゲートウェイ $gw は、IPアドレス $ip /$(ConvertTo-PrefixLength $mask) と同じネットワークにありません。`r`nこのまま保存しますか？",
                'IP切替ツール', [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Warning)
            if ($r -ne [Windows.Forms.DialogResult]::Yes) {
                $fields['Gateway'].BackColor = $Clr.OrangeBg
                [void]$fields['Gateway'].Focus()
                return
            }
        }

        # DHCP のときは、手動欄に残っている不正な値は保存しない
        if ($rbDhcp.Checked) {
            if (-not (Test-IPv4 $ip))   { $ip = '' }
            if (-not (Test-Mask $mask)) { $mask = '' }
            if (-not (Test-IPv4 $gw))   { $gw = '' }
            if (-not (Test-IPv4 $dns1)) { $dns1 = '' }
            if (-not (Test-IPv4 $dns2)) { $dns2 = '' }
        }

        $d.Tag = New-Profile $title $rbDhcp.Checked $ip $mask $gw @($dns1, $dns2) $memo
        $d.DialogResult = [Windows.Forms.DialogResult]::OK
    })

    $result = $d.ShowDialog($form)
    $value  = $d.Tag
    $d.Dispose()
    if ($result -eq [Windows.Forms.DialogResult]::OK) { return $value }
    return $null
}

# ============================================================
#  ボタン操作
# ============================================================
function Invoke-ApplyProfile([int]$i) {
    $p = $script:Profiles[$i]
    if ($script:Locked) {
        [System.Media.SystemSounds]::Beep.Play()
        Set-Status "ロック中のため「$($p.Name)」に切り替えませんでした。切り替えるときは右上の「ロック中」ボタンを押して解除してください" 'warn'
        return
    }
    if (-not (Confirm-Admin)) { return }
    if (-not $script:Adapter) { Show-Message '上の「ネットワーク」で使うアダプターを選んでください' 'Warning'; return }

    $form.UseWaitCursor = $true
    $form.Enabled = $false
    Set-Status "「$($p.Name)」に切り替えています…（数秒かかります）" 'info'
    [Windows.Forms.Application]::DoEvents()
    try {
        Set-IPProfile $script:Adapter $p
        Start-Sleep -Seconds $(if ($p.Dhcp) { 4 } else { 2 })
        Update-Current
        if ($script:LastMatch -eq $i) {
            Set-Status "✔ 「$($p.Name)」に切り替えました（$(Get-Date -Format 'HH:mm:ss')）" 'ok'
        } else {
            Set-Status "「$($p.Name)」の設定を送りましたが、まだ反映されていないようです。数秒後に「最新の状態に更新」を押してください" 'warn'
        }
    } catch {
        Set-Status "✖ 「$($p.Name)」への切り替えに失敗しました" 'error'
        Show-Message "切り替えに失敗しました。`r`n`r`n$($_.Exception.Message)" 'Error'
    } finally {
        $form.Enabled = $true
        $form.UseWaitCursor = $false
        Update-Current
    }
}

function Invoke-ProfileAction([int]$i, [string]$action) {
    $p = $script:Profiles[$i]
    if ($action -ne 'apply' -and -not (Confirm-Admin)) { return }
    switch ($action) {
        'apply' { Invoke-ApplyProfile $i; return }
        'edit' {
            $n = Show-ProfileDialog $p "「$($p.Name)」を編集"
            if (-not $n) { return }
            $script:Profiles[$i] = $n
            Set-Status "「$($n.Name)」を保存しました" 'ok'
        }
        'copy' {
            $script:Profiles.Insert($i + 1, (New-Profile "$($p.Name) のコピー" $p.Dhcp $p.IP $p.Mask $p.Gateway $p.Dns $p.Memo))
            Set-Status "「$($p.Name)」を複製しました" 'ok'
        }
        'up' {
            if ($i -le 0) { return }
            $script:Profiles.RemoveAt($i)
            $script:Profiles.Insert($i - 1, $p)
        }
        'down' {
            if ($i -ge $script:Profiles.Count - 1) { return }
            $script:Profiles.RemoveAt($i)
            $script:Profiles.Insert($i + 1, $p)
        }
        'delete' {
            $r = [Windows.Forms.MessageBox]::Show("ボタン「$($p.Name)」を削除しますか？", 'IP切替ツール',
                [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Question)
            if ($r -ne [Windows.Forms.DialogResult]::Yes) { return }
            $script:Profiles.RemoveAt($i)
            Set-Status "「$($p.Name)」を削除しました" 'info'
        }
    }
    Export-Config
    Update-ProfileButtons
    Update-Current
}

function Add-NewProfile($p) {
    if (-not $p) { return }
    [void]$script:Profiles.Add($p)
    Export-Config
    Update-ProfileButtons
    Update-Current
    Set-Status "ボタン「$($p.Name)」を追加しました" 'ok'
}

function New-ProfileMenu([int]$i) {
    $m = New-Object Windows.Forms.ContextMenuStrip
    $m.Font = $UiFont
    $defs = @(
        @('この設定に切り替える', 'apply'),
        @('編集（タイトル・IP）...', 'edit'),
        @('複製',                 'copy'),
        @('上へ移動',             'up'),
        @('下へ移動',             'down'),
        @('削除',                 'delete')
    )
    foreach ($def in $defs) {
        if ($def[1] -in @('edit', 'up', 'delete')) {
            [void]$m.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
        }
        $it = New-Object Windows.Forms.ToolStripMenuItem($def[0])
        $it.Tag = "$i|$($def[1])"
        $it.Add_Click({
            $parts = ([string]$this.Tag).Split('|')
            Invoke-ProfileAction ([int]$parts[0]) $parts[1]
        })
        [void]$m.Items.Add($it)
    }
    return $m
}

# ボタン本体の描画（タイトルを大きく、メモとIPを小さく）
$PaintCard = {
    param($sender, $e)
    $i = [int]$sender.Tag
    if ($i -lt 0 -or $i -ge $script:Profiles.Count) { return }
    $p      = $script:Profiles[$i]
    $active = ($i -eq $script:LastMatch)
    $g      = $e.Graphics
    $w      = $sender.Width - 24
    $flags  = [Windows.Forms.TextFormatFlags]::EndEllipsis -bor [Windows.Forms.TextFormatFlags]::NoPrefix

    $title = if ($active) { "● $($p.Name)" } else { $p.Name }
    $tc    = if ($active) { $Clr.GreenDark } else { $Clr.Text }
    [Windows.Forms.TextRenderer]::DrawText($g, $title, $TitleFont, (New-Object Drawing.Rectangle(14, 8, ($w - 70), 26)), $tc, $flags)

    if ($active) {
        [Windows.Forms.TextRenderer]::DrawText($g, '使用中', $SmallFont,
            (New-Object Drawing.Rectangle(($sender.Width - 70), 11, 60, 20)), $Clr.GreenDark, $flags)
    }

    $y = 36
    if ($p.Memo) {
        [Windows.Forms.TextRenderer]::DrawText($g, $p.Memo, $SmallFont, (New-Object Drawing.Rectangle(16, $y, $w, 20)), $Clr.SubText, $flags)
        $y += 20
    }
    [Windows.Forms.TextRenderer]::DrawText($g, (Get-ProfileSubText $p), $SmallFont, (New-Object Drawing.Rectangle(16, $y, $w, 20)), $Clr.SubText, $flags)
}

function New-ProfileCard([int]$i, $p) {
    $h = if ($p.Memo) { 84 } else { 66 }

    $card = New-Object Windows.Forms.Panel
    $card.Size   = New-Object Drawing.Size(300, $h)
    $card.Margin = New-Object Windows.Forms.Padding(4, 4, 4, 6)

    $main = New-Object Windows.Forms.Button
    $main.Name      = 'main'
    $main.Dock      = 'Fill'
    $main.FlatStyle = 'Flat'
    $main.FlatAppearance.BorderColor = $Clr.Border
    $main.BackColor = $Clr.White
    $main.Text      = ''
    $main.Tag       = $i
    $main.Cursor    = $(if ($script:Locked) { [Windows.Forms.Cursors]::No } else { [Windows.Forms.Cursors]::Hand })
    $main.ContextMenuStrip = New-ProfileMenu $i
    $main.Add_Paint($PaintCard)
    $main.Add_Click({ Invoke-ApplyProfile ([int]$this.Tag) })
    $script:Tip.SetToolTip($main, (Get-ProfileSummary $p))

    $edit = New-Object Windows.Forms.Button
    $edit.Dock      = 'Right'
    $edit.Width     = 62
    $edit.Text      = "編集`r`n▼"
    $edit.Font      = $SmallFont
    $edit.FlatStyle = 'Flat'
    $edit.FlatAppearance.BorderColor = $Clr.Border
    $edit.BackColor = $Clr.GrayBg
    $edit.Tag       = $i
    $edit.Add_Click({
        $m = New-ProfileMenu ([int]$this.Tag)
        $m.Show($this, 0, $this.Height)
    })
    $script:Tip.SetToolTip($edit, 'タイトル・IPの編集、複製、並べ替え、削除')

    $card.Controls.Add($main)
    $card.Controls.Add($edit)
    $main.BringToFront()     # Fill を最後にレイアウトさせる
    return $card
}

function Update-ProfileButtons {
    $flow.SuspendLayout()
    $flow.Controls.Clear()
    for ($i = 0; $i -lt $script:Profiles.Count; $i++) {
        $flow.Controls.Add((New-ProfileCard $i $script:Profiles[$i]))
    }
    if ($script:Profiles.Count -eq 0) {
        $l = New-UiLabel '下の「＋ 新しいボタンを追加」から登録してください' 8 8 -Sub
        $flow.Controls.Add($l)
    }
    $flow.ResumeLayout()
}

function Update-CardHighlight {
    foreach ($card in @($flow.Controls)) {
        if (-not ($card -is [Windows.Forms.Panel])) { continue }
        $main = $card.Controls['main']
        if ($null -eq $main) { continue }
        if ([int]$main.Tag -eq $script:LastMatch) {
            $main.BackColor = $Clr.GreenBg
            $main.FlatAppearance.BorderColor = $Clr.Green
        } else {
            $main.BackColor = $(if ($script:Locked) { $Clr.FormBg } else { $Clr.White })
            $main.FlatAppearance.BorderColor = $Clr.Border
        }
        $main.Invalidate()
    }
}

# ============================================================
#  切り替えのロック
# ============================================================
function Update-LockUi {
    if ($script:Locked) {
        $btnLock.Text      = 'ロック中（切替できません）'
        $btnLock.BackColor = $Clr.OrangeBg
        $btnLock.ForeColor = [Drawing.Color]::FromArgb(120, 70, 0)
        $btnLock.FlatAppearance.BorderColor = $Clr.Orange
        $grpP.Text = '切り替えボタン（ロック中：右上のボタンで解除すると切り替えできます）'
        $script:Tip.SetToolTip($btnLock, '押すとロックを解除して、IP を切り替えられるようにします')
    } else {
        $btnLock.Text      = 'ロック解除中（切替できます）'
        $btnLock.BackColor = $Clr.GreenBg
        $btnLock.ForeColor = $Clr.GreenDark
        $btnLock.FlatAppearance.BorderColor = $Clr.Green
        $grpP.Text = '切り替えボタン（押すとすぐ切り替わります）'
        $script:Tip.SetToolTip($btnLock, '押すとロックして、誤って IP を切り替えないようにします')
    }
}

function Switch-Lock {
    $script:Locked = -not $script:Locked
    Export-Config
    Update-LockUi
    Update-ProfileButtons
    Update-Current
    if ($script:Locked) {
        Set-Status 'ロックしました。IP の切り替えはできません（ボタンの登録・編集はできます）' 'info'
    } else {
        Set-Status 'ロックを解除しました。ボタンを押すと IP が切り替わります。作業が終わったらロックしてください' 'warn'
    }
}

# ============================================================
#  アダプター選択
# ============================================================
function Get-AdapterLabel($na) {
    $st = switch ([string]$na.Status) {
        'Up'           { '接続中' }
        'Disconnected' { '未接続' }
        'Disabled'     { '無効' }
        default        { [string]$na.Status }
    }
    "$($na.Name)（$st）  $($na.InterfaceDescription)"
}

function Update-AdapterList {
    $prev = $script:Adapter
    $script:Loading = $true
    $cmb.Items.Clear()
    $all = @(Get-NetAdapter -ErrorAction SilentlyContinue | Sort-Object Name)
    $script:AdapterNames = @($all | ForEach-Object { $_.Name })
    foreach ($na in $all) { [void]$cmb.Items.Add((Get-AdapterLabel $na)) }

    $idx = -1
    if ($prev) { $idx = [Array]::IndexOf($script:AdapterNames, $prev) }
    if ($idx -lt 0) {
        for ($k = 0; $k -lt $all.Count; $k++) { if ([string]$all[$k].Status -eq 'Up') { $idx = $k; break } }
    }
    if ($idx -lt 0 -and $all.Count -gt 0) { $idx = 0 }
    if ($idx -ge 0) { $cmb.SelectedIndex = $idx } else { $script:Adapter = '' }
    $script:Loading = $false
}

function Update-Badge {
    if ($script:IsAdmin) {
        $lblBadge.Text      = '管理者モード'
        $lblBadge.BackColor = $Clr.GreenBg
        $lblBadge.ForeColor = $Clr.GreenDark
        $lblBadge.Cursor    = [Windows.Forms.Cursors]::Default
    } else {
        $lblBadge.Text      = '閲覧のみ ▶ 管理者で開く'
        $lblBadge.BackColor = $Clr.OrangeBg
        $lblBadge.ForeColor = [Drawing.Color]::FromArgb(120, 70, 0)
        $lblBadge.Cursor    = [Windows.Forms.Cursors]::Hand
    }
}

# ============================================================
#  メイン画面
# ============================================================
$W = 900
$form = New-Object Windows.Forms.Form
$form.Text          = 'IP切替ツール'
$form.Font          = $UiFont
$form.StartPosition = 'CenterScreen'
$H = 760
$wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
if ($wa.Height -lt ($H + 60)) { $H = [Math]::Max(560, $wa.Height - 60) }   # 小さい画面では縮める
$form.ClientSize    = New-Object Drawing.Size($W, $H)
$form.MinimumSize   = New-Object Drawing.Size(800, 600)
$form.BackColor     = $Clr.FormBg

$script:Tip = New-Object Windows.Forms.ToolTip
$script:Tip.AutoPopDelay = 15000
$script:Tip.InitialDelay = 400

# --- ヘッダー（現在の設定を大きく表示） ---
$header = New-Object Windows.Forms.Panel
$header.Dock      = 'Top'
$header.Height    = 156
$header.Width     = $W
$header.BackColor = $Clr.White

$lblNet = New-UiLabel 'ネットワーク' 16 15

$cmb = New-Object Windows.Forms.ComboBox
$cmb.DropDownStyle = 'DropDownList'
$cmb.Location      = New-Object Drawing.Point(110, 11)
$cmb.Width         = 340
$cmb.DropDownWidth = 560

$btnRefresh = New-Object Windows.Forms.Button
$btnRefresh.Text     = '最新の状態に更新'
$btnRefresh.Location = New-Object Drawing.Point(460, 9)
$btnRefresh.Size     = New-Object Drawing.Size(150, 32)

$lblBadge = New-Object Windows.Forms.Label
$lblBadge.AutoSize  = $false
$lblBadge.Size      = New-Object Drawing.Size(210, 26)
$lblBadge.Location  = New-Object Drawing.Point(($W - 226), 50)

$btnLock = New-Object Windows.Forms.Button
$btnLock.Size      = New-Object Drawing.Size(210, 34)
$btnLock.Location  = New-Object Drawing.Point(($W - 226), 9)
$btnLock.Anchor    = 'Top, Right'
$btnLock.Font      = $UiBold
$btnLock.FlatStyle = 'Flat'
$btnLock.FlatAppearance.BorderSize = 2
$lblBadge.Anchor    = 'Top, Right'
$lblBadge.TextAlign = 'MiddleCenter'
$lblBadge.Font      = $UiBold

$pnlIndicator = New-Object Windows.Forms.Panel
$pnlIndicator.Location = New-Object Drawing.Point(16, 54)
$pnlIndicator.Size     = New-Object Drawing.Size(8, 88)

$lblNowCap = New-UiLabel '現在の設定' 34 52 -Sub

$lblNowName = New-Object Windows.Forms.Label
$lblNowName.AutoSize = $true
$lblNowName.Font     = $BigFont
$lblNowName.Location = New-Object Drawing.Point(30, 68)

$lblNowDetail = New-Object Windows.Forms.Label
$lblNowDetail.AutoSize    = $true
$lblNowDetail.ForeColor   = $Clr.SubText
$lblNowDetail.Location    = New-Object Drawing.Point(34, 104)
$lblNowDetail.MaximumSize = New-Object Drawing.Size(($W - 60), 0)

$headerLine = New-Object Windows.Forms.Panel
$headerLine.Dock      = 'Bottom'
$headerLine.Height    = 1
$headerLine.BackColor = $Clr.Border

$header.Controls.AddRange(@($lblNet, $cmb, $btnRefresh, $btnLock, $lblBadge, $pnlIndicator, $lblNowCap, $lblNowName, $lblNowDetail, $headerLine))

# --- 中央：上＝切り替えボタン、下＝ネットワーク設定の詳細（境目はドラッグで調整可） ---
$split = New-Object Windows.Forms.SplitContainer
$split.Orientation      = 'Horizontal'
$split.Size             = New-Object Drawing.Size($W, 500)
$split.SplitterWidth    = 6
$split.Panel1MinSize    = 110
$split.Panel2MinSize    = 110
$split.SplitterDistance = 236
$split.FixedPanel       = 'Panel2'
$split.Dock             = 'Fill'
$split.Panel1.Padding   = New-Object Windows.Forms.Padding(12, 10, 12, 2)
$split.Panel2.Padding   = New-Object Windows.Forms.Padding(12, 2, 12, 4)

$grpP = New-Object Windows.Forms.GroupBox
$grpP.Text = '切り替えボタン（押すとすぐ切り替わります）'
$grpP.Dock = 'Fill'

$flow = New-Object Windows.Forms.FlowLayoutPanel
$flow.Dock          = 'Fill'
$flow.FlowDirection = 'LeftToRight'
$flow.WrapContents  = $true
$flow.AutoScroll    = $true
$flow.Padding       = New-Object Windows.Forms.Padding(4)
$grpP.Controls.Add($flow)
$split.Panel1.Controls.Add($grpP)

$grpD = New-Object Windows.Forms.GroupBox
$grpD.Text = 'ネットワーク設定の詳細（行をダブルクリックで値をコピー）'
$grpD.Dock = 'Fill'

$lv = New-Object Windows.Forms.ListView
$lv.View          = 'Details'
$lv.FullRowSelect = $true
$lv.MultiSelect   = $false
$lv.HideSelection = $false
$lv.ShowGroups    = $true
$lv.HeaderStyle   = 'Nonclickable'
$lv.Dock          = 'Fill'
[void]$lv.Columns.Add('項目', 230)
[void]$lv.Columns.Add('値', 560)
$grpD.Controls.Add($lv)
$split.Panel2.Controls.Add($grpD)

# --- 下：操作ボタン ---
$pnlActions = New-Object Windows.Forms.Panel
$pnlActions.Dock   = 'Bottom'
$pnlActions.Height = 62
$pnlActions.Width  = $W

$btnAdd = New-Object Windows.Forms.Button
$btnAdd.Text     = '＋ 新しいボタンを追加'
$btnAdd.Font     = $UiBold
$btnAdd.Location = New-Object Drawing.Point(12, 12)
$btnAdd.Size     = New-Object Drawing.Size(200, 40)

$btnCapture = New-Object Windows.Forms.Button
$btnCapture.Text     = '今の設定をボタンにする'
$btnCapture.Location = New-Object Drawing.Point(222, 12)
$btnCapture.Size     = New-Object Drawing.Size(200, 40)

$btnToggle = New-Object Windows.Forms.Button
$btnToggle.Text     = '詳細を隠す ▼'
$btnToggle.Location = New-Object Drawing.Point(($W - 342), 12)
$btnToggle.Size     = New-Object Drawing.Size(140, 40)
$btnToggle.Anchor   = 'Top, Right'

$btnCopy = New-Object Windows.Forms.Button
$btnCopy.Text     = '詳細をまとめてコピー'
$btnCopy.Location = New-Object Drawing.Point(($W - 192), 12)
$btnCopy.Size     = New-Object Drawing.Size(180, 40)
$btnCopy.Anchor   = 'Top, Right'

$pnlActions.Controls.AddRange(@($btnAdd, $btnCapture, $btnToggle, $btnCopy))
$script:Tip.SetToolTip($btnCopy, 'ネットワーク設定の詳細をテキストでコピーします（問い合わせ時の貼り付け用）')

$script:Tip.SetToolTip($btnAdd, 'タイトルとIP設定を入力して、切り替えボタンを1つ追加します')
$script:Tip.SetToolTip($btnCapture, '今つながっているIP設定を、そのままボタンとして登録します')
$script:Tip.SetToolTip($btnRefresh, 'ネットワークの一覧と現在の設定を読み直します')
$script:Tip.SetToolTip($btnToggle, '下のネットワーク設定の詳細を表示／非表示にします')

# --- 最下段：メッセージ帯 ---
$banner = New-Object Windows.Forms.Panel
$banner.Dock   = 'Bottom'
$banner.Height = 40

$lblBanner = New-Object Windows.Forms.Label
$lblBanner.Dock      = 'Fill'
$lblBanner.TextAlign = 'MiddleLeft'
$lblBanner.Padding   = New-Object Windows.Forms.Padding(14, 0, 0, 0)
$banner.Controls.Add($lblBanner)

# Dock の並び：ヘッダー → メッセージ帯 → 操作ボタン → 中央（残り全部）
$form.Controls.AddRange(@($split, $pnlActions, $banner, $header))
$pnlActions.SendToBack()
$banner.SendToBack()
$header.SendToBack()
$split.BringToFront()

# ---------- イベント ----------
$cmb.Add_SelectedIndexChanged({
    $k = $cmb.SelectedIndex
    if ($k -lt 0 -or $k -ge $script:AdapterNames.Count) { return }
    $script:Adapter = $script:AdapterNames[$k]
    if (-not $script:Loading) { Export-Config }
    Update-Current
})

$btnRefresh.Add_Click({
    Update-AdapterList
    Update-Current
    Set-Status "最新の状態に更新しました（$(Get-Date -Format 'HH:mm:ss')）" 'info'
})

$lblBadge.Add_Click({ if (-not $script:IsAdmin) { [void](Confirm-Admin) } })

$btnLock.Add_Click({ Switch-Lock })

$btnCopy.Add_Click({
    if ($script:DetailText) {
        [Windows.Forms.Clipboard]::SetText($script:DetailText)
        Set-Status 'ネットワーク設定の詳細をクリップボードにコピーしました' 'info'
    }
})

$btnToggle.Add_Click({
    $split.Panel2Collapsed = -not $split.Panel2Collapsed
    $btnToggle.Text = if ($split.Panel2Collapsed) { '詳細を表示 ▲' } else { '詳細を隠す ▼' }
})

$lv.Add_DoubleClick({
    if ($lv.SelectedItems.Count -eq 0) { return }
    $it = $lv.SelectedItems[0]
    $v  = $it.SubItems[1].Text
    if ($v) {
        [Windows.Forms.Clipboard]::SetText($v)
        Set-Status "「$($it.Text)」の値をコピーしました： $v" 'info'
    }
})

$lv.Add_Resize({ Resize-DetailColumns })

$btnAdd.Add_Click({
    if (-not (Confirm-Admin)) { return }
    Add-NewProfile (Show-ProfileDialog $null '新しいボタンを追加')
})

$btnCapture.Add_Click({
    if (-not (Confirm-Admin)) { return }
    if (-not $script:Adapter) { Show-Message '上の「ネットワーク」で使うアダプターを選んでください' 'Warning'; return }
    try { $c = Get-CurrentAsProfile $script:Adapter }
    catch { Show-Message "現在の設定を取得できませんでした。`r`n$($_.Exception.Message)" 'Error'; return }
    Add-NewProfile (Show-ProfileDialog $c '今の設定をボタンにする（タイトルを付けてください）')
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 10000
$timer.Add_Tick({ Update-Current })
$form.Add_Shown({ Resize-DetailColumns; $timer.Start() })
$form.Add_FormClosed({ $timer.Stop() })

# ---------- 起動 ----------
# 画面を出さずに落ちると原因が分からないので、起動時の想定外エラーはダイアログで出す
try {
    Update-Badge
    Import-Config
    Update-LockUi
    Update-ProfileButtons
    Update-AdapterList
    Update-Current
    if (-not (Test-Path $script:ConfigPath)) { Export-Config }

    if (-not $script:IsAdmin) {
        Set-Status '閲覧のみモードです。切り替えるには右上の「閲覧のみ ▶ 管理者で開く」を押してください' 'warn'
    } elseif (Test-UnsafeLocation) {
        Set-Status '※ このスクリプトは一般ユーザーでも書き換えできる場所にあります。C:\Program Files\IPSwitcher への移動を推奨します' 'warn'
    } elseif ($script:Locked) {
        Set-Status 'ロック中です。IP を切り替えるときは、右上の「ロック中」ボタンを押して解除してください' 'info'
    } else {
        Set-Status 'ボタンを押すと、その設定に切り替わります。変更・削除は各ボタン右の「編集 ▼」から' 'info'
    }

    [void]$form.ShowDialog()
} catch {
    [void][Windows.Forms.MessageBox]::Show("予期しないエラーで終了します。`r`n`r`n$($_.Exception.Message)",
        'IP切替ツール', [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Error)
}
