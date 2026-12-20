# Renders Properties\Thumbnail.png (the mod icon) with WPF. Same style as Unlimited Power Lines.
#   pwsh -NoProfile -STA -File Properties\make-thumbnail.ps1
param(
    [string]$Out = (Join-Path $PSScriptRoot 'Thumbnail.png'),
    [int]$Size = 1024
)

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase
$ErrorActionPreference = 'Stop'

$S = 1024.0   # design space; the output is scaled to $Size

# ---------- helpers ----------
function New-Color([string]$hex) { [System.Windows.Media.ColorConverter]::ConvertFromString($hex) }

function New-Solid([string]$hex) {
    $b = [System.Windows.Media.SolidColorBrush]::new((New-Color $hex)); $b.Freeze(); $b
}

function New-Linear([object[]]$stops, [double]$x1, [double]$y1, [double]$x2, [double]$y2) {
    $g = [System.Windows.Media.LinearGradientBrush]::new()
    $g.StartPoint = [System.Windows.Point]::new($x1, $y1)
    $g.EndPoint = [System.Windows.Point]::new($x2, $y2)
    foreach ($s in $stops) { $g.GradientStops.Add([System.Windows.Media.GradientStop]::new((New-Color $s[0]), [double]$s[1])) }
    $g.Freeze(); $g
}

function New-Radial([object[]]$stops) {
    $g = [System.Windows.Media.RadialGradientBrush]::new()
    foreach ($s in $stops) { $g.GradientStops.Add([System.Windows.Media.GradientStop]::new((New-Color $s[0]), [double]$s[1])) }
    $g.Freeze(); $g
}

function New-Glow([string]$hex, [double]$radius, [double]$opacity = 1.0) {
    $e = [System.Windows.Media.Effects.DropShadowEffect]::new()
    $e.Color = New-Color $hex; $e.BlurRadius = $radius; $e.ShadowDepth = 0; $e.Opacity = $opacity
    $e
}

function Add-Rect($canvas, [double]$x, [double]$y, [double]$w, [double]$h, $fill, [double]$opacity = 1.0) {
    $r = [System.Windows.Shapes.Rectangle]::new()
    $r.Width = $w; $r.Height = $h; $r.Fill = $fill; $r.Opacity = $opacity
    [System.Windows.Controls.Canvas]::SetLeft($r, $x); [System.Windows.Controls.Canvas]::SetTop($r, $y)
    [void]$canvas.Children.Add($r)
}

function Add-Ellipse($canvas, [double]$cx, [double]$cy, [double]$rx, [double]$ry, $fill, [double]$opacity = 1.0, $effect = $null) {
    $e = [System.Windows.Shapes.Ellipse]::new()
    $e.Width = 2 * $rx; $e.Height = 2 * $ry; $e.Fill = $fill; $e.Opacity = $opacity
    if ($effect) { $e.Effect = $effect }
    [System.Windows.Controls.Canvas]::SetLeft($e, $cx - $rx); [System.Windows.Controls.Canvas]::SetTop($e, $cy - $ry)
    [void]$canvas.Children.Add($e)
}

function Add-Path($canvas, [string]$data, $stroke, [double]$thickness, $fill = $null, $effect = $null, [double[]]$dash = $null, [double]$opacity = 1.0) {
    $p = [System.Windows.Shapes.Path]::new()
    $p.Data = [System.Windows.Media.Geometry]::Parse($data)
    $p.Stroke = $stroke; $p.StrokeThickness = $thickness; $p.Fill = $fill; $p.Opacity = $opacity
    $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'
    if ($dash) { $p.StrokeDashArray = [System.Windows.Media.DoubleCollection]::new($dash); $p.StrokeDashCap = 'Round' }
    if ($effect) { $p.Effect = $effect }
    [void]$canvas.Children.Add($p)
}

# Geometry strings must use '.' decimals whatever the Windows locale is.
function N([double]$v) { [Math]::Round($v, 1).ToString([Globalization.CultureInfo]::InvariantCulture) }

# ---------- water tower ----------
# Tank on four legs with cross bracing and a central riser pipe.
function Get-WaterTower([double]$cx, [double]$baseY, [double]$h) {
    $tankW = 0.36 * $h; $tankH = 0.20 * $h
    $tankBottom = $baseY - 0.70 * $h; $tankTop = $tankBottom - $tankH
    $l = $cx - $tankW / 2; $r = $cx + $tankW / 2
    $dome = $tankTop - 0.07 * $h
    $tank = "M $(N $l),$(N $tankBottom) L $(N $l),$(N $tankTop) Q $(N $cx),$(N ($dome - 0.05 * $h)) $(N $r),$(N $tankTop) L $(N $r),$(N $tankBottom) Z " +
            "M $(N ($cx - 0.02 * $h)),$(N ($dome - 0.005 * $h)) L $(N $cx),$(N ($dome - 0.06 * $h)) L $(N ($cx + 0.02 * $h)),$(N ($dome - 0.005 * $h)) "

    $legs = ''; $braces = ''
    $tops = @(($l + 0.03 * $h), ($cx - 0.07 * $h), ($cx + 0.07 * $h), ($r - 0.03 * $h))
    $bots = @(($l - 0.10 * $h), ($cx - 0.10 * $h), ($cx + 0.10 * $h), ($r + 0.10 * $h))
    for ($i = 0; $i -lt 4; $i++) { $legs += "M $(N $tops[$i]),$(N $tankBottom) L $(N $bots[$i]),$(N $baseY) " }
    $legX = { param($i, $t) $tops[$i] + ($bots[$i] - $tops[$i]) * $t }
    $levels = 0.0, 0.25, 0.50, 0.75, 1.0
    for ($k = 0; $k -lt $levels.Count - 1; $k++) {
        $t0 = $levels[$k]; $t1 = $levels[$k + 1]
        $y0 = $tankBottom + ($baseY - $tankBottom) * $t0; $y1 = $tankBottom + ($baseY - $tankBottom) * $t1
        if ($k -gt 0) { $braces += "M $(N (& $legX 0 $t0)),$(N $y0) L $(N (& $legX 3 $t0)),$(N $y0) " }
        foreach ($pair in @(@(0, 1), @(2, 3))) {
            $a = $pair[0]; $b = $pair[1]
            $braces += "M $(N (& $legX $a $t0)),$(N $y0) L $(N (& $legX $b $t1)),$(N $y1) M $(N (& $legX $b $t0)),$(N $y0) L $(N (& $legX $a $t1)),$(N $y1) "
        }
    }
    $riser = "M $(N $cx),$(N $tankBottom) L $(N $cx),$(N $baseY) "
    # points on the rim of the tank where lights sit
    $lights = @(); foreach ($f in 0.12, 0.37, 0.63, 0.88) { $lights += , @(($l + $f * $tankW), $tankBottom) }
    [pscustomobject]@{ Tank = $tank; Legs = $legs + $riser; Braces = $braces; Lights = $lights; Left = $l; Right = $r; Mid = ($tankTop + $tankBottom) / 2 }
}

# Arrowhead (filled triangle) at the end of a pipe, pointing along the end tangent.
function Get-Arrowhead([double]$x, [double]$y, [double]$dx, [double]$dy, [double]$len, [double]$width) {
    $m = [Math]::Sqrt($dx * $dx + $dy * $dy); $ux = $dx / $m; $uy = $dy / $m
    $px = -$uy; $py = $ux
    $tipX = $x + $ux * $len; $tipY = $y + $uy * $len
    $bx = $x - $ux * 0.15 * $len; $by = $y - $uy * 0.15 * $len
    "M $(N ($bx + $px * $width)),$(N ($by + $py * $width)) L $(N $tipX),$(N $tipY) L $(N ($bx - $px * $width)),$(N ($by - $py * $width)) Z"
}

# ---------- scene ----------
$canvas = [System.Windows.Controls.Canvas]::new()
$canvas.Width = $S; $canvas.Height = $S; $canvas.ClipToBounds = $true

# dusk sky (same as Unlimited Power Lines)
Add-Rect $canvas 0 0 $S $S (New-Linear @(@('#FF0A1033', 0.0), @('#FF1D2E78', 0.24), @('#FF5443A6', 0.42), @('#FFC8578F', 0.57), @('#FFFF8A4C', 0.70), @('#FFFFD27A', 0.82)) 0.5 0 0.5 1)
Add-Ellipse $canvas 512 800 560 420 (New-Radial @(@('#F0FFF1B8', 0.0), @('#A0FFB45A', 0.35), @('#00FF7A3C', 1.0)))

$rng = [System.Random]::new(11)
for ($i = 0; $i -lt 70; $i++) {
    $r = 1.0 + $rng.NextDouble() * 1.8
    Add-Ellipse $canvas ($rng.NextDouble() * $S) ($rng.NextDouble() * 420) $r $r (New-Solid '#FFFFFFFF') (0.25 + $rng.NextDouble() * 0.6)
}

$horizon = 830.0
$x = -20.0
while ($x -lt $S) {
    $w = 46 + $rng.Next(0, 60); $bh = 90 + $rng.Next(0, 230)
    Add-Rect $canvas $x ($horizon - $bh) $w $bh (New-Solid '#FF54378C') 0.85
    $x += $w + $rng.Next(-6, 14)
}
$x = -30.0
while ($x -lt $S) {
    $w = 58 + $rng.Next(0, 70); $bh = 60 + $rng.Next(0, 190)
    if ($x -gt 330 -and $x -lt 640) { $bh = [Math]::Min($bh, 110) }
    Add-Rect $canvas $x ($horizon - $bh) $w $bh (New-Solid '#FF120F3A')
    for ($wy = $horizon - $bh + 14; $wy -lt $horizon - 14; $wy += 22) {
        for ($wx = $x + 10; $wx -lt $x + $w - 12; $wx += 18) {
            if ($rng.NextDouble() -lt 0.42) { Add-Rect $canvas $wx $wy 8 11 (New-Solid '#FFFFD98A') (0.55 + $rng.NextDouble() * 0.4) }
        }
    }
    $x += $w + $rng.Next(2, 18)
}

Add-Rect $canvas 0 $horizon $S ($S - $horizon) (New-Linear @(@('#FF0E0B2E', 0.0), @('#FF05040F', 1.0)) 0.5 0 0.5 1)
Add-Rect $canvas 0 ($horizon - 2) $S 4 (New-Solid '#FFFFC98A') 0.35
Add-Ellipse $canvas 512 884 520 92 (New-Radial @(@('#B035E0FF', 0.0), @('#5028C8F0', 0.45), @('#0035E0FF', 1.0)))

# distant water towers for depth
foreach ($d in @(@(118, 842, 250), @(906, 842, 250))) {
    $far = Get-WaterTower $d[0] $d[1] $d[2]
    Add-Path $canvas $far.Tank (New-Solid '#FF0B0A2C') 4.5 (New-Solid '#FF0B0A2C')
    Add-Path $canvas $far.Legs (New-Solid '#FF0B0A2C') 4.5
    Add-Path $canvas $far.Braces (New-Solid '#FF0B0A2C') 2.0
}

# main water tower
$tower = Get-WaterTower 512 930 720

# glowing pipes leaving the tank toward the edges (where the cables were)
$pipeGlow = New-Glow '#FF35E0FF' 26 1.0
foreach ($p in @(@($tower.Left, -1, 0), @($tower.Right, 1, 0), @($tower.Left, -1, 70), @($tower.Right, 1, 70))) {
    $px = $p[0]; $side = $p[1]; $py = $tower.Mid + $p[2]
    $ex = if ($side -lt 0) { -60.0 } else { $S + 60.0 }
    $data = "M $(N $px),$(N $py) L $(N ($px + $side * 40)),$(N $py) Q $(N (($px + $ex) / 2)),$(N ($py + 60)) $(N $ex),$(N ($py + 150))"
    Add-Path $canvas $data (New-Solid '#FF2FD8FF') 12 $null $pipeGlow $null 0.55
    Add-Path $canvas $data (New-Solid '#FFE9FBFF') 4.5
}

# tower silhouette with a rim light
Add-Path $canvas ($tower.Tank + $tower.Legs) (New-Solid '#FF7FB7FF') 15 $null $null $null 0.35
Add-Path $canvas $tower.Tank (New-Solid '#FF080A24') 11 (New-Solid '#FF080A24')
Add-Path $canvas $tower.Legs (New-Solid '#FF080A24') 11
Add-Path $canvas $tower.Braces (New-Solid '#FF080A24') 5
# tank bands
$bandY1 = $tower.Mid - 18; $bandY2 = $tower.Mid + 18
Add-Path $canvas "M $(N ($tower.Left + 8)),$(N $bandY1) L $(N ($tower.Right - 8)),$(N $bandY1) M $(N ($tower.Left + 8)),$(N $bandY2) L $(N ($tower.Right - 8)),$(N $bandY2)" (New-Solid '#FF7FB7FF') 3 $null $null $null 0.30

foreach ($a in $tower.Lights) {
    Add-Ellipse $canvas $a[0] $a[1] 9 9 (New-Solid '#FFFFF6C8') 1.0 (New-Glow '#FFFFE27A' 30 1.0)
}

# export symbol: two pipes sweeping out of the city, fresh water (blue) and sewage (amber)
function Add-ExportPipe($canvas, [double[]]$c, $gradient, [string]$headColor, [string]$glow, [string]$dark) {
    $data = "M $(N $c[0]),$(N $c[1]) C $(N $c[2]),$(N $c[3]) $(N $c[4]),$(N $c[5]) $(N $c[6]),$(N $c[7])"
    $head = Get-Arrowhead $c[6] $c[7] ($c[6] - $c[4]) ($c[7] - $c[5]) 105 82
    Add-Path $canvas $data (New-Solid $dark) 86 $null (New-Glow $glow 90 1.0) $null 0.95
    Add-Path $canvas $head (New-Solid $dark) 24 (New-Solid $dark) $null $null 0.95
    Add-Path $canvas $data $gradient 62
    Add-Path $canvas $head (New-Solid $headColor) 6 (New-Solid $headColor)
    Add-Path $canvas $data (New-Linear @(@('#90FFFFFF', 0.0), @('#00FFFFFF', 0.55)) 0.5 0 0.5 1) 62
    Add-Path $canvas $data (New-Solid '#FFFFFFFF') 6 $null $null @(2.6, 2.6) 0.95
}
Add-ExportPipe $canvas @(150, 830, 220, 400, 720, 380, 820, 620) (New-Linear @(@('#FF1E9BFF', 0.0), @('#FF21E0E6', 0.6), @('#FF4CF58A', 1.0)) 0 0.5 1 0.5) '#FF4CF58A' '#FF19D3FF' '#FF04122E'
Add-ExportPipe $canvas @(300, 880, 340, 600, 640, 590, 700, 760) (New-Linear @(@('#FFB8642A', 0.0), @('#FFE59A3C', 0.6), @('#FFFFC85A', 1.0)) 0 0.5 1 0.5) '#FFFFC85A' '#FFFF9F3A' '#FF2A1404'

# water drop where the pipes cross the tower (the bolt in the power lines icon)
$drop = "M 512,566 C 470,630 446,664 446,704 C 446,742 476,770 512,770 C 548,770 578,742 578,704 C 578,664 554,630 512,566 Z"
Add-Path $canvas $drop (New-Solid '#FF03264F') 10 (New-Linear @(@('#FFF4FEFF', 0.0), @('#FF7FE3FF', 0.5), @('#FF1E9BFF', 1.0)) 0.5 0 0.5 1) (New-Glow '#FF7FE3FF' 60 1.0)
Add-Path $canvas "M 486,700 C 486,684 494,670 502,660" (New-Solid '#E0FFFFFF') 9

Add-Rect $canvas 0 0 $S $S (New-Radial @(@('#00000000', 0.60), @('#70000010', 1.0)))

# ---------- render ----------
$canvas.Measure([System.Windows.Size]::new($S, $S))
$canvas.Arrange([System.Windows.Rect]::new(0, 0, $S, $S))
$canvas.UpdateLayout()

$dpi = 96.0 * $Size / $S
$bmp = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($Size, $Size, $dpi, $dpi, [System.Windows.Media.PixelFormats]::Pbgra32)
$bmp.Render($canvas)
$enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
$enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
$fs = [IO.File]::Create($Out)
try { $enc.Save($fs) } finally { $fs.Dispose() }
"Wrote $Out ($Size x $Size)"
