$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class TW {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx, cy; }
  [StructLayout(LayoutKind.Sequential, Pack=1)] public struct BLENDFUNCTION {
    public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat;
  }
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern IntPtr FindWindow(string c, string w);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern IntPtr FindWindowEx(IntPtr p, IntPtr ca, string c, string w);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] public static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst,
    ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int flags);
  [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr dc);
  [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr o);

  public delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time);
  [DllImport("user32.dll")] public static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc cb, uint pid, uint tid, uint flags);
  [DllImport("user32.dll")] public static extern bool UnhookWinEvent(IntPtr hook);

  static WinEventProc _proc;
  static IntPtr _hookReorder, _hookForeground;
  static IntPtr _target;
  static int _last;

  public static void KeepOnTop(IntPtr target) {
    _target = target;
    _proc = new WinEventProc(OnWinEvent);
    _hookReorder = SetWinEventHook(0x8002, 0x8004, IntPtr.Zero, _proc, 0, 0, 0);
    _hookForeground = SetWinEventHook(0x0003, 0x0003, IntPtr.Zero, _proc, 0, 0, 0);
  }

  public static void StopKeepOnTop() {
    if (_hookReorder != IntPtr.Zero) { UnhookWinEvent(_hookReorder); _hookReorder = IntPtr.Zero; }
    if (_hookForeground != IntPtr.Zero) { UnhookWinEvent(_hookForeground); _hookForeground = IntPtr.Zero; }
    _target = IntPtr.Zero;
  }

  static void OnWinEvent(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time) {
    if (_target == IntPtr.Zero || hwnd == _target) { return; }
    int now = Environment.TickCount;
    if (now - _last < 2) { return; }
    _last = now;
    SetWindowPos(_target, (IntPtr)(-1), 0, 0, 0, 0, 0x0013);
  }
}
'@

try { [void][TW]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch { try { [void][TW]::SetProcessDPIAware() } catch {} }

$script:CfgDir  = Join-Path $env:APPDATA 'TaskbarWeather'
$script:CfgFile = Join-Path $CfgDir 'config.json'
if (-not (Test-Path $CfgDir)) { New-Item -ItemType Directory -Path $CfgDir -Force | Out-Null }

$script:Cfg = [ordered]@{
  lat = $null; lon = $null; place = $null; unit = 'C'; lang = 'auto'
  refreshMinutes = 15; offsetX = 8; width = 0; iconScale = 1.0; followTaskbar = $true
}
if (Test-Path $CfgFile) {
  try {
    $j = Get-Content $CfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($k in @($Cfg.Keys)) { if ($j.PSObject.Properties.Name -contains $k) { $Cfg[$k] = $j.$k } }
  } catch {}
}
function Save-Cfg { try { ($Cfg | ConvertTo-Json) | Set-Content -Path $CfgFile -Encoding UTF8 } catch {} }

$script:LogFile = Join-Path $CfgDir 'error.log'
function Write-Log([string]$msg) {
  try {
    Add-Content -Path $script:LogFile -Value ('{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg) -Encoding UTF8
    $lines = @(Get-Content -Path $script:LogFile -Encoding UTF8 -ErrorAction SilentlyContinue)
    if ($lines.Count -gt 50) { $lines[-50..-1] | Set-Content -Path $script:LogFile -Encoding UTF8 }
  } catch {}
}

$script:Strings = @{
  pl = @{
    refresh     = 'Odśwież teraz'
    changeLoc   = 'Zmień lokalizację...'
    autoLoc     = 'Lokalizacja automatyczna (IP)'
    unitsC      = 'Jednostki: Celsjusz'
    unitsF      = 'Jednostki: Fahrenheit'
    langSwitch  = 'Language: English'
    followTb    = 'Pokazuj tylko razem z paskiem zadań'
    autostart   = 'Uruchamiaj z Windows'
    quit        = 'Zamknij widget'
    noData      = "Brak danych pogodowych.`r`nKliknij, aby odświeżyć."
    lastFailed  = '(ostatnia próba pobrania nieudana)'
    feels       = 'odczuwalna'
    humidity    = 'Wilgotność'
    wind        = 'Wiatr'
    updated     = 'Aktualizacja'
    pickTitle   = 'Wybór lokalizacji'
    pickPrompt  = 'Wpisz nazwę miejscowości i naciśnij Enter:'
    search      = 'Szukaj'
    searching   = 'Szukam...'
    foundFmt    = 'Znaleziono: {0}'
    notFound    = 'Nic nie znaleziono. Spróbuj innej pisowni.'
    searchError = 'Błąd połączenia z wyszukiwarką.'
    ok          = 'Wybierz'
    cancel      = 'Anuluj'
    currentFmt  = 'Obecnie: {0}'
  }
  en = @{
    refresh     = 'Refresh now'
    changeLoc   = 'Change location...'
    autoLoc     = 'Automatic location (IP)'
    unitsC      = 'Units: Celsius'
    unitsF      = 'Units: Fahrenheit'
    langSwitch  = 'Język: polski'
    followTb    = 'Show only with the taskbar'
    autostart   = 'Start with Windows'
    quit        = 'Close widget'
    noData      = "No weather data.`r`nClick to refresh."
    lastFailed  = '(last fetch attempt failed)'
    feels       = 'feels like'
    humidity    = 'Humidity'
    wind        = 'Wind'
    updated     = 'Updated'
    pickTitle   = 'Choose location'
    pickPrompt  = 'Type a place name and press Enter:'
    search      = 'Search'
    searching   = 'Searching...'
    foundFmt    = 'Found: {0}'
    notFound    = 'Nothing found. Try a different spelling.'
    searchError = 'Could not reach the search service.'
    ok          = 'Select'
    cancel      = 'Cancel'
    currentFmt  = 'Current: {0}'
  }
}

function Resolve-Lang {
  $l = "$($Cfg.lang)".ToLower()
  if ($l -eq 'pl' -or $l -eq 'en') { return $l }
  if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'pl') { return 'pl' }
  return 'en'
}
$script:Lang = Resolve-Lang
$script:L = $Strings[$script:Lang]
function Set-Language([string]$l) {
  $Cfg.lang = $l
  $script:Lang = Resolve-Lang
  $script:L = $Strings[$script:Lang]
  Save-Cfg
}

$script:Wx = @{ ok = $false; temp = $null; code = -1; isDay = 1; feels = $null; hum = $null; wind = $null; place = ''; stamp = $null; fail = $false }

function Resolve-Auto {
  foreach ($u in @('https://ipwho.is/', 'https://ipapi.co/json/')) {
    try {
      $r = Invoke-RestMethod -Uri $u -TimeoutSec 15 -UserAgent 'TaskbarWeather/1.0'
      if ($null -ne $r.latitude -and $null -ne $r.longitude) {
        return @{ lat = [double]$r.latitude; lon = [double]$r.longitude; place = "$($r.city)" }
      }
    } catch {}
  }
  return $null
}

function Update-Weather {
  try {
    if ($null -eq $Cfg.lat -or $null -eq $Cfg.lon) {
      $loc = Resolve-Auto
      if ($null -eq $loc) { $Wx.fail = $true; return }
      $Cfg.lat = $loc.lat; $Cfg.lon = $loc.lon; $Cfg.place = $loc.place; Save-Cfg
    }
    $unit = if ($Cfg.unit -eq 'F') { 'fahrenheit' } else { 'celsius' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $u = 'https://api.open-meteo.com/v1/forecast?latitude={0}&longitude={1}&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day&temperature_unit={2}&wind_speed_unit=kmh&timezone=auto' -f `
      ([string]::Format($ci, '{0:0.####}', [double]$Cfg.lat)), ([string]::Format($ci, '{0:0.####}', [double]$Cfg.lon)), $unit
    $r = Invoke-RestMethod -Uri $u -TimeoutSec 20 -UserAgent 'TaskbarWeather/1.0'
    $c = $r.current
    $Wx.temp  = [math]::Round([double]$c.temperature_2m)
    $Wx.feels = [math]::Round([double]$c.apparent_temperature)
    $Wx.hum   = [int]$c.relative_humidity_2m
    $Wx.wind  = [math]::Round([double]$c.wind_speed_10m)
    $Wx.code  = [int]$c.weather_code
    $Wx.isDay = [int]$c.is_day
    $Wx.place = "$($Cfg.place)"
    $Wx.stamp = Get-Date
    $Wx.ok = $true
    $Wx.fail = $false
  } catch {
    $Wx.fail = $true
    if ($null -eq $Wx.stamp) { $Wx.ok = $false }
    Write-Log ('pobieranie: [{0}] {1}' -f $_.Exception.GetType().Name, $_.Exception.Message)
  }
}

function Get-Cat([int]$code) {
  switch ($code) {
    0 { 'clear' } 1 { 'partly' } 2 { 'partly' } 3 { 'cloud' }
    45 { 'fog' } 48 { 'fog' }
    51 { 'drizzle' } 53 { 'drizzle' } 55 { 'drizzle' } 56 { 'drizzle' } 57 { 'drizzle' }
    61 { 'rain' } 63 { 'rain' } 65 { 'rain' } 66 { 'rain' } 67 { 'rain' }
    80 { 'rain' } 81 { 'rain' } 82 { 'rain' }
    71 { 'snow' } 73 { 'snow' } 75 { 'snow' } 77 { 'snow' } 85 { 'snow' } 86 { 'snow' }
    95 { 'storm' } 96 { 'storm' } 99 { 'storm' }
    default { 'cloud' }
  }
}

function Get-Desc([int]$code) {
  if ($script:Lang -eq 'pl') {
    switch ($code) {
      0 { 'Bezchmurnie' } 1 { 'Przeważnie słonecznie' } 2 { 'Częściowe zachmurzenie' } 3 { 'Zachmurzenie' }
      45 { 'Mgła' } 48 { 'Mgła osadzająca szron' }
      51 { 'Słaba mżawka' } 53 { 'Mżawka' } 55 { 'Silna mżawka' } 56 { 'Marznąca mżawka' } 57 { 'Marznąca mżawka' }
      61 { 'Słaby deszcz' } 63 { 'Deszcz' } 65 { 'Silny deszcz' } 66 { 'Marznący deszcz' } 67 { 'Marznący deszcz' }
      71 { 'Słaby śnieg' } 73 { 'Śnieg' } 75 { 'Silny śnieg' } 77 { 'Krupy śnieżne' }
      80 { 'Przelotny deszcz' } 81 { 'Przelotny deszcz' } 82 { 'Ulewa' }
      85 { 'Przelotny śnieg' } 86 { 'Przelotny śnieg' }
      95 { 'Burza' } 96 { 'Burza z gradem' } 99 { 'Burza z gradem' }
      default { 'Pogoda' }
    }
  } else {
    switch ($code) {
      0 { 'Clear sky' } 1 { 'Mainly clear' } 2 { 'Partly cloudy' } 3 { 'Overcast' }
      45 { 'Fog' } 48 { 'Rime fog' }
      51 { 'Light drizzle' } 53 { 'Drizzle' } 55 { 'Dense drizzle' } 56 { 'Freezing drizzle' } 57 { 'Freezing drizzle' }
      61 { 'Light rain' } 63 { 'Rain' } 65 { 'Heavy rain' } 66 { 'Freezing rain' } 67 { 'Freezing rain' }
      71 { 'Light snow' } 73 { 'Snow' } 75 { 'Heavy snow' } 77 { 'Snow grains' }
      80 { 'Rain showers' } 81 { 'Rain showers' } 82 { 'Violent showers' }
      85 { 'Snow showers' } 86 { 'Snow showers' }
      95 { 'Thunderstorm' } 96 { 'Thunderstorm with hail' } 99 { 'Thunderstorm with hail' }
      default { 'Weather' }
    }
  }
}

function Get-IsLightTaskbar {
  try {
    $v = Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name SystemUsesLightTheme -ErrorAction Stop
    return ([int]$v.SystemUsesLightTheme -eq 1)
  } catch { return $false }
}

$script:fg = [System.Drawing.Color]::FromArgb(255, 255, 255, 255)
function Refresh-Theme {
  $script:fg = if (Get-IsLightTaskbar) { [System.Drawing.Color]::FromArgb(255, 26, 26, 26) }
               else { [System.Drawing.Color]::FromArgb(255, 255, 255, 255) }
}
Refresh-Theme

function Draw-Icon($g, [float]$x, [float]$y, [float]$s, [string]$cat, [bool]$isDay, $col) {
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $pen = New-Object System.Drawing.Pen($col, [math]::Max(1.3, $s * 0.085))
  $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
  $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
  $br = New-Object System.Drawing.SolidBrush($col)

  function _sun($cx, $cy, $r) {
    $g.FillEllipse($br, $cx - $r, $cy - $r, $r * 2, $r * 2)
    for ($i = 0; $i -lt 8; $i++) {
      $a = $i * [math]::PI / 4
      $x1 = $cx + [math]::Cos($a) * ($r * 1.45); $y1 = $cy + [math]::Sin($a) * ($r * 1.45)
      $x2 = $cx + [math]::Cos($a) * ($r * 2.05); $y2 = $cy + [math]::Sin($a) * ($r * 2.05)
      $g.DrawLine($pen, [single]$x1, [single]$y1, [single]$x2, [single]$y2)
    }
  }
  function _moon($cx, $cy, $r) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddEllipse([single]($cx - $r), [single]($cy - $r), [single]($r * 2), [single]($r * 2))
    $reg = New-Object System.Drawing.Region($path)
    $p2 = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p2.AddEllipse([single]($cx - $r * 0.35), [single]($cy - $r * 1.35), [single]($r * 2), [single]($r * 2))
    $reg.Exclude($p2)
    $g.FillRegion($br, $reg)
    $reg.Dispose(); $path.Dispose(); $p2.Dispose()
  }
  function _cloud($cx, $cy, $w) {
    $bottom = $cy + $w * 0.21
    $r1 = $w * 0.185; $r2 = $w * 0.235; $R = $w * 0.285
    $lC = $cx - $w * 0.27; $rC = $cx + $w * 0.25; $tC = $cx - $w * 0.01
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.FillMode = [System.Drawing.Drawing2D.FillMode]::Winding
    $path.AddEllipse([single]($lC - $r1), [single]($bottom - 2 * $r1), [single](2 * $r1), [single](2 * $r1))
    $path.AddEllipse([single]($rC - $r2), [single]($bottom - 2 * $r2), [single](2 * $r2), [single](2 * $r2))
    $path.AddEllipse([single]($tC - $R), [single]($bottom - $w * 0.07 - 2 * $R), [single](2 * $R), [single](2 * $R))
    $path.AddRectangle((New-Object System.Drawing.RectangleF([single]$lC, [single]($bottom - $r1), [single]($rC - $lC), [single]$r1)))
    $g.FillPath($br, $path)
    $path.Dispose()
  }

  $cx = $x + $s / 2.0
  $cy = $y + $s / 2.0

  switch ($cat) {
    'clear' {
      if ($isDay) { _sun $cx $cy ($s * 0.22) } else { _moon $cx $cy ($s * 0.30) }
    }
    'partly' {
      if ($isDay) { _sun ($x + $s * 0.33) ($y + $s * 0.33) ($s * 0.155) }
      else { _moon ($x + $s * 0.34) ($y + $s * 0.33) ($s * 0.20) }
      _cloud ($cx + $s * 0.07) ($cy + $s * 0.16) ($s * 0.72)
    }
    'cloud'   { _cloud $cx ($cy - $s * 0.02) ($s * 0.86) }
    'fog' {
      _cloud $cx ($cy - $s * 0.14) ($s * 0.80)
      for ($i = 0; $i -lt 2; $i++) {
        $yy = $y + $s * (0.70 + $i * 0.16)
        $g.DrawLine($pen, [single]($x + $s * 0.18), [single]$yy, [single]($x + $s * 0.82), [single]$yy)
      }
    }
    'drizzle' {
      _cloud $cx ($cy - $s * 0.14) ($s * 0.80)
      for ($i = 0; $i -lt 3; $i++) {
        $xx = $x + $s * (0.28 + $i * 0.22)
        $g.FillEllipse($br, [single]$xx, [single]($y + $s * 0.70), [single]($s * 0.09), [single]($s * 0.09))
      }
    }
    'rain' {
      _cloud $cx ($cy - $s * 0.16) ($s * 0.80)
      for ($i = 0; $i -lt 3; $i++) {
        $xx = $x + $s * (0.30 + $i * 0.21)
        $g.DrawLine($pen, [single]$xx, [single]($y + $s * 0.66), [single]($xx - $s * 0.08), [single]($y + $s * 0.90))
      }
    }
    'snow' {
      _cloud $cx ($cy - $s * 0.16) ($s * 0.80)
      for ($i = 0; $i -lt 3; $i++) {
        $xx = $x + $s * (0.30 + $i * 0.21); $yy = $y + $s * 0.78
        $r = $s * 0.09
        $g.DrawLine($pen, [single]($xx - $r), [single]$yy, [single]($xx + $r), [single]$yy)
        $g.DrawLine($pen, [single]$xx, [single]($yy - $r), [single]$xx, [single]($yy + $r))
      }
    }
    'storm' {
      _cloud $cx ($cy - $s * 0.18) ($s * 0.80)
      $pts = @(
        (New-Object System.Drawing.PointF([single]($x + $s * 0.52), [single]($y + $s * 0.56))),
        (New-Object System.Drawing.PointF([single]($x + $s * 0.34), [single]($y + $s * 0.80))),
        (New-Object System.Drawing.PointF([single]($x + $s * 0.48), [single]($y + $s * 0.80))),
        (New-Object System.Drawing.PointF([single]($x + $s * 0.40), [single]($y + $s * 0.99))),
        (New-Object System.Drawing.PointF([single]($x + $s * 0.66), [single]($y + $s * 0.72))),
        (New-Object System.Drawing.PointF([single]($x + $s * 0.52), [single]($y + $s * 0.72)))
      )
      $g.FillPolygon($br, $pts)
    }
  }
  $pen.Dispose(); $br.Dispose()
}

$form = New-Object System.Windows.Forms.Form
$form.FormBorderStyle = 'None'
$form.ShowInTaskbar = $false
$form.StartPosition = 'Manual'
$form.TopMost = $true
$form.Size = New-Object System.Drawing.Size(120, 40)
$form.Location = New-Object System.Drawing.Point(-3000, -3000)
$form.Text = 'TaskbarWeather'

$script:geom = @{ x = 0; y = 0; w = 0; h = 0 }
$script:lastSig = ''
$script:hidden = $false

function New-UIFont([single]$px) {
  foreach ($n in @('Segoe UI Variable Text', 'Segoe UI')) {
    try {
      $f = New-Object System.Drawing.Font($n, $px, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
      if ($f.Name -eq $n) { return $f }
      $f.Dispose()
    } catch {}
  }
  return New-Object System.Drawing.Font('Segoe UI', $px, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
}

function Get-Metrics([int]$tbH) {
  $sc = [double]$Cfg.iconScale
  if ($sc -le 0) { $sc = 1.0 }
  return @{
    icon = [math]::Max(12, [int][math]::Round($tbH * 0.40 * $sc))
    pad  = [math]::Max(5, [int][math]::Round($tbH * 0.15))
    gap  = [math]::Max(3, [int][math]::Round($tbH * 0.08))
    fpx  = [math]::Max(10.0, [double]$tbH * 0.26)
  }
}

function Get-DisplayText {
  if ($Wx.ok) { return ('{0}{1}' -f $Wx.temp, [char]0x00B0) }
  return ('--' + [char]0x00B0)
}

function Test-StaleData {
  if (-not $Wx.ok -or $null -eq $Wx.stamp) { return $false }
  return (((Get-Date) - $Wx.stamp).TotalHours -gt 3)
}

function Measure-TextWidth([string]$txt, $font) {
  $probe = New-Object System.Drawing.Bitmap(1, 1)
  $pg = [System.Drawing.Graphics]::FromImage($probe)
  $pg.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $sz = $pg.MeasureString($txt, $font)
  $pg.Dispose(); $probe.Dispose()
  return $sz
}

function Measure-WidgetWidth([int]$tbH) {
  if ($Cfg.width -and [int]$Cfg.width -gt 0) { return [int]$Cfg.width }
  $m = Get-Metrics $tbH
  $font = New-UIFont ([single]$m.fpx)
  $sz = Measure-TextWidth (Get-DisplayText) $font
  $font.Dispose()
  return $m.pad + $m.icon + $m.gap + [int][math]::Ceiling($sz.Width) + $m.pad
}

function Render-Widget {
  $wpx = [int]$script:geom.w
  $hpx = [int]$script:geom.h
  if ($wpx -le 0 -or $hpx -le 0) { return }

  $bmp = New-Object System.Drawing.Bitmap($wpx, $hpx, ([System.Drawing.Imaging.PixelFormat]::Format32bppPArgb))
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $g.Clear([System.Drawing.Color]::Transparent)

  $hit = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(1, 0, 0, 0))
  $g.FillRectangle($hit, 0, 0, $wpx, $hpx)
  $hit.Dispose()

  $m = Get-Metrics $hpx
  $font = New-UIFont ([single]$m.fpx)
  $txt = Get-DisplayText
  $sz = Measure-TextWidth $txt $font

  $cat = if ($Wx.ok) { Get-Cat $Wx.code } else { 'cloud' }
  $col = if (-not $Wx.ok) { [System.Drawing.Color]::FromArgb(140, $script:fg) }
         elseif (Test-StaleData) { [System.Drawing.Color]::FromArgb(165, $script:fg) }
         else { $script:fg }

  Draw-Icon $g ([single]$m.pad) ([single](($hpx - $m.icon) / 2.0)) ([single]$m.icon) $cat ($Wx.isDay -eq 1) $col

  $br = New-Object System.Drawing.SolidBrush($col)
  $g.DrawString($txt, $font, $br, [single]($m.pad + $m.icon + $m.gap), [single](($hpx - $sz.Height) / 2.0))
  $br.Dispose(); $font.Dispose(); $g.Dispose()

  $hBmp = [IntPtr]::Zero; $screenDC = [IntPtr]::Zero; $memDC = [IntPtr]::Zero; $old = [IntPtr]::Zero
  try {
    $hBmp = $bmp.GetHbitmap([System.Drawing.Color]::FromArgb(0))
    $screenDC = [TW]::GetDC([IntPtr]::Zero)
    $memDC = [TW]::CreateCompatibleDC($screenDC)
    $old = [TW]::SelectObject($memDC, $hBmp)

    $size = New-Object TW+SIZE; $size.cx = $wpx; $size.cy = $hpx
    $src = New-Object TW+POINT; $src.X = 0; $src.Y = 0
    $dst = New-Object TW+POINT; $dst.X = [int]$script:geom.x; $dst.Y = [int]$script:geom.y
    $bf = New-Object TW+BLENDFUNCTION
    $bf.BlendOp = 0; $bf.BlendFlags = 0; $bf.SourceConstantAlpha = 255; $bf.AlphaFormat = 1
    [void][TW]::UpdateLayeredWindow($form.Handle, $screenDC, [ref]$dst, [ref]$size, $memDC, [ref]$src, 0, [ref]$bf, 2)
  } finally {
    if ($memDC -ne [IntPtr]::Zero) { [void][TW]::SelectObject($memDC, $old); [void][TW]::DeleteDC($memDC) }
    if ($hBmp -ne [IntPtr]::Zero) { [void][TW]::DeleteObject($hBmp) }
    if ($screenDC -ne [IntPtr]::Zero) { [void][TW]::ReleaseDC([IntPtr]::Zero, $screenDC) }
    $bmp.Dispose()
  }
}

function Test-TaskbarVisible {
  try {
    $tray = [TW]::FindWindow('Shell_TrayWnd', $null)
    if ($tray -eq [IntPtr]::Zero) { return $false }
    if (-not [TW]::IsWindowVisible($tray)) { return $false }
    $r = New-Object TW+RECT
    if (-not [TW]::GetWindowRect($tray, [ref]$r)) { return $false }
    $tw = $r.Right - $r.Left
    $th = $r.Bottom - $r.Top
    if ($tw -lt 1 -or $th -lt 1) { return $false }
    $scr = [System.Windows.Forms.Screen]::FromHandle($tray).Bounds
    $ovX = [math]::Min($r.Right, $scr.Right) - [math]::Max($r.Left, $scr.Left)
    $ovY = [math]::Min($r.Bottom, $scr.Bottom) - [math]::Max($r.Top, $scr.Top)
    if ($ovX -lt ($tw / 2) -or $ovY -lt ($th / 2)) { return $false }
    $p = New-Object TW+POINT
    $p.X = $r.Left + [math]::Max(4, [int]($tw / 8))
    $p.Y = $r.Top + [int]($th / 2)
    $hit = [TW]::WindowFromPoint($p)
    if ($hit -eq [IntPtr]::Zero) { return $false }
    $root = [TW]::GetAncestor($hit, 2)
    if ($root -eq $tray -or $root -eq $form.Handle) { return $true }
    $trayPid = 0; $rootPid = 0
    [void][TW]::GetWindowThreadProcessId($tray, [ref]$trayPid)
    [void][TW]::GetWindowThreadProcessId($root, [ref]$rootPid)
    if ($rootPid -eq $trayPid) { return $true }
    $rr = New-Object TW+RECT
    if (-not [TW]::GetWindowRect($root, [ref]$rr)) { return $true }
    if (-not ($rr.Left -le $scr.Left -and $rr.Top -le $scr.Top -and $rr.Right -ge $scr.Right -and $rr.Bottom -ge $scr.Bottom)) { return $true }
    $sb = New-Object System.Text.StringBuilder 256
    [void][TW]::GetClassName($root, $sb, 256)
    $name = try { (Get-Process -Id $rootPid -ErrorAction Stop).ProcessName } catch { "pid $rootPid" }
    $script:coverInfo = '{0} / {1}' -f $sb.ToString(), $name
    return $false
  } catch { return $true }
}

$script:coverInfo = ''

function Set-WidgetHidden([bool]$hide) {
  if ($hide -eq $script:hidden) { return }
  $script:hidden = $hide
  if ($hide) { Write-Log ('ukrycie, pasek zaslania: {0}' -f $script:coverInfo) }
  $flags = if ($hide) { 0x0093 } else { 0x0053 }
  [void][TW]::SetWindowPos($form.Handle, [IntPtr](-1), 0, 0, 0, 0, $flags)
}

$script:hideStrikes = 0
$script:pendingX = $null
$script:ownerTray = [IntPtr]::Zero

function Place-Widget {
  if ($Cfg.followTaskbar) {
    if (Test-TaskbarVisible) {
      $script:hideStrikes = 0
    } else {
      $script:hideStrikes++
      if ($script:hideStrikes -ge 2) {
        Set-WidgetHidden $true
        return
      }
    }
  }
  Set-WidgetHidden $false

  $tray = [TW]::FindWindow('Shell_TrayWnd', $null)
  if ($tray -ne [IntPtr]::Zero -and $tray -ne $script:ownerTray) {
    [void][TW]::SetWindowLongPtr($form.Handle, -8, $tray)
    $script:ownerTray = $tray
    [void][TW]::SetWindowPos($form.Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013)
  }
  $tbr = New-Object TW+RECT
  $haveTb = ($tray -ne [IntPtr]::Zero) -and [TW]::GetWindowRect($tray, [ref]$tbr)

  if ($haveTb) {
    $top = $tbr.Top
    $tbH = $tbr.Bottom - $tbr.Top
    $rightEdge = $tbr.Right
    $notify = [TW]::FindWindowEx($tray, [IntPtr]::Zero, 'TrayNotifyWnd', $null)
    if ($notify -ne [IntPtr]::Zero) {
      $nr = New-Object TW+RECT
      if ([TW]::GetWindowRect($notify, [ref]$nr)) { $rightEdge = $nr.Left }
    }
  } else {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $tbH = [math]::Max(32, $b.Bottom - $wa.Bottom)
    $top = $b.Bottom - $tbH
    $rightEdge = $b.Right
  }
  if ($tbH -lt 24) { $tbH = 24 }

  $wpx = Measure-WidgetWidth $tbH
  $x = [math]::Max(0, $rightEdge - $wpx - [int]$Cfg.offsetX)
  if ($null -ne $script:geom -and $x -ne $script:geom.x -and $x -ne $script:pendingX) {
    $script:pendingX = $x
    $x = $script:geom.x
  }
  $script:geom = @{ x = $x; y = $top; w = $wpx; h = $tbH }

  $sig = '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}' -f $x, $top, $wpx, $tbH, $Wx.ok, $Wx.temp, $Wx.code, $Wx.isDay, $script:fg.ToArgb(), (Test-StaleData)
  if ($sig -ne $script:lastSig) {
    Render-Widget
    $script:lastSig = $sig
  }

  [void][TW]::SetWindowPos($form.Handle, [IntPtr](-1), 0, 0, 0, 0, 0x0013)
}

$tip = New-Object System.Windows.Forms.ToolTip
$tip.InitialDelay = 350; $tip.ReshowDelay = 200; $tip.AutoPopDelay = 15000

function Set-Tip {
  if ($Wx.ok) {
    $deg = [char]0x00B0
    $t = "{0}`r`n{1} {2}{3}{4}  ({5} {6}{3}{4})`r`n{7} {8}%   {9} {10} km/h`r`n{11} {12}" -f `
      $Wx.place, (Get-Desc $Wx.code), $Wx.temp, $deg, $Cfg.unit, $L.feels, $Wx.feels,
      $L.humidity, $Wx.hum, $L.wind, $Wx.wind, $L.updated, $Wx.stamp.ToString('HH:mm')
  } else {
    $t = $L.noData
  }
  if ($Wx.fail -and $Wx.ok) { $t += "`r`n" + $L.lastFailed }
  $tip.SetToolTip($form, $t)
}

function Sync-All {
  Set-Tip
  $script:lastSig = ''
  Place-Widget
}

$script:retryStep = 0
function Invoke-Refresh {
  Update-Weather
  Sync-All
  if ($Wx.fail) {
    $script:retryStep = [math]::Min($script:retryStep + 1, 5)
    $script:tRetry.Interval = @(30, 60, 120, 240, 300)[$script:retryStep - 1] * 1000
    $script:tRetry.Start()
  } else {
    $script:retryStep = 0
    $script:tRetry.Stop()
  }
}

function Format-PlaceLabel($g) {
  $parts = @("$($g.name)")
  if ($g.admin1 -and "$($g.admin1)" -ne "$($g.name)") { $parts += "$($g.admin1)" }
  if ($g.country) { $parts += "$($g.country)" }
  return ($parts -join ', ')
}

function Show-PlacePicker {
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = $L.pickTitle
  $dlg.ClientSize = New-Object System.Drawing.Size(520, 400)
  $dlg.StartPosition = 'CenterScreen'
  $dlg.FormBorderStyle = 'FixedDialog'
  $dlg.MaximizeBox = $false
  $dlg.MinimizeBox = $false
  $dlg.TopMost = $true
  $dlg.Font = New-Object System.Drawing.Font('Segoe UI', 9)

  $lbl = New-Object System.Windows.Forms.Label
  $lbl.Text = $L.pickPrompt
  $lbl.SetBounds(12, 12, 496, 18)

  $txt = New-Object System.Windows.Forms.TextBox
  $txt.SetBounds(12, 34, 390, 24)

  $btnFind = New-Object System.Windows.Forms.Button
  $btnFind.Text = $L.search
  $btnFind.SetBounds(410, 33, 98, 26)

  $list = New-Object System.Windows.Forms.ListBox
  $list.SetBounds(12, 68, 496, 266)
  $list.IntegralHeight = $false

  $status = New-Object System.Windows.Forms.Label
  $status.SetBounds(12, 344, 320, 18)
  if ($Cfg.place) { $status.Text = ($L.currentFmt -f $Cfg.place) }

  $btnOk = New-Object System.Windows.Forms.Button
  $btnOk.Text = $L.ok
  $btnOk.SetBounds(308, 364, 98, 28)
  $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
  $btnOk.Enabled = $false

  $btnCancel = New-Object System.Windows.Forms.Button
  $btnCancel.Text = $L.cancel
  $btnCancel.SetBounds(410, 364, 98, 28)
  $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

  $script:pickResults = @()
  $doSearch = {
    $q = $txt.Text.Trim()
    if ($q.Length -lt 2) { return }
    $status.Text = $L.searching
    $dlg.Refresh()
    try {
      $u = 'https://geocoding-api.open-meteo.com/v1/search?count=20&format=json&language={0}&name={1}' -f `
        $script:Lang, [uri]::EscapeDataString($q)
      $r = Invoke-RestMethod -Uri $u -TimeoutSec 20 -UserAgent 'TaskbarWeather/1.0'
      $list.Items.Clear()
      $script:pickResults = @()
      if ($r.results) {
        foreach ($g in $r.results) {
          $script:pickResults += $g
          [void]$list.Items.Add((Format-PlaceLabel $g))
        }
        $status.Text = ($L.foundFmt -f $list.Items.Count)
        $list.SelectedIndex = 0
      } else {
        $status.Text = $L.notFound
        $btnOk.Enabled = $false
      }
    } catch {
      $status.Text = $L.searchError
      $btnOk.Enabled = $false
    }
  }

  $btnFind.add_Click($doSearch)
  $txt.add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $e.SuppressKeyPress = $true; & $doSearch }
  })
  $list.add_SelectedIndexChanged({ $btnOk.Enabled = ($list.SelectedIndex -ge 0) })
  $list.add_DoubleClick({
    if ($list.SelectedIndex -ge 0) { $dlg.DialogResult = [System.Windows.Forms.DialogResult]::OK; $dlg.Close() }
  })
  $dlg.CancelButton = $btnCancel

  $dlg.Controls.AddRange(@($lbl, $txt, $btnFind, $list, $status, $btnOk, $btnCancel))
  $dlg.add_Shown({ $dlg.Activate(); $txt.Focus() })

  $res = $dlg.ShowDialog()
  $picked = $null
  if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $list.SelectedIndex -ge 0) {
    $picked = $script:pickResults[$list.SelectedIndex]
  }
  $dlg.Dispose()
  return $picked
}

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miRefresh = $menu.Items.Add('refresh')
$miPlace   = $menu.Items.Add('place')
$miAuto    = $menu.Items.Add('auto')
$miUnit    = $menu.Items.Add('unit')
$miLang    = $menu.Items.Add('lang')
$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) | Out-Null
$miFollow  = $menu.Items.Add('follow')
$miStart   = $menu.Items.Add('start')
$miExit    = $menu.Items.Add('exit')

$miRefresh.add_Click({ Invoke-Refresh })

$miPlace.add_Click({
  $g = Show-PlacePicker
  if ($null -eq $g) { return }
  $Cfg.lat = [double]$g.latitude
  $Cfg.lon = [double]$g.longitude
  $Cfg.place = Format-PlaceLabel $g
  Save-Cfg
  Invoke-Refresh
})

$miAuto.add_Click({
  $Cfg.lat = $null; $Cfg.lon = $null; $Cfg.place = $null; Save-Cfg
  Invoke-Refresh
})

$miUnit.add_Click({
  $Cfg.unit = if ($Cfg.unit -eq 'C') { 'F' } else { 'C' }
  Save-Cfg; Invoke-Refresh
})

$miLang.add_Click({
  Set-Language $(if ($script:Lang -eq 'pl') { 'en' } else { 'pl' })
  Sync-All
})

$miFollow.add_Click({
  $Cfg.followTaskbar = -not [bool]$Cfg.followTaskbar
  Save-Cfg
  Place-Widget
})

$script:RunKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
$script:RunName = 'TaskbarWeather'
function Test-Autostart {
  try { return $null -ne (Get-ItemProperty -Path $RunKey -Name $RunName -ErrorAction Stop) } catch { return $false }
}
$miStart.add_Click({
  if (Test-Autostart) {
    Remove-ItemProperty -Path $RunKey -Name $RunName -ErrorAction SilentlyContinue
  } else {
    $exe = Join-Path $PSScriptRoot 'TaskbarWeather.exe'
    $cmd = if (Test-Path $exe) { '"{0}"' -f $exe } else { 'wscript.exe "{0}"' -f (Join-Path $PSScriptRoot 'start-weather.vbs') }
    Set-ItemProperty -Path $RunKey -Name $RunName -Value $cmd
  }
})

$miExit.add_Click({ $form.Close() })

$menu.add_Opening({
  $miRefresh.Text = $L.refresh
  $miPlace.Text   = $L.changeLoc
  $miAuto.Text    = $L.autoLoc
  $miUnit.Text    = if ($Cfg.unit -eq 'C') { $L.unitsF } else { $L.unitsC }
  $miLang.Text    = $L.langSwitch
  $miFollow.Text  = $L.followTb
  $miStart.Text   = $L.autostart
  $miExit.Text    = $L.quit
  $miFollow.Checked = [bool]$Cfg.followTaskbar
  $miStart.Checked = Test-Autostart
})
$form.ContextMenuStrip = $menu

$form.add_MouseClick({
  param($s, $e)
  if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Invoke-Refresh }
})

$script:tRetry = New-Object System.Windows.Forms.Timer
$script:tRetry.Interval = 30000
$script:tRetry.add_Tick({ $script:tRetry.Stop(); Invoke-Refresh })

$tData = New-Object System.Windows.Forms.Timer
$tData.Interval = [math]::Max(1, [int]$Cfg.refreshMinutes) * 60 * 1000
$tData.add_Tick({ Invoke-Refresh })

$tAnchor = New-Object System.Windows.Forms.Timer
$tAnchor.Interval = 1000
$tAnchor.add_Tick({ Refresh-Theme; Place-Widget })


$form.add_Shown({
  try {
    $ex = [TW]::GetWindowLong($form.Handle, -20)
    [void][TW]::SetWindowLong($form.Handle, -20, ($ex -bor 0x00080000 -bor 0x00000080))
    [TW]::KeepOnTop($form.Handle)
    Place-Widget
    Invoke-Refresh
    $tData.Start()
    $tAnchor.Start()
  } catch {
    Write-Log ('start BLAD: [{0}] {1}' -f $_.Exception.GetType().Name, $_.Exception.Message)
  }
})

$script:powerHandler = [Microsoft.Win32.PowerModeChangedEventHandler]{
  param($s, $e)
  if ($e.Mode -eq [Microsoft.Win32.PowerModes]::Resume) { Invoke-Refresh }
}
[Microsoft.Win32.SystemEvents]::add_PowerModeChanged($script:powerHandler)

$form.add_FormClosed({
  $tData.Stop(); $tAnchor.Stop(); $script:tRetry.Stop()
  try { [TW]::StopKeepOnTop() } catch {}
  try { [Microsoft.Win32.SystemEvents]::remove_PowerModeChanged($script:powerHandler) } catch {}
})

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::Run($form)
