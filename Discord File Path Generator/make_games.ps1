$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot 'Games'
[IO.Directory]::CreateDirectory($root) | Out-Null

# 1. Build one small "game" program that just shows a window
$stub = Join-Path $root 'stub.exe'
if (-not (Test-Path -LiteralPath $stub)) {
  $code = @'
using System; using System.IO; using System.Windows.Forms;
public static class Program {
  [STAThread] public static void Main() {
    var f = new Form();
    f.Text = Path.GetFileNameWithoutExtension(Application.ExecutablePath);
    f.Width = 420; f.Height = 160;
    f.Controls.Add(new Label { Text = "Running. Close this window to stop.", Dock = DockStyle.Fill });
    Application.Run(f);
  }
}
'@
  Add-Type -TypeDefinition $code -ReferencedAssemblies System.Windows.Forms -OutputAssembly $stub -OutputType WindowsApplication
}

# 2. Download Discord's list of detectable games
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$web = New-Object Net.WebClient
$web.Encoding = [Text.Encoding]::UTF8
$web.Headers.Add('User-Agent', 'Mozilla/5.0')
$json = $web.DownloadString('https://discord.com/api/v9/applications/detectable')
Add-Type -AssemblyName System.Web.Extensions
$parser = New-Object Web.Script.Serialization.JavaScriptSerializer
$parser.MaxJsonLength = [int]::MaxValue
$apps = $parser.DeserializeObject($json)

function Clean($s) { ($s.ToLower() -replace '[^\p{L}\p{Nd}]', '') }

$index = @{}
foreach ($app in $apps) {
  foreach ($n in @($app['name']) + @($app['aliases'])) {
    if ($n) { $k = Clean $n; if (-not $index.ContainsKey($k)) { $index[$k] = $app } }
  }
}

# 3. Create a folder and exe for each game in games.txt
$missing = @()
foreach ($game in Get-Content -LiteralPath (Join-Path $PSScriptRoot 'games.txt') -Encoding UTF8) {
  if (-not $game.Trim()) { continue }
  $names = $game.Split('|')
  $exe = $null
  foreach ($n in $names) {
    $app = $index[(Clean $n)]
    if (-not $app) { continue }
    $exe = @($app['executables']) | Where-Object { $_ -and $_['os'] -eq 'win32' -and -not $_['is_launcher'] } |
      Sort-Object { [bool]$_['arguments'] } | Select-Object -First 1
    if ($exe) { break }
  }
  if (-not $exe) { $missing += $game; continue }
  $rel = $exe['name'].TrimStart('>').Replace('/', '\')
  if ($rel.Contains('..') -or $rel.Contains(':')) { $missing += $game; continue }
  $folder = Join-Path $root ($names[0].Trim() -replace '[\\/:*?"<>|]', '')
  $target = Join-Path $folder $rel
  [IO.Directory]::CreateDirectory((Split-Path $target)) | Out-Null
  Copy-Item -LiteralPath $stub -Destination $target -Force
  Write-Host "OK  $game -> $target"
}
if ($missing) { Write-Host "`nNot found in Discord's list:"; $missing | ForEach-Object { Write-Host "  $_" } }
