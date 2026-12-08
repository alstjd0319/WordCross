# WordCross 앱 아이콘 PNG 만들기 (Windows). 먼저 `node make_icons.js` 로 SVG 를 만든다.
# Edge(headless)로 SVG 를 1024px 로 그린 뒤(앱 글꼴 Jua·Fredoka 사용), 크기마다 줄여 안드로이드·iOS 폴더에 넣는다.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$here = $PSScriptRoot
$app = Split-Path $here -Parent
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$fonts = ([Uri](Join-Path $app 'assets\fonts')).AbsoluteUri
$tmp = Join-Path $env:TEMP 'wordcross_icons'
New-Item -ItemType Directory -Force $tmp | Out-Null

function Render-Master([string]$name) {
  $svg = Get-Content (Join-Path $here "$name.svg") -Raw -Encoding UTF8
  # 맨 바깥 <svg> 의 크기만 1024 로 (안쪽 칸의 width·height 는 그대로)
  $svg = ([regex]'width="\d+" height="\d+"').Replace($svg, 'width="1024" height="1024"', 1)
  $html = "<!doctype html><html><head><meta charset='utf-8'><style>" +
    "@font-face{font-family:Jua;src:url('$fonts/Jua-Regular.ttf')}" +
    "@font-face{font-family:Fredoka;src:url('$fonts/Fredoka-Variable.ttf')}" +
    "html,body{margin:0;background:transparent;overflow:hidden}</style></head><body>$svg</body></html>"
  $htmlPath = Join-Path $tmp "$name.html"
  [IO.File]::WriteAllText($htmlPath, $html, [Text.UTF8Encoding]::new($false))
  $png = Join-Path $tmp "$name.png"
  # Edge 는 진행 메시지를 오류 출력으로 내보내므로 따로 띄워 끝날 때까지 기다린다
  $args = @('--headless', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files', '--default-background-color=00000000',
    '--window-size=1024,1024', "--screenshot=`"$png`"", ([Uri]$htmlPath).AbsoluteUri)
  Start-Process -FilePath $edge -ArgumentList $args -Wait -WindowStyle Hidden
  if (-not (Test-Path $png)) { throw "렌더 실패: $name" }
  return $png
}

# 큰 그림을 size px 로 줄여 저장. opaque 면 크림색 바탕에 그려 투명도를 없앤다 (iOS 는 투명 금지).
function Save-Resized([string]$master, [int]$size, [string]$out, [bool]$opaque = $false) {
  $src = [Drawing.Image]::FromFile($master)
  $bmp = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
  $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
  if ($opaque) { $g.Clear([Drawing.Color]::FromArgb(255, 0xFF, 0xF5, 0xE3)) } else { $g.Clear([Drawing.Color]::Transparent) }
  $g.DrawImage($src, 0, 0, $size, $size)
  New-Item -ItemType Directory -Force (Split-Path $out -Parent) | Out-Null
  $bmp.Save($out, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose(); $src.Dispose()
}

$legacy = Render-Master 'icon_legacy'
$fore = Render-Master 'icon_foreground'
$notif = Render-Master 'icon_notification'
$full = Render-Master 'icon_full'

$res = Join-Path $app 'android\app\src\main\res'
$dens = @{ mdpi = 1.0; hdpi = 1.5; xhdpi = 2.0; xxhdpi = 3.0; xxxhdpi = 4.0 }
foreach ($d in $dens.Keys) {
  $f = $dens[$d]
  Save-Resized $legacy ([int](48 * $f)) (Join-Path $res "mipmap-$d\ic_launcher.png")
  Save-Resized $fore ([int](108 * $f)) (Join-Path $res "mipmap-$d\ic_launcher_foreground.png")
  Save-Resized $notif ([int](24 * $f)) (Join-Path $res "drawable-$d\ic_stat_wordcross.png")
}

$ios = Join-Path $app 'ios\Runner\Assets.xcassets\AppIcon.appiconset'
$iosSizes = @{
  'Icon-App-20x20@1x.png' = 20; 'Icon-App-20x20@2x.png' = 40; 'Icon-App-20x20@3x.png' = 60
  'Icon-App-29x29@1x.png' = 29; 'Icon-App-29x29@2x.png' = 58; 'Icon-App-29x29@3x.png' = 87
  'Icon-App-40x40@1x.png' = 40; 'Icon-App-40x40@2x.png' = 80; 'Icon-App-40x40@3x.png' = 120
  'Icon-App-60x60@2x.png' = 120; 'Icon-App-60x60@3x.png' = 180
  'Icon-App-76x76@1x.png' = 76; 'Icon-App-76x76@2x.png' = 152; 'Icon-App-83.5x83.5@2x.png' = 167
  'Icon-App-1024x1024@1x.png' = 1024
}
foreach ($k in $iosSizes.Keys) { Save-Resized $full $iosSizes[$k] (Join-Path $ios $k) $true }

# 스토어·발표 자료용 512px
Save-Resized $full 512 (Join-Path $here 'icon_store_512.png') $true
Write-Output 'ok'
