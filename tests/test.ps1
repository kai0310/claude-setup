# install.ps1 を一時的なホームで流して確かめる。claude と npx はスタブに差し替えるのでネットワークは使わない。
# Windows（PowerShell 5.1 / 7）で流すのが本番。5.1 が日本語を読めるよう、このファイルは BOM 付きの UTF-8 にしてある。macOS・Linux の pwsh でも、Windows 固有の部分以外は確かめられる
$ErrorActionPreference = 'Stop'
# 子の PowerShell の出力（日本語）を化けさせずに受け取る
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$Root = Split-Path -Parent $PSScriptRoot
$IsWin = ($env:OS -eq 'Windows_NT')
$Shell = (Get-Process -Id $PID).Path
$T = Join-Path ([IO.Path]::GetTempPath()) ("claude-setup-test-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $T | Out-Null
$Utf8 = New-Object System.Text.UTF8Encoding $false
$script:Fail = $false

function Ok([string]$d) { Write-Host "  ok $d" -ForegroundColor Green }
function Ng([string]$d) { Write-Host "  NG $d" -ForegroundColor Red; $script:Fail = $true }
function Check([string]$d, [scriptblock]$cond) {
  $r = $false
  try { $r = [bool](& $cond) } catch { $r = $false }
  if ($r) { Ok $d } else { Ng $d }
}
function P([string]$rel) { return (Join-Path $T $rel) }
function Read-Json([string]$p) { return ([IO.File]::ReadAllText($p, $Utf8) | ConvertFrom-Json) }
function Write-Utf8([string]$p, [string]$s) { [IO.File]::WriteAllText($p, $s, $Utf8) }

# install.ps1 を別のプロセスで流す。失敗したら出力を見せて止める（-Expect 'fail' なら失敗を期待）
function Run {
  param([string]$Extra = '', [switch]$ExpectFail)
  # 止まったときの理由は標準出力に書いて終了コード 1 にする（5.1 は標準エラー出力を CLIXML で渡してくるので頼らない）
  $cmd = "[Console]::OutputEncoding = [Text.Encoding]::UTF8; try { & ([scriptblock]::Create([IO.File]::ReadAllText('$Root/install.ps1', [Text.Encoding]::UTF8))) -Source '$Root' -NoWinget $Extra } catch { Write-Output ('FAILED: ' + `$_.Exception.Message); exit 1 }"
  $out = & $Shell -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String
  $code = $LASTEXITCODE
  Write-Utf8 (P 'out.log') $out
  if ($ExpectFail) { return ($code -ne 0) }
  if ($code -ne 0) { Write-Host $out; throw "install.ps1 が失敗しました（$code）" }
  return $true
}

try {
  # 一時的なホームとスタブ
  $env:HOME = $T
  $env:USERPROFILE = $T
  Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue
  $env:CLAUDE_SETUP_NO_USER_PATH = '1' # 本物のユーザーの PATH（レジストリ）を書き換えない
  $stubs = P 'stubs'
  New-Item -ItemType Directory -Path $stubs | Out-Null
  if ($IsWin) {
    # 引数を受け取って 1 行ずつ書き、claude-stub.ps1 に渡す claude.exe（本物と同じく .exe として呼ばれる）
    $cs = @'
using System; using System.Diagnostics; using System.IO; using System.Text;
class P {
  static int Main(string[] a) {
    string f = Path.Combine(Environment.GetEnvironmentVariable("USERPROFILE"), "claude-args.txt");
    File.WriteAllLines(f, a, new UTF8Encoding(false));
    var psi = new ProcessStartInfo(Environment.GetEnvironmentVariable("CLAUDE_STUB_SHELL"),
      "-NoProfile -ExecutionPolicy Bypass -File \"" + Environment.GetEnvironmentVariable("CLAUDE_STUB_PS1") + "\"");
    psi.UseShellExecute = false;
    psi.EnvironmentVariables["CLAUDE_STUB_ARGS"] = f;
    var p = Process.Start(psi);
    p.WaitForExit();
    return p.ExitCode;
  }
}
'@
    Write-Utf8 (Join-Path $stubs 'stub.cs') $cs
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    & $csc /nologo "/out:$(Join-Path $stubs 'claude.exe')" (Join-Path $stubs 'stub.cs') | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'スタブの claude.exe を作れませんでした' }
    $env:CLAUDE_STUB_SHELL = $Shell
    $env:CLAUDE_STUB_PS1 = Join-Path $Root 'tests\stubs\claude-stub.ps1'
    Write-Utf8 (Join-Path $stubs 'npx.cmd') "@exit /b 0`r`n"
    $env:Path = "$stubs;$env:Path"
    $cftExe = P '.cache\chrome-for-testing\chrome\win64-1\chrome-win64\chrome.exe'
  } else {
    $env:PATH = "$(Join-Path $Root 'tests/stubs'):$env:PATH"
    $cftExe = P '.cache/chrome-for-testing/current/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing'
  }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $cftExe) | Out-Null
  Write-Utf8 $cftExe ''
  if (-not $IsWin) { chmod +x $cftExe }

  # 既存の環境: 独自のキー・CLAUDE.md
  $C = P '.claude'
  $S = Join-Path $C 'settings.json'
  New-Item -ItemType Directory -Force -Path (Join-Path $C 'skills') | Out-Null
  Write-Utf8 $S '{"theme":"light","foo":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo keep"}]}]}}'
  Write-Utf8 (Join-Path $C 'CLAUDE.md') "old`n"
  # スキルのディレクトリが別のリポジトリへのリンクになっている
  New-Item -ItemType Directory -Force -Path (P 'ext\pdf-stamp') | Out-Null
  Write-Utf8 (P 'ext\pdf-stamp\SKILL.md') "external`n"
  $linkType = if ($IsWin) { 'Junction' } else { 'SymbolicLink' }
  New-Item -ItemType $linkType -Path (Join-Path $C 'skills\pdf-stamp') -Target (P 'ext\pdf-stamp') | Out-Null

  Write-Host '1. -DryRun は何も変えない'
  $before = [IO.File]::ReadAllText($S)
  [void](Run '-DryRun')
  Check 'settings.json がそのまま' { [IO.File]::ReadAllText($S) -eq $before }
  Check 'CLAUDE.md がそのまま' { ([IO.File]::ReadAllText((Join-Path $C 'CLAUDE.md'))).Trim() -eq 'old' }
  Check 'エージェントが入っていない' { -not (Test-Path (Join-Path $C 'agents')) }

  Write-Host '2. 1 回目'
  [void](Run)
  $j = Read-Json $S
  Check 'bypassPermissions' { $j.permissions.defaultMode -eq 'bypassPermissions' }
  Check 'remoteControlAtStartup' { $j.remoteControlAtStartup -eq $true }
  Check 'base のキーで上書き（theme）' { $j.theme -eq 'dark' }
  Check 'base に無いキーは残る（foo）' { $j.foo -eq 1 }
  Check '既存の hooks が残る' { $j.hooks.Stop[0].hooks[0].command -eq 'echo keep' }
  Check 'BOM なしの UTF-8' { $b = [IO.File]::ReadAllBytes($S); -not ($b[0] -eq 0xEF -and $b[1] -eq 0xBB) }
  Check 'エージェントが入る' { Test-Path (Join-Path $C 'agents\implementer.md') }
  Check 'CLAUDE.md が入れ替わる' { ([IO.File]::ReadAllText((Join-Path $C 'CLAUDE.md'))).Trim() -ne 'old' }
  Check '置き換えた CLAUDE.md は退避される' { @(Get-ChildItem (Join-Path $C 'backups') -Recurse -Filter CLAUDE.md).Count -eq 1 }
  Check 'macOS 専用のスキルは入れない' { -not (Test-Path (Join-Path $C 'skills\new-session')) -and -not (Test-Path (Join-Path $C 'skills\devshare')) -and -not (Test-Path (Join-Path $C 'skills\pdf-cover')) }
  Check 'macOS 専用のコマンドは入れない' { -not (Test-Path (Join-Path $C 'bin')) -and -not (Test-Path (P '.local\bin\devshare')) }
  Check 'pdf-stamp が入る' { Test-Path (P '.local\bin\pdf-stamp') }
  Check 'リンク先のリポジトリは書き換えない' { ([IO.File]::ReadAllText((P 'ext\pdf-stamp\SKILL.md'))).Trim() -eq 'external' }
  $hasStatus = Test-Path (Join-Path $C 'statusline.sh')
  Check 'ステータスラインはスクリプトと設定がそろう' { [bool]$j.PSObject.Properties['statusLine'] -eq $hasStatus }
  $log = [IO.File]::ReadAllText((P 'claude-calls.log'))
  Check '入っていないプラグインだけ入れる' { $log -match 'plugin install warp@claude-code-warp' -and $log -notmatch 'plugin install remotion@remotion' }
  $m = (Read-Json (P '.claude.json')).mcpServers
  Check 'MCP が JSON のまま渡る（chrome-devtools）' { $m.'chrome-devtools'.args -contains $cftExe }
  Check 'MCP が JSON のまま渡る（chrome-live）' { $m.'chrome-live'.args -contains '--autoConnect' }
  if ($IsWin) { Check 'Windows では Python を UTF-8 モードにする（env.PYTHONUTF8）' { $j.env.PYTHONUTF8 -eq '1' } }
  if ($IsWin) { Check 'Windows では npx を cmd /c で起動する' { $m.'chrome-live'.command -eq 'cmd' -and $m.'chrome-live'.args[0] -eq '/c' } }

  Write-Host '3. 2 回目は何も変わらない'
  $before = [IO.File]::ReadAllText($S)
  Write-Utf8 (P 'claude-calls.log') ''
  [void](Run)
  Check 'settings.json が変わらない' { [IO.File]::ReadAllText($S) -eq $before }
  Check 'ファイルを入れ直さない' {  [IO.File]::ReadAllText((P 'out.log')) -notmatch "入れた: ~" }
  Check 'MCP を入れ直さない' { [IO.File]::ReadAllText((P 'claude-calls.log')) -notmatch 'mcp add-json' }

  Write-Host '4. MCP の定義が変わっていたら入れ直す'
  $cj = Read-Json (P '.claude.json')
  $cj.mcpServers.'chrome-live'.args = @('old')
  Write-Utf8 (P '.claude.json') ($cj | ConvertTo-Json -Depth 100)
  [void](Run)
  Check '入れ直した' { [IO.File]::ReadAllText((P 'out.log')) -match '入れ直した（定義が変わっていた）: chrome-live' }
  Check '定義が戻る' { (Read-Json (P '.claude.json')).mcpServers.'chrome-live'.args -contains '--autoConnect' }

  Write-Host '5. リポジトリから消えたファイルは退避して片付ける'
  $gone = Join-Path $C 'skills\gone\SKILL.md'
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $gone) | Out-Null
  Write-Utf8 $gone "x`n"
  [IO.File]::AppendAllText((Join-Path $C '.claude-setup-manifest'), "$gone`n", $Utf8)
  [void](Run)
  Check '消える' { -not (Test-Path $gone) }
  Check '退避される' { @(Get-ChildItem (Join-Path $C 'backups') -Recurse -Filter SKILL.md | Where-Object { $_.FullName -match 'gone' }).Count -eq 1 }

  Write-Host '6. 別の設定ディレクトリ（-ConfigDir）'
  $A = P '.claude-alt'
  New-Item -ItemType Directory -Force -Path $A | Out-Null
  Write-Utf8 (Join-Path $A 'settings.json') '{"model":"old","foo":1}'
  Write-Utf8 (P 'claude-calls.log') ''
  $mainBefore = (Get-ChildItem $C -Recurse -File | Where-Object { $_.FullName -notmatch 'backups' } | Get-FileHash | ForEach-Object { $_.Hash }) -join ','
  [void](Run '-DryRun -ConfigDir ~/.claude-alt -Model alt-model -Name claude-alt')
  Check 'dry-run では settings.json がそのまま' { (Read-Json (Join-Path $A 'settings.json')).model -eq 'old' }
  Check 'dry-run ではコマンドを作らない' { -not (Test-Path (P '.local\bin\claude-alt.cmd')) }
  [void](Run '-ConfigDir ~/.claude-alt -Model alt-model -Name claude-alt')
  $alt = Read-Json (Join-Path $A 'settings.json')
  Check 'model が -Model になる' { $alt.model -eq 'alt-model' }
  Check '権限・Remote Control が入る' { $alt.permissions.defaultMode -eq 'bypassPermissions' -and $alt.remoteControlAtStartup -eq $true }
  Check 'パスを含むキー（statusLine）は入れない' { -not $alt.PSObject.Properties['statusLine'] }
  Check '既存のキーは残る' { $alt.foo -eq 1 }
  Check 'エージェントは入れない' { -not (Test-Path (Join-Path $A 'agents')) }
  Check '~/.claude は変わらない' { ((Get-ChildItem $C -Recurse -File | Where-Object { $_.FullName -notmatch 'backups' } | Get-FileHash | ForEach-Object { $_.Hash }) -join ',') -eq $mainBefore }
  Check 'プラグイン・MCP の claude を呼ばない' { ([IO.File]::ReadAllText((P 'claude-calls.log'))).Trim() -eq '' }
  $cmdFile = [IO.File]::ReadAllText((P '.local\bin\claude-alt.cmd'))
  Check '起動用の .cmd ができる' { $cmdFile -match 'set "CLAUDE_CONFIG_DIR=%USERPROFILE%\\\.claude-alt"' -and $cmdFile -match 'claude --model alt-model %\*' }
  Check 'Git Bash 用のコマンドもできる' { [IO.File]::ReadAllText((P '.local\bin\claude-alt')) -match 'export CLAUDE_CONFIG_DIR="\$HOME/\.claude-alt"' }
  if ($IsWin) {
    Check '起動用の .cmd は ASCII だけ' { -not ([IO.File]::ReadAllBytes((P '.local\bin\claude-alt.cmd')) | Where-Object { $_ -gt 127 }) }
    Write-Utf8 (P 'claude-calls.log') ''
    & cmd /c (P '.local\bin\claude-alt.cmd') --resume x | Out-Null
    Check '起動用の .cmd が設定ディレクトリと model を渡す' { ([IO.File]::ReadAllText((P 'claude-calls.log'))).Trim() -eq "CLAUDE_CONFIG_DIR=$A --model alt-model --resume x" }
  }
  $before = [IO.File]::ReadAllText((Join-Path $A 'settings.json'))
  [void](Run '-ConfigDir ~/.claude-alt -Model alt-model -Name claude-alt')
  Check '2 回目は settings.json が変わらない' { [IO.File]::ReadAllText((Join-Path $A 'settings.json')) -eq $before }
  Check '2 回目はコマンドを入れ直さない' { [IO.File]::ReadAllText((P 'out.log')) -notmatch "入れた: ~" }
  Check '-Name だけではエラー' { (Run '-Name x' -ExpectFail) -and ([IO.File]::ReadAllText((P 'out.log')) -match '-ConfigDir') }

  Write-Host '7. 不明なオプション・壊れた settings.json では止まる'
  Check '不明なオプションで失敗' { (Run '-Bogus' -ExpectFail) -and ([IO.File]::ReadAllText((P 'out.log')) -match '不明なオプション: -Bogus') }
  Write-Utf8 $S '{broken'
  Check '壊れた settings.json で失敗' { (Run '-NoPlugins -NoMcp' -ExpectFail) -and ([IO.File]::ReadAllText((P 'out.log')) -match 'JSON として読めません') }
} finally {
  Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:Fail) { Write-Host '失敗あり'; exit 1 }
Write-Host 'すべて ok'
# 最後に流した子プロセスの終了コード（失敗を期待したもの）が残らないように
exit 0
