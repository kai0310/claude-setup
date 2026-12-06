# テスト用の claude（Windows）。tests/test.ps1 が作る claude.exe が、受け取った引数を 1 行ずつ
# $env:CLAUDE_STUB_ARGS に書いてからこれを呼ぶ（本物と同じく、引数が Windows の規則で分けられた後の形を見るため）。
# 呼ばれた引数を記録し、MCP の追加・削除だけは .claude.json に反映する
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding $false
$a = @([IO.File]::ReadAllLines($env:CLAUDE_STUB_ARGS, $utf8))
$log = Join-Path $env:USERPROFILE 'claude-calls.log'
$prefix = ''
if ($env:CLAUDE_CONFIG_DIR) { $prefix = "CLAUDE_CONFIG_DIR=$env:CLAUDE_CONFIG_DIR " }
[IO.File]::AppendAllText($log, $prefix + ($a -join ' ') + "`n", $utf8)
$dir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { $env:USERPROFILE }
$f = Join-Path $dir '.claude.json'
if (-not (Test-Path $f)) { [IO.File]::WriteAllText($f, '{}', $utf8) }
$j = [IO.File]::ReadAllText($f, $utf8) | ConvertFrom-Json
if (-not $j.PSObject.Properties['mcpServers']) { $j | Add-Member -NotePropertyName mcpServers -NotePropertyValue (New-Object psobject) }
switch ("$($a[0]) $($a[1])") {
  'plugin list' { Write-Output '[{"id":"remotion@remotion"}]' }
  'mcp add-json' {
    $s = $a[5] | ConvertFrom-Json
    $j.mcpServers | Add-Member -NotePropertyName $a[4] -NotePropertyValue $s -Force
    [IO.File]::WriteAllText($f, ($j | ConvertTo-Json -Depth 100), $utf8)
  }
  'mcp remove' {
    $j.mcpServers.PSObject.Properties.Remove($a[4])
    [IO.File]::WriteAllText($f, ($j | ConvertTo-Json -Depth 100), $utf8)
  }
}
exit 0
