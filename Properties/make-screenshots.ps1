# Builds the store/README screenshots from the raw captures in Screenshots\source:
# upscales them, sharpens lightly (an unsharp mask: no AI, so UI text and numbers stay exact),
# and adds captions and highlights in the icon's style.
#   pwsh -NoProfile -STA -File Properties\make-screenshots.ps1
param(
    [string]$Source = (Join-Path $PSScriptRoot 'Screenshots\source'),
    [string]$Out = (Join-Path $PSScriptRoot 'Screenshots')
)

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase
$ErrorActionPreference = 'Stop'

Add-Type -Language CSharp -TypeDefinition @'
public static class Sharpen
{
    // Unsharp mask on premultiplied BGRA bytes. Three box blurs approximate a Gaussian.
    public static void Unsharp(byte[] px, int w, int h, int radius, double amount, int threshold)
    {
        int n = w * h;
        float[][] ch = new float[3][];
        for (int c = 0; c < 3; c++)
        {
            ch[c] = new float[n];
            for (int i = 0; i < n; i++) ch[c][i] = px[i * 4 + c];
        }
        float[] tmp = new float[n];
        for (int c = 0; c < 3; c++)
        {
            float[] blur = (float[])ch[c].Clone();
            for (int pass = 0; pass < 3; pass++) { BoxH(blur, tmp, w, h, radius); BoxV(tmp, blur, w, h, radius); }
            for (int i = 0; i < n; i++)
            {
                float d = ch[c][i] - blur[i];
                if (d > threshold || d < -threshold)
                {
                    float v = ch[c][i] + (float)(amount * d);
                    int a = px[i * 4 + 3];
                    px[i * 4 + c] = (byte)(v < 0 ? 0 : v > a ? a : v);
                }
            }
        }
    }

    static void BoxH(float[] src, float[] dst, int w, int h, int r)
    {
        float k = 1f / (2 * r + 1);
        for (int y = 0; y < h; y++)
        {
            int row = y * w; float acc = 0;
            for (int x = -r; x <= r; x++) acc += src[row + Clamp(x, w)];
            for (int x = 0; x < w; x++)
            {
                dst[row + x] = acc * k;
                acc += src[row + Clamp(x + r + 1, w)] - src[row + Clamp(x - r, w)];
            }
        }
    }

    static void BoxV(float[] src, float[] dst, int w, int h, int r)
    {
        float k = 1f / (2 * r + 1);
        for (int x = 0; x < w; x++)
        {
            float acc = 0;
            for (int y = -r; y <= r; y++) acc += src[Clamp(y, h) * w + x];
            for (int y = 0; y < h; y++)
            {
                dst[y * w + x] = acc * k;
                acc += src[Clamp(y + r + 1, h) * w + x] - src[Clamp(y - r, h) * w + x];
            }
        }
    }

    static int Clamp(int v, int max) { return v < 0 ? 0 : v >= max ? max - 1 : v; }
}
'@

# ---------- helpers (same palette as make-thumbnail.ps1) ----------
function New-Color([string]$hex) { [System.Windows.Media.ColorConverter]::ConvertFromString($hex) }
function New-Solid([string]$hex) { $b = [System.Windows.Media.SolidColorBrush]::new((New-Color $hex)); $b.Freeze(); $b }
function New-Linear([object[]]$stops, [double]$x1, [double]$y1, [double]$x2, [double]$y2) {
    $g = [System.Windows.Media.LinearGradientBrush]::new()
    $g.StartPoint = [System.Windows.Point]::new($x1, $y1); $g.EndPoint = [System.Windows.Point]::new($x2, $y2)
    foreach ($s in $stops) { $g.GradientStops.Add([System.Windows.Media.GradientStop]::new((New-Color $s[0]), [double]$s[1])) }
    $g.Freeze(); $g
}
function New-Glow([string]$hex, [double]$radius, [double]$opacity = 1.0) {
    $e = [System.Windows.Media.Effects.DropShadowEffect]::new()
    $e.Color = New-Color $hex; $e.BlurRadius = $radius; $e.ShadowDepth = 0; $e.Opacity = $opacity; $e
}
function Set-Pos($el, [double]$x, [double]$y) { [System.Windows.Controls.Canvas]::SetLeft($el, $x); [System.Windows.Controls.Canvas]::SetTop($el, $y) }

$Accent = New-Linear @(@('#FF1E9BFF', 0.0), @('#FF21E0E6', 0.5), @('#FF4CF58A', 1.0)) 0 0.5 1 0.5
$Panel = New-Linear @(@('#EE0A1033', 0.0), @('#EE1D2E78', 1.0)) 0 0 1 1
$Font = [System.Windows.Media.FontFamily]::new('Segoe UI')

function New-Text([string]$text, [double]$size, $brush, [string]$weight = 'Normal', [double]$maxWidth = 0) {
    $t = [System.Windows.Controls.TextBlock]::new()
    $t.Text = $text; $t.FontFamily = $Font; $t.FontSize = $size; $t.Foreground = $brush
    $t.FontWeight = [System.Windows.FontWeights]::$weight
    $t.TextWrapping = 'Wrap'
    if ($maxWidth -gt 0) { $t.MaxWidth = $maxWidth }
    $t
}

# Caption box: optional mod title, then a glowing dot + title, then a line of body text.
function Add-Caption($canvas, [double]$u, [double]$x, [double]$y, [double]$w, [string]$title, [string]$body, [string]$header = $null, [double]$headerSize = 30, [switch]$Centered) {
    $pad = 20 * $u
    $stack = [System.Windows.Controls.StackPanel]::new()
    if ($header) {
        $h = New-Text $header ($headerSize * $u) $Accent 'Bold' ($w - 2 * $pad)
        $h.Effect = New-Glow '#FF19D3FF' (18 * $u) 0.55
        $h.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8 * $u)
        [void]$stack.Children.Add($h)
    }
    $row = [System.Windows.Controls.StackPanel]::new(); $row.Orientation = 'Horizontal'
    $dot = [System.Windows.Shapes.Ellipse]::new()
    $dot.Width = 16 * $u; $dot.Height = 16 * $u; $dot.Fill = $Accent; $dot.VerticalAlignment = 'Center'
    $dot.Effect = New-Glow '#FF35E0FF' (16 * $u) 1.0
    $dot.Margin = [System.Windows.Thickness]::new(0, 0, 12 * $u, 0)
    [void]$row.Children.Add($dot)
    [void]$row.Children.Add((New-Text $title (25 * $u) (New-Solid '#FFFFFFFF') 'SemiBold' ($w - 2 * $pad - 30 * $u)))
    [void]$stack.Children.Add($row)
    $b = New-Text $body (16 * $u) (New-Solid '#FFCFE6FF') 'Normal' ($w - 2 * $pad - 28 * $u)
    $b.Margin = [System.Windows.Thickness]::new(28 * $u, 6 * $u, 0, 0)
    [void]$stack.Children.Add($b)
    if ($Centered) {
        foreach ($el in $stack.Children) { $el.HorizontalAlignment = "Center"; if ($el -is [System.Windows.Controls.TextBlock]) { $el.TextAlignment = "Center" } }
        $b.Margin = [System.Windows.Thickness]::new(0, 6 * $u, 0, 0)
    }

    $border = [System.Windows.Controls.Border]::new()
    $border.Width = $w; $border.Background = $Panel; $border.BorderBrush = $Accent
    $border.BorderThickness = [System.Windows.Thickness]::new(2 * $u)
    $border.CornerRadius = [System.Windows.CornerRadius]::new(14 * $u)
    $border.Padding = [System.Windows.Thickness]::new($pad)
    $border.Effect = New-Glow '#FF19D3FF' (34 * $u) 0.45
    $border.Child = $stack
    # A negative y pins the box that far above the bottom edge, whatever its height.
    if ($y -lt 0) { [System.Windows.Controls.Canvas]::SetLeft($border, $x); [System.Windows.Controls.Canvas]::SetBottom($border, -$y) }
    else { Set-Pos $border $x $y }
    [void]$canvas.Children.Add($border)
}

# Glowing outline around something already in the screenshot, with an optional tag beside it.
function Add-Highlight($canvas, [double]$u, [double]$x, [double]$y, [double]$w, [double]$h, [string]$tag = $null) {
    $r = [System.Windows.Shapes.Rectangle]::new()
    $r.Width = $w; $r.Height = $h; $r.RadiusX = 8 * $u; $r.RadiusY = 8 * $u
    $r.Stroke = $Accent; $r.StrokeThickness = 3 * $u
    $r.Effect = New-Glow '#FF35E0FF' (20 * $u) 0.9
    Set-Pos $r $x $y
    [void]$canvas.Children.Add($r)
    if ($tag) {
        $pill = [System.Windows.Controls.Border]::new()
        $pill.Background = $Accent; $pill.CornerRadius = [System.Windows.CornerRadius]::new(12 * $u)
        $pill.Padding = [System.Windows.Thickness]::new(10 * $u, 3 * $u, 10 * $u, 4 * $u)
        $pill.Effect = New-Glow '#FF19D3FF' (16 * $u) 0.8
        $pill.Child = New-Text $tag (14 * $u) (New-Solid '#FF04122E') 'Bold'
        Set-Pos $pill ($x + $w + 10 * $u) ($y + $h / 2 - 13 * $u)
        [void]$canvas.Children.Add($pill)
    }
}

function Add-Ring($canvas, [double]$u, [double]$cx, [double]$cy, [double]$radius) {
    $e = [System.Windows.Shapes.Ellipse]::new()
    $e.Width = 2 * $radius; $e.Height = 2 * $radius; $e.Stroke = $Accent; $e.StrokeThickness = 3 * $u
    $e.Effect = New-Glow '#FF35E0FF' (20 * $u) 0.9
    Set-Pos $e ($cx - $radius) ($cy - $radius)
    [void]$canvas.Children.Add($e)
}

# ---------- per-screenshot layout (coordinates in source pixels) ----------
# The mod icon, small, in the top-right corner of every shot.
$IconSource = [System.Windows.Media.Imaging.BitmapImage]::new([Uri](Join-Path $PSScriptRoot "Thumbnail.png"))
function Add-Icon($canvas, [double]$u, [double]$sw) {
    $size = 0.055 * $sw; $m = 14 * $u
    $b = [System.Windows.Controls.Border]::new()
    $b.Width = $size; $b.Height = $size
    $b.CornerRadius = [System.Windows.CornerRadius]::new(0.2 * $size)
    $b.Background = [System.Windows.Media.ImageBrush]::new($IconSource)
    $b.BorderBrush = $Accent; $b.BorderThickness = [System.Windows.Thickness]::new(1.5 * $u)
    $b.Effect = New-Glow "#FF19D3FF" (18 * $u) 0.6
    Set-Pos $b ($sw - $m - $size) $m
    [void]$canvas.Children.Add($b)
}

$shots = @(
    @{ File = "00-hero.webp"; Scale = 1.334; Draw = {
        param($c, $u)
        Add-Caption $c $u 310 -28 1300 "Trade water and sewage with no outside connection" `
            "Surplus water and sewage are sold to neighbouring cities, and grids without a pump import the water they need." `
            "Automatic Sewage and Water Export" 40 -Centered
    } },
    @{ File = '01-export-water-without-connection.webp'; Scale = 1.5; Draw = {
        param($c, $u)
        Add-Highlight $c $u 8 126 394 60 'Water exported'
        Add-Highlight $c $u 8 279 394 44 'Sewage exported'
        Add-Highlight $c $u 1338 652 344 138
        Add-Caption $c $u 430 -14 890 'Export water without an outside connection' `
            'Surplus water and sewage are traded with neighbouring cities automatically. No pipe to the map edge needed.'
    } },
    @{ File = '02-separate-grids.webp'; Scale = 2.0; Draw = {
        param($c, $u)
        Add-Highlight $c $u 12 128 392 60 'Water imported'
        Add-Highlight $c $u 12 282 392 44 'Sewage exported'
        Add-Caption $c $u 470 706 760 'Separate grids' `
            'A grid with no pump of its own imports its water and exports its sewage, each grid on its own.'
    } },
    @{ File = '03-to-remove-the-need.png'; Scale = 3.0; Draw = {
        param($c, $u)
        Add-Ring $c $u 684 328 22
        Add-Caption $c $u 236 12 476 'To remove the need of importing on separate grids' `
            'Link the grids with a pipe, as usual. They then share the pump, and the imports stop.'
    } },
    @{ File = '04-linked-grids-wont-import.webp'; Scale = 2.0; Draw = {
        param($c, $u)
        Add-Highlight $c $u 14 128 392 60 'Import 0'
        Add-Highlight $c $u 14 282 392 44 'Sewage exported'
        Add-Ring $c $u 818 628 34
        Add-Caption $c $u 506 24 618 "Linked grids won't import" `
            'Joined to the pump, both grids are supplied by it: import drops to 0 and the whole surplus is still exported.'
    } },
    @{ File = '05-automatic-import.webp'; Scale = 2.0; Draw = {
        param($c, $u)
        Add-Highlight $c $u 14 52 392 56 'No pump'
        Add-Highlight $c $u 14 128 392 58 'Water imported'
        Add-Highlight $c $u 14 281 392 44 'Sewage exported'
        Add-Caption $c $u 430 752 860 "It'll automatically import as well!" `
            'No pump at all: the city buys all the water it needs from its neighbours, and sends its sewage out too.'
    } }
)

foreach ($shot in $shots) {
    $path = Join-Path $Source $shot.File
    $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create([Uri]$path, 'None', 'OnLoad')
    $src = [System.Windows.Media.Imaging.FormatConvertedBitmap]::new($dec.Frames[0], [System.Windows.Media.PixelFormats]::Pbgra32, $null, 0)
    $s = [double]$shot.Scale
    $sw = $src.PixelWidth; $sh = $src.PixelHeight
    $W = [int][Math]::Round($sw * $s); $H = [int][Math]::Round($sh * $s)

    # 1. upscale
    $dv = [System.Windows.Media.DrawingVisual]::new()
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($dv, 'HighQuality')
    $dc = $dv.RenderOpen(); $dc.DrawImage($src, [System.Windows.Rect]::new(0, 0, $W, $H)); $dc.Close()
    $big = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($W, $H, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $big.Render($dv)

    # 2. sharpen
    $stride = $W * 4; $px = [byte[]]::new($stride * $H)
    $big.CopyPixels($px, $stride, 0)
    [Sharpen]::Unsharp($px, $W, $H, [Math]::Max(1, [int][Math]::Round(0.7 * $s)), 0.6, 3)
    $sharp = [System.Windows.Media.Imaging.BitmapSource]::Create($W, $H, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32, $null, $px, $stride)

    # 3. overlays, laid out in source pixels and scaled up with the image
    $root = [System.Windows.Controls.Canvas]::new(); $root.Width = $W; $root.Height = $H
    $img = [System.Windows.Controls.Image]::new(); $img.Source = $sharp; $img.Width = $W; $img.Height = $H
    [void]$root.Children.Add($img)
    $ov = [System.Windows.Controls.Canvas]::new(); $ov.Width = $sw; $ov.Height = $sh
    $ov.RenderTransform = [System.Windows.Media.ScaleTransform]::new($s, $s)
    $u = $sw / 1300.0
    & $shot.Draw $ov $u
    Add-Icon $ov $u $sw
    [void]$root.Children.Add($ov)

    $root.Measure([System.Windows.Size]::new($W, $H)); $root.Arrange([System.Windows.Rect]::new(0, 0, $W, $H)); $root.UpdateLayout()
    $final = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($W, $H, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $final.Render($root)

    $outFile = Join-Path $Out ([IO.Path]::ChangeExtension($shot.File, '.jpg'))
    $enc = [System.Windows.Media.Imaging.JpegBitmapEncoder]::new(); $enc.QualityLevel = 92
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($final))
    $fs = [IO.File]::Create($outFile); try { $enc.Save($fs) } finally { $fs.Dispose() }
    "Wrote $outFile ($W x $H)"
}
