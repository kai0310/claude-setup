# Claude Code の設定・スキル・エージェント・プラグイン・MCP を 1 コマンドで入れる（Windows 用）。
#
#   irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1 | iex
#
# オプションを付けるとき（irm | iex では渡せないので、スクリプトブロックにして呼ぶ）:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1))) -DryRun
#
# Windows PowerShell 5.1 でも動くように書く（?? や三項演算子、ConvertFrom-Json -AsHashtable は使わない）。
# irm | iex で流されるので exit は使わない（PowerShell の窓ごと閉じてしまう）。止めるときは throw する。
param(
  [switch]$DryRun,     # 何が変わるかを表示するだけで、何も書き換えない
  [switch]$NoWinget,   # winget で依存ツール（Git・jq・uv・Poppler）を入れない
  [switch]$NoClaude,   # Claude Code 本体が無くても入れない
  [switch]$NoPlugins,  # プラグインを入れない
  [switch]$NoMcp,      # MCP サーバーを入れない
  [string]$ConfigDir,  # 入れる先（既定 ~/.claude）。~/.claude 以外なら権限・Remote Control・テーマだけを入れる
  [string]$Model,      # settings.json の model をこれにする
  [string]$Name,       # ~/.local/bin に、ConfigDir の設定で claude を開くコマンド（NAME.cmd）を作る
  [switch]$Help,
  [string]$Source      # 内部用: 取得済みのリポジトリの場所
)

# irm | iex では呼び出し元のセッションで動くので、最後に元に戻す
$script:OldErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Stop'
$script:BoundParams = @{}
foreach ($k in $PSBoundParameters.Keys) { $script:BoundParams[$k] = $PSBoundParameters[$k] }
$script:ExtraArgs = @($args)

function Show-Usage {
  @'
Claude Code の設定一式を入れる（何度流しても同じ結果になる）

  irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1 | iex
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/kai0310/claude-setup/main/install.ps1))) -DryRun

オプション
  -DryRun       何が変わるかを表示するだけで、何も書き換えない
  -NoWinget     winget で依存ツール（Git・jq・uv・Poppler）を入れない
  -NoClaude     Claude Code 本体が無くても入れない
  -NoPlugins    プラグインを入れない
  -NoMcp        MCP サーバーを入れない
  -Help         これを表示する

別の設定ディレクトリ（CLAUDE_CONFIG_DIR）を使う起動のしかたを作る
  -ConfigDir DIR  DIR に入れる（~/.claude 以外のとき、権限・Remote Control・テーマの設定だけを入れる。
                  スキル・エージェント・プラグイン・MCP は入れない）
  -Model MODEL    settings.json の model をこれにする
  -Name NAME      ~/.local/bin/NAME.cmd に、DIR の設定で claude を開くコマンドを作る（-ConfigDir と併用）

macOS 専用のもの（Ghostty 連携のセッション系スキル・pdf-cover・devshare・横断タスク台帳）は入れない。
上書き・削除するファイルは ~/.claude/backups/claude-setup-<日時>/ に退避する。

環境変数
  CLAUDE_SETUP_REPO  取得元の GitHub リポジトリ（既定 kai0310/claude-setup）
  CLAUDE_SETUP_REF   ブランチ・タグ（既定 main）
'@ | Write-Host
}

# ----------------------------------------
# 共通
# ----------------------------------------

$script:IsWin = ($env:OS -eq 'Windows_NT')
$script:UserHome = if ($script:IsWin) { $env:USERPROFILE } else { $env:HOME }
$script:BinDir = Join-Path $script:UserHome '.local\bin'
# home/ のうち macOS 専用で入れないもの（home/ からの相対パスの先頭）
$script:MacOnly = @('bin/', 'skills/new-session/', 'skills/restore-session/', 'skills/devshare/', 'skills/pdf-cover/')
# tools/bin のうち Windows でも動くもの（uv の単体スクリプト。Git Bash から呼ばれる）
$script:Tools = @('pdf-stamp')
# winget で入れるもの: 確かめるコマンド = パッケージ ID
$script:WingetDeps = [ordered]@{ git = 'Git.Git'; jq = 'jqlang.jq'; uv = 'astral-sh.uv'; pdftoppm = 'oschwartz10612.Poppler' }
# ~/.claude 以外に入れるときに settings.base.json から入れるキー
$script:ProfileKeys = @('skipDangerousModePermissionPrompt', 'remoteControlAtStartup', 'theme')

$script:Todo = New-Object System.Collections.Generic.List[string]
$script:Installed = New-Object System.Collections.Generic.List[string]
$script:Utf8 = New-Object System.Text.UTF8Encoding $false

function Info([string]$m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Warn([string]$m) { Write-Host "注意: $m" -ForegroundColor Yellow }
function Die([string]$m) { throw "エラー: $m" }
function Short([string]$p) {
  if ($p.StartsWith($script:UserHome, [StringComparison]::OrdinalIgnoreCase)) { return '~' + $p.Substring($script:UserHome.Length) }
  return $p
}
function Expand-Home([string]$p) {
  if ($p -eq '~') { return $script:UserHome }
  if ($p -match '^~[\\/]') { return Join-Path $script:UserHome $p.Substring(2) }
  return $p
}

# 外部コマンドを呼ぶ。Windows PowerShell 5.1 は Stop のままだと標準エラー出力を例外にしてしまうので Continue で呼ぶ
function Invoke-Native {
  param([string]$Exe, [string[]]$Arguments, [switch]$Quiet)
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    if ($Quiet) { & $Exe @Arguments *> $null } else { & $Exe @Arguments }
    return $LASTEXITCODE
  } finally { $ErrorActionPreference = $old }
}
function Get-NativeOutput {
  param([string]$Exe, [string[]]$Arguments)
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { return (& $Exe @Arguments 2>$null | Out-String) } finally { $ErrorActionPreference = $old }
}
# 書き換えを伴う外部コマンド。-DryRun のときは表示だけして成功扱い
function Act {
  param([string]$Exe, [string[]]$Arguments)
  if ($DryRun) { Write-Host "  （試行）$Exe $($Arguments -join ' ')"; return $true }
  return ((Invoke-Native -Exe $Exe -Arguments $Arguments -Quiet) -eq 0)
}

function Read-Text([string]$p) { return [IO.File]::ReadAllText($p, $script:Utf8) }
function Write-Text([string]$p, [string]$s) { [IO.File]::WriteAllText($p, $s, $script:Utf8) }
function New-Dir([string]$p) { if (-not (Test-Path -LiteralPath $p)) { [void](New-Item -ItemType Directory -Force -Path $p) } }

# ----------------------------------------
# JSON（PSCustomObject のまま扱う）
# ----------------------------------------

function Test-JsonObject($x) { return ($x -is [System.Management.Automation.PSCustomObject]) }
function Get-Prop($obj, [string]$name) {
  $p = $obj.PSObject.Properties[$name]
  if ($p) { return $p.Value }
  return $null
}
function Set-Prop($obj, [string]$name, $value) {
  if ($obj.PSObject.Properties[$name]) { $obj.$name = $value }
  else { $obj | Add-Member -NotePropertyName $name -NotePropertyValue $value }
}
# base のキーで上書きする（オブジェクト同士は中まで。jq の . * base と同じ）
function Merge-Json($target, $base) {
  foreach ($p in $base.PSObject.Properties) {
    $cur = Get-Prop $target $p.Name
    if ((Test-JsonObject $cur) -and (Test-JsonObject $p.Value)) { Merge-Json $cur $p.Value }
    else { Set-Prop $target $p.Name $p.Value }
  }
}
# キーを並べ替えた形（比較用）
function ConvertTo-Sorted($x) {
  if (Test-JsonObject $x) {
    $o = [ordered]@{}
    foreach ($n in ($x.PSObject.Properties.Name | Sort-Object)) { $o[$n] = ConvertTo-Sorted $x.$n }
    return $o
  }
  if ($x -is [System.Array]) { return , @($x | ForEach-Object { ConvertTo-Sorted $_ }) }
  return $x
}
function ConvertTo-Canonical($x) { return (ConvertTo-Sorted $x | ConvertTo-Json -Depth 100 -Compress) }
function ConvertTo-Pretty($x) { return (($x | ConvertTo-Json -Depth 100) + "`n") }
function Copy-Json($x) { return ($x | ConvertTo-Json -Depth 100 | ConvertFrom-Json) }

# ----------------------------------------
# 入れる先と取得元
# ----------------------------------------

function Initialize-Target {
  $script:ClaudeDir = Join-Path $script:UserHome '.claude'
  if ($ConfigDir) {
    $d = Expand-Home $ConfigDir
    if (-not [IO.Path]::IsPathRooted($d)) { $d = Join-Path (Get-Location).Path $d }
    $script:ClaudeDir = $d.TrimEnd('\', '/')
  }
  $script:Manifest = Join-Path $script:ClaudeDir '.claude-setup-manifest'
  $script:BackupDir = Join-Path $script:ClaudeDir ('backups\claude-setup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  $script:IsProfile = ($script:ClaudeDir -ne (Join-Path $script:UserHome '.claude'))
  if (-not $script:IsProfile) {
    $script:ClaudeJson = Join-Path $script:UserHome '.claude.json'
    Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue
    if ($Name) { Die '-Name は -ConfigDir（~/.claude 以外）と一緒に使ってください' }
    return
  }
  # claude のサブコマンドもそこを使うよう CLAUDE_CONFIG_DIR を渡す
  $script:ClaudeJson = Join-Path $script:ClaudeDir '.claude.json'
  $env:CLAUDE_CONFIG_DIR = $script:ClaudeDir
  $script:NoPluginsEff = $true
  $script:NoMcpEff = $true
  if ($Name -and ($Name -notmatch '^[A-Za-z0-9._-]+$')) { Die "-Name に使えるのは英数字と . _ - だけです: $Name" }
}

# irm | iex で流されたときはリポジトリを一時ディレクトリに落とし、その中の install.ps1 を流し直す
# （raw の install.ps1 と codeload の中身はキャッシュの都合で版がずれうるので、版をそろえる）
function Get-Source {
  if ($Source) { return $Source }
  if ($PSCommandPath) {
    $here = Split-Path -Parent $PSCommandPath
    if (Test-Path -LiteralPath (Join-Path $here 'settings.base.json')) { return $here }
  }
  return $null
}

# ----------------------------------------
# ファイルの配置
# ----------------------------------------

# 退避先のパス。入れる先の中はその相対パス、外は home/ 以下に置く
function Backup-Path([string]$p) {
  $prefix = $script:ClaudeDir + [IO.Path]::DirectorySeparatorChar
  if ($p.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { return Join-Path $script:BackupDir $p.Substring($prefix.Length) }
  return Join-Path $script:BackupDir ('home' + $p.Substring($script:UserHome.Length))
}
function Backup-File([string]$p) {
  $to = Backup-Path $p
  if (-not $DryRun) {
    New-Dir (Split-Path -Parent $to)
    Move-Item -LiteralPath $p -Destination $to -Force
  }
  Write-Host "  退避: $(Short $p) → $(Short $to)"
}

# p 自身か、入れる先（~/.claude・~/.local/bin）より下の親ディレクトリがリンク（ジャンクション）なら true。
# リンク先は別のリポジトリなどなので、そこには書かない
function Test-Linked([string]$p) {
  while ($p -and ($p -ne $script:ClaudeDir) -and ($p -ne $script:BinDir) -and ($p -ne $script:UserHome)) {
    $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $true }
    $parent = Split-Path -Parent $p
    if ($parent -eq $p) { break }
    $p = $parent
  }
  return $false
}

function Test-SameFile([string]$a, [string]$b) {
  if (-not (Test-Path -LiteralPath $b -PathType Leaf)) { return $false }
  return ((Get-FileHash -LiteralPath $a).Hash -eq (Get-FileHash -LiteralPath $b).Hash)
}

# 既存と中身が違うときだけ退避して置き換える。同じなら何もしない
function Install-File([string]$src, [string]$dst) {
  $script:Installed.Add($dst)
  if (Test-Linked $dst) { Write-Host "  そのまま（リンク）: $(Short $dst)"; return }
  if (Test-SameFile $src $dst) { return }
  if (Test-Path -LiteralPath $dst) { Backup-File $dst }
  if (-not $DryRun) {
    New-Dir (Split-Path -Parent $dst)
    Copy-Item -LiteralPath $src -Destination $dst -Force
  }
  Write-Host "  入れた: $(Short $dst)"
}

# 前回入れたが今回はもう無いファイルを片付ける（退避してから消す）
function Remove-Stale {
  if (-not (Test-Path -LiteralPath $script:Manifest)) { return }
  foreach ($old in (Get-Content -LiteralPath $script:Manifest -Encoding UTF8)) {
    if (-not $old) { continue }
    if ($script:Installed -contains $old) { continue }
    if ((Test-Path -LiteralPath $old -PathType Leaf) -and -not (Test-Linked $old)) { Backup-File $old }
  }
}

function Write-Manifest {
  if ($DryRun) { return }
  New-Dir $script:ClaudeDir
  Write-Text $script:Manifest ((($script:Installed | ForEach-Object { $_ }) -join "`n") + "`n")
}

# -Name のコマンド。PowerShell・cmd 用の NAME.cmd と、Git Bash 用の NAME
function Install-Launcher {
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ("claude-setup-" + [guid]::NewGuid())
  New-Dir $tmp
  try {
    $rel = $null
    $prefix = $script:UserHome + [IO.Path]::DirectorySeparatorChar
    if ($script:ClaudeDir.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { $rel = $script:ClaudeDir.Substring($prefix.Length) }
    $modelArg = ''
    if ($Model) { $modelArg = " --model $Model" }

    $cmdDir = if ($rel) { "%USERPROFILE%\$($rel -replace '/', '\')" } else { $script:ClaudeDir }
    # cmd.exe はバッチを OEM のコードページで読むので、日本語を入れない（ASCII だけにする）
    $cmd = "@echo off`r`nrem Created by claude-setup (-ConfigDir): open Claude Code with this config directory`r`n" +
      "set `"CLAUDE_CONFIG_DIR=$cmdDir`"`r`nclaude$modelArg %*`r`n"
    Write-Text (Join-Path $tmp "$Name.cmd") $cmd

    $shDir = if ($rel) { "`$HOME/$($rel -replace '\\', '/')" } else { $script:ClaudeDir -replace '\\', '/' }
    $sh = "#!/bin/bash`n# claude-setup（-ConfigDir）が作ったコマンド。この設定ディレクトリで Claude Code を開く`n" +
      "export CLAUDE_CONFIG_DIR=`"$shDir`"`nexec claude$modelArg `"`$@`"`n"
    Write-Text (Join-Path $tmp $Name) $sh

    Install-File (Join-Path $tmp "$Name.cmd") (Join-Path $script:BinDir "$Name.cmd")
    Install-File (Join-Path $tmp $Name) (Join-Path $script:BinDir $Name)
  } finally { Remove-Item -LiteralPath $tmp -Recurse -Force }
}

function Install-Files {
  if ($script:IsProfile) {
    if (-not $Name) { return }
    Info "起動用のコマンドを $(Short $script:BinDir) に入れる"
    Install-Launcher
    return
  }
  Info "設定ファイルを $(Short $script:ClaudeDir) に入れる"
  $homeSrc = Join-Path $script:Src 'home'
  $files = Get-ChildItem -LiteralPath $homeSrc -Recurse -File -Force | Where-Object { $_.Name -ne '.DS_Store' }
  $rels = foreach ($f in $files) { $f.FullName.Substring($homeSrc.Length + 1) -replace '\\', '/' }
  foreach ($rel in ($rels | Sort-Object)) {
    $skip = $false
    foreach ($m in $script:MacOnly) { if ($rel.StartsWith($m)) { $skip = $true } }
    if ($skip) { continue }
    if ($rel -eq 'statusline.sh' -and -not $script:HasBash) { continue }
    Install-File (Join-Path $homeSrc $rel) (Join-Path $script:ClaudeDir $rel)
  }

  Info "コマンドを $(Short $script:BinDir) に入れる"
  foreach ($t in $script:Tools) { Install-File (Join-Path $script:Src "tools/bin/$t") (Join-Path $script:BinDir $t) }
}

# ----------------------------------------
# 依存ツール・Claude Code 本体
# ----------------------------------------

# winget で入れたものを、開き直さずにこのセッションでも使えるようにする
function Update-SessionPath {
  if (-not $script:IsWin) { return }
  $parts = @([Environment]::GetEnvironmentVariable('Path', 'Machine'), [Environment]::GetEnvironmentVariable('Path', 'User'),
    (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'), $script:BinDir)
  $env:Path = (($parts | Where-Object { $_ }) -join ';')
}

function Install-WingetDeps {
  if ($NoWinget -or -not $script:IsWin -or $script:IsProfile) { return }
  $missing = @()
  foreach ($k in $script:WingetDeps.Keys) { if (-not (Get-Command $k -ErrorAction SilentlyContinue)) { $missing += $k } }
  if ($missing.Count -eq 0) { return }
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Warn 'winget がないので依存ツールは入れません（Microsoft Store の「アプリ インストーラー」で入る）'
    $script:Todo.Add("手で入れる: $($missing -join ' ')（Git は Claude Code の Bash ツールとステータスラインに、jq はステータスラインに、uv は pdf-stamp に、pdftoppm はスキルの確認手順に要る）")
    return
  }
  foreach ($k in $missing) {
    $id = $script:WingetDeps[$k]
    Info "winget で入れる: $id"
    if (-not (Act winget @('install', '--id', $id, '--exact', '--silent', '--accept-package-agreements', '--accept-source-agreements'))) {
      Warn "$id を入れられませんでした（winget install --id $id を手で試してください）"
    }
  }
  Update-SessionPath
}

# Git Bash があるか。無ければステータスライン（bash のスクリプト）は入れない
function Find-Bash {
  if (-not $script:IsWin) { return [bool](Get-Command bash -ErrorAction SilentlyContinue) }
  if ($env:CLAUDE_CODE_GIT_BASH_PATH -and (Test-Path -LiteralPath $env:CLAUDE_CODE_GIT_BASH_PATH)) { return $true }
  $git = Get-Command git -ErrorAction SilentlyContinue
  if ($git) {
    # ...\Git\cmd\git.exe → ...\Git\bin\bash.exe
    $bash = Join-Path (Split-Path -Parent (Split-Path -Parent $git.Source)) 'bin\bash.exe'
    if (Test-Path -LiteralPath $bash) { return $true }
  }
  return (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Git\bin\bash.exe'))
}

# ユーザーの PATH（レジストリの HKCU\Environment）に足す。%USERPROFILE% などは展開せずに読み書きする
# （[Environment]::SetEnvironmentVariable は展開済みの値を REG_SZ で書き戻してしまう）
function Add-UserPath([string]$dir) {
  if (-not $script:IsWin -or $env:CLAUDE_SETUP_NO_USER_PATH) { return }
  $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
  try {
    $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $items = @($raw.Split(';') | Where-Object { $_ })
    foreach ($i in $items) { if ([Environment]::ExpandEnvironmentVariables($i).TrimEnd('\') -ieq $dir.TrimEnd('\')) { return } }
    $entry = $dir
    if ($dir.StartsWith($script:UserHome + '\', [StringComparison]::OrdinalIgnoreCase)) { $entry = '%USERPROFILE%' + $dir.Substring($script:UserHome.Length) }
    if ($DryRun) { Write-Host "  （試行）ユーザーの PATH に $entry を足す"; return }
    $key.SetValue('Path', ((@($items) + $entry) -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
  } finally { $key.Close() }
  # 開いているエクスプローラーなどに環境変数の変更を知らせる（SetEnvironmentVariable が知らせてくれる）
  [Environment]::SetEnvironmentVariable('CLAUDE_SETUP_REFRESH', '1', 'User')
  [Environment]::SetEnvironmentVariable('CLAUDE_SETUP_REFRESH', $null, 'User')
  Write-Host "  ユーザーの PATH に足した: $entry（新しく開いたターミナルから効く）"
  $script:Todo.Add('ターミナルを開き直す（~/.local/bin を PATH に足したので）')
}

function Install-Claude {
  if ($script:IsWin -and (($env:Path.Split(';') | ForEach-Object { $_.TrimEnd('\') }) -notcontains $script:BinDir)) {
    $env:Path = "$script:BinDir;$env:Path"
  }
  if (-not (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue) -and -not $NoClaude) {
    Info 'Claude Code を入れる（公式のインストーラー）'
    if ($DryRun) { Write-Host '  （試行）irm https://claude.ai/install.ps1 | iex' }
    else { Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression }
  }
  # 公式のインストーラーは PATH を変えないので、~/.local/bin（claude と pdf-stamp が入る）を足す
  Add-UserPath $script:BinDir
  $c = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  $script:ClaudeBin = $null
  if ($c) { $script:ClaudeBin = $c.Source }
  if (-not $script:ClaudeBin -and -not ($script:NoPluginsEff -and $script:NoMcpEff)) {
    Warn 'claude コマンドが見つからないので、プラグインと MCP は飛ばします'
  }
}

# ----------------------------------------
# settings.json: base のキーだけを上書きでマージし、その他は残す
# ----------------------------------------

function Merge-Settings {
  $settings = Join-Path $script:ClaudeDir 'settings.json'
  Info 'settings.json にマージ'
  $all = Read-Text (Join-Path $script:Src 'settings.base.json') | ConvertFrom-Json
  if ($script:IsProfile) {
    $base = New-Object psobject
    Set-Prop $base 'permissions' ([pscustomobject]@{ defaultMode = $all.permissions.defaultMode })
    foreach ($k in $script:ProfileKeys) { Set-Prop $base $k (Get-Prop $all $k) }
  } else {
    $base = $all
    # ステータスラインは bash のスクリプトなので、Git Bash が無ければ入れない
    if (-not $script:HasBash) {
      $base.PSObject.Properties.Remove('statusLine')
      $script:Todo.Add('Git（Git Bash）と jq を入れてから流し直すと、ステータスラインが入る')
    }
  }
  if ($Model) { Set-Prop $base 'model' $Model }
  # Windows の Python はパイプへの出力を cp1252 などで書いて日本語で落ちる（pdf-stamp など）。UTF-8 モードにする
  if ($script:IsWin -and -not $script:IsProfile) { Set-Prop $base 'env' ([pscustomobject]@{ PYTHONUTF8 = '1' }) }

  $current = New-Object psobject
  if ((Test-Path -LiteralPath $settings) -and (Get-Item -LiteralPath $settings).Length -gt 0) {
    try { $current = Read-Text $settings | ConvertFrom-Json } catch { Die "$(Short $settings) が JSON として読めません。直してから流し直してください" }
    if (-not (Test-JsonObject $current)) { Die "$(Short $settings) が JSON のオブジェクトではありません" }
  }
  $new = Copy-Json $current
  if (-not (Test-JsonObject $new)) { $new = New-Object psobject }
  Merge-Json $new $base
  if ((ConvertTo-Canonical $new) -eq (ConvertTo-Canonical $current)) {
    Write-Host "  変更なし: $(Short $settings)"
    return
  }
  foreach ($p in $base.PSObject.Properties) {
    $before = Get-Prop $current $p.Name
    $b = if ($null -eq $before) { '' } else { ConvertTo-Canonical $before }
    $a = ConvertTo-Canonical (Get-Prop $new $p.Name)
    if ($a -ne $b) { Write-Host "  $($p.Name): $a" }
  }
  if ($DryRun) { Write-Host "  （試行）$(Short $settings) を更新"; return }
  New-Dir $script:ClaudeDir
  if (Test-Path -LiteralPath $settings) {
    New-Dir $script:BackupDir
    Copy-Item -LiteralPath $settings -Destination (Join-Path $script:BackupDir 'settings.json') -Force
  }
  Write-Text $settings (ConvertTo-Pretty $new)
  Write-Host "  更新: $(Short $settings)"
}

# ----------------------------------------
# プラグイン: settings.base.json の extraKnownMarketplaces と enabledPlugins から入れる
# ----------------------------------------

function Install-Plugins {
  if ($NoPlugins -or $script:NoPluginsEff -or -not $script:ClaudeBin) { return }
  Info 'プラグインを入れる'
  $base = Read-Text (Join-Path $script:Src 'settings.base.json') | ConvertFrom-Json
  $installed = @()
  try { $installed = @((Get-NativeOutput $script:ClaudeBin @('plugin', 'list', '--json')) | ConvertFrom-Json | ForEach-Object { $_.id }) } catch { $installed = @() }
  foreach ($m in $base.extraKnownMarketplaces.PSObject.Properties) {
    $s = $m.Value.source
    if ($s.source -ne 'github') { continue }
    if (-not (Act $script:ClaudeBin @('plugin', 'marketplace', 'add', $s.repo))) { Warn "marketplace $($s.repo) を追加できませんでした" }
  }
  foreach ($p in $base.enabledPlugins.PSObject.Properties) {
    if (-not $p.Value) { continue }
    if ($installed -contains $p.Name) { Write-Host "  入っている: $($p.Name)" }
    elseif (Act $script:ClaudeBin @('plugin', 'install', $p.Name)) { Write-Host "  入れた: $($p.Name)" }
    else { Warn "$($p.Name) を入れられませんでした（claude で /plugin から入れてください）" }
  }
}

# ----------------------------------------
# MCP サーバー（ユーザー全体）: mcp.json の定義と違えば入れ直す
# ----------------------------------------

function Find-ChromeForTesting([string]$dir) {
  if ($script:IsWin) {
    $exe = Get-ChildItem -LiteralPath (Join-Path $dir 'chrome') -Recurse -Filter chrome.exe -ErrorAction SilentlyContinue |
      Sort-Object FullName | Select-Object -Last 1
    if ($exe) { return $exe.FullName }
    return $null
  }
  $exe = Join-Path $dir 'current/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing'
  if (Test-Path -LiteralPath $exe) { return $exe }
  return $null
}

# Chrome for Testing を用意して実行ファイルのパスを返す。用意できなければ $null
function Get-ChromeForTesting {
  $dir = Join-Path $script:UserHome '.cache\chrome-for-testing'
  $exe = Find-ChromeForTesting $dir
  if (-not $exe -and -not $DryRun) {
    Write-Host '  Chrome for Testing を取得'
    $env:NPM_CONFIG_UPDATE_NOTIFIER = 'false'
    [void](Invoke-Native -Exe 'npx' -Arguments @('-y', '@puppeteer/browsers', 'install', 'chrome@stable', '--path', $dir) -Quiet)
    $exe = Find-ChromeForTesting $dir
  }
  if (-not $exe -and $DryRun) { return (Join-Path $dir 'chrome\...\chrome.exe') }
  return $exe
}

# Windows では npx は .cmd なので、cmd /c を通して起動する
function ConvertTo-WindowsServer($server) {
  if ($script:IsWin -and $server.command -eq 'npx') {
    $server.args = @('/c', 'npx') + @($server.args)
    $server.command = 'cmd'
  }
  return $server
}

# claude mcp add-json に JSON を渡す。Windows PowerShell 5.1（と 7.2 まで）は引数の " をそのまま渡すので \" にする
function ConvertTo-NativeArg([string]$s) {
  if ($script:IsWin -and $PSVersionTable.PSVersion -lt [version]'7.3') { return ($s -replace '"', '\"') }
  return $s
}

function Install-Mcp {
  if ($NoMcp -or $script:NoMcpEff -or -not $script:ClaudeBin) { return }
  if (-not (Get-Command npx -ErrorAction SilentlyContinue)) {
    Warn 'npx（Node.js）がないので MCP サーバーは飛ばします'
    $script:Todo.Add('Node.js を入れてから流し直すと MCP が入る（winget install OpenJS.NodeJS.LTS）')
    return
  }
  Info 'MCP サーバーを入れる'
  $defs = Read-Text (Join-Path $script:Src 'mcp.json') | ConvertFrom-Json
  $cft = $null
  if ($defs.PSObject.Properties | Where-Object { $_.Value.requires -eq 'chrome-for-testing' }) { $cft = Get-ChromeForTesting }
  $have = $null
  if (Test-Path -LiteralPath $script:ClaudeJson) {
    try { $have = Get-Prop (Read-Text $script:ClaudeJson | ConvertFrom-Json) 'mcpServers' } catch { $have = $null }
  }
  foreach ($d in $defs.PSObject.Properties) {
    $name = $d.Name
    if ($d.Value.requires -eq 'chrome-for-testing' -and -not $cft) {
      Warn "Chrome for Testing を用意できなかったので $name は飛ばします"
      continue
    }
    $server = Copy-Json $d.Value.server
    if ($cft) { $server.args = @($server.args | ForEach-Object { $_.Replace('${CHROME_FOR_TESTING}', $cft) }) }
    $server = ConvertTo-WindowsServer $server
    $want = ConvertTo-Canonical $server
    $json = $server | ConvertTo-Json -Depth 100 -Compress
    $cur = $null
    if ($have) { $cur = Get-Prop $have $name }
    if ($cur -and ((ConvertTo-Canonical $cur) -eq $want)) { Write-Host "  入っている: $name"; continue }
    if ($cur) { [void](Act $script:ClaudeBin @('mcp', 'remove', '--scope', 'user', $name)) }
    if (-not (Act $script:ClaudeBin @('mcp', 'add-json', '--scope', 'user', $name, (ConvertTo-NativeArg $json)))) {
      Warn "$name を入れられませんでした（claude mcp add-json --scope user $name '<定義>' を手で試してください）"
    } elseif ($cur) { Write-Host "  入れ直した（定義が変わっていた）: $name" }
    else { Write-Host "  入れた: $name" }
  }
}

# ----------------------------------------

function Show-Finish {
  if ($script:IsProfile) {
    if ($Name) { $script:Todo.Add("$Name を起動して /login する（$(Short $script:ClaudeDir) は ~/.claude とは別のログイン）") }
    else { $script:Todo.Add("CLAUDE_CONFIG_DIR を $(Short $script:ClaudeDir) にして claude を起動し、/login する") }
  } else {
    $script:Todo.Add('claude を起動して /login する（Remote Control の自動起動にはログインが要る）')
    $script:Todo.Add('claude.ai のコネクタ（Gmail・Notion など）は claude.ai の設定で繋ぐ')
  }
  Write-Host ''
  if ($DryRun) { Info '試行のみ（上の「入れた」「退避」は予定。何も書き換えていません）' } else { Info '完了' }
  Write-Host '残りの手順:'
  foreach ($t in $script:Todo) { Write-Host "  - $t" }
}

function Invoke-Main {
  if ($script:ExtraArgs.Count -gt 0) { Die "不明なオプション: $($script:ExtraArgs -join ' ')（-Help で一覧）" }
  if ($Help) { Show-Usage; return }
  $script:NoPluginsEff = $false
  $script:NoMcpEff = $false
  Initialize-Target
  $script:Src = Get-Source
  if (-not $script:Src) {
    $repo = if ($env:CLAUDE_SETUP_REPO) { $env:CLAUDE_SETUP_REPO } else { 'kai0310/claude-setup' }
    $ref = if ($env:CLAUDE_SETUP_REF) { $env:CLAUDE_SETUP_REF } else { 'main' }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("claude-setup-" + [guid]::NewGuid())
    New-Dir $tmp
    try {
      Info "取得: github.com/$repo ($ref)"
      $zip = Join-Path $tmp 'src.zip'
      $old = $ProgressPreference
      $ProgressPreference = 'SilentlyContinue'
      try { Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/$repo/zip/$ref" -OutFile $zip } finally { $ProgressPreference = $old }
      Expand-Archive -LiteralPath $zip -DestinationPath $tmp
      $root = (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).FullName
      if (-not (Test-Path -LiteralPath (Join-Path $root 'install.ps1'))) { Die "取得した中に install.ps1 がありません（$repo の $ref）" }
      $params = @{}
      foreach ($k in $script:BoundParams.Keys) { $params[$k] = $script:BoundParams[$k] }
      $params['Source'] = $root
      & ([scriptblock]::Create((Read-Text (Join-Path $root 'install.ps1')))) @params
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    return
  }
  if (-not $script:IsWin) { Warn 'Windows 用のスクリプトです（macOS・Linux は install.sh）' }
  Install-WingetDeps
  $script:HasBash = Find-Bash
  Install-Claude
  Install-Files
  Merge-Settings
  Remove-Stale
  Write-Manifest
  Install-Plugins
  Install-Mcp
  Show-Finish
}

try {
  # 古い Windows PowerShell 5.1 は TLS 1.2 が既定で有効でないことがある（GitHub・claude.ai は 1.2 以上）
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  Invoke-Main
} finally {
  $ErrorActionPreference = $script:OldErrorActionPreference
}
