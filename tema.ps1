# Exile Compass by Buffa0. Unofficial helper for Path of Exile 2, not affiliated with Grinding Gear Games.
# The "obsidian and gold" theme: stone, gold frames, corner ornaments and globes. Everything is drawn in code.
Add-Type -ReferencedAssemblies PresentationFramework, PresentationCore, WindowsBase, System.Xaml -TypeDefinition @'
using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

public static class Stone {
  static double Hash(int x, int y) { unchecked { int n = x * 374761393 + y * 668265263; n = (n ^ (n >> 13)) * 1274126177; return ((n ^ (n >> 16)) & 0x7fffffff) / 2147483647.0; } }
  static double Noise(double x, double y) {
    int xi = (int)Math.Floor(x), yi = (int)Math.Floor(y); double tx = x - xi, ty = y - yi;
    tx = tx * tx * (3 - 2 * tx); ty = ty * ty * (3 - 2 * ty);
    double a = Hash(xi, yi), b = Hash(xi + 1, yi), c = Hash(xi, yi + 1), d = Hash(xi + 1, yi + 1);
    return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty;
  }
  static double Fbm(double x, double y) { double s = 0, amp = 0.5; for (int i = 0; i < 6; i++) { s += amp * Noise(x, y); x *= 2.03; y *= 2.03; amp *= 0.5; } return s; }
  public static byte[] Make(int w, int h) {
    var p = new byte[w * h * 4];
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
      double n = Fbm(x / 90.0, y / 90.0), lit = Fbm((x - 3) / 90.0, (y - 3) / 90.0), grain = Hash(x, y) - 0.5;
      double crack = Math.Abs(Fbm(x / 130.0 + 7.3, y / 130.0 + 2.1) - 0.5);
      double v = 14 + n * 30 + (n - lit) * 190 + grain * 7;
      if (crack < 0.012) v *= 0.45 + crack * 40;
      double dx = (x - w / 2.0) / (w / 2.0), dy = (y - h / 2.0) / (h / 2.0);
      double vig = 1.0 - 0.42 * Math.Pow(Math.Min(1.4, dx * dx * 0.8 + dy * dy * 0.6), 1.2);
      double ember = Math.Max(0, (y / (double)h) - 0.55) * 2.2, smoke = Fbm(x / 160.0 + 3, y / 70.0);
      int i = (y * w + x) * 4;
      p[i] = Clamp(v * 0.86 * vig + ember * ember * smoke * 4);
      p[i + 1] = Clamp(v * 0.97 * vig + ember * ember * smoke * 17);
      p[i + 2] = Clamp(v * 1.10 * vig + ember * ember * smoke * 62);
      p[i + 3] = 255;
    }
    return p;
  }
  static byte Clamp(double v) { return (byte)Math.Max(0, Math.Min(255, v)); }
}

// a frame with ornate corners; otherwise works like an ordinary Border
public class Ornate : Border {
  public static Brush Gold, Gem;
  public double CornerScale = -1;   // -1 = by size, 0 = no corners
  static readonly Geometry Blade = Geometry.Parse("M0,0 L34,0 C26,3 20,4 14,4 C8,6 6,8 4,14 C4,20 3,26 0,34 Z");
  static readonly Geometry Curls = Geometry.Parse("M6,30 C6,18 10,10 30,6 M30,6 C38,5 44,8 42,13 C40,17 34,15 36,11 M6,30 C5,38 8,44 13,42 C17,40 15,34 11,36");
  static readonly Geometry Stud = Geometry.Parse("M12,5 L19,12 L12,19 L5,12 Z");
  protected override void OnRender(DrawingContext dc) {
    base.OnRender(dc);
    double w = ActualWidth, h = ActualHeight;
    if (w < 30 || h < 24 || Gold == null) return;
    var inner = new Pen(new SolidColorBrush(Color.FromArgb(150, 90, 70, 36)), 1);
    if (w > 12 && h > 12) dc.DrawRectangle(null, inner, new Rect(3.5, 3.5, w - 7, h - 7));
    double k = CornerScale >= 0 ? CornerScale : (w < 170 || h < 56 ? 0.3 : 0.48);
    if (k <= 0) return;
    Draw(dc, 0, 0, k, k); Draw(dc, w, 0, -k, k); Draw(dc, 0, h, k, -k); Draw(dc, w, h, -k, -k);
  }
  void Draw(DrawingContext dc, double x, double y, double sx, double sy) {
    dc.PushTransform(new MatrixTransform(sx, 0, 0, sy, x, y));
    dc.DrawGeometry(Gold, new Pen(Brushes.Black, 1), Blade);
    var pen = new Pen(Gold, 1.8); pen.StartLineCap = PenLineCap.Round; pen.EndLineCap = PenLineCap.Round;
    dc.DrawGeometry(null, pen, Curls);
    dc.DrawGeometry(Gem, new Pen(Gold, 1.6), Stud);
    dc.Pop();
  }
}
'@

function Get-Color($h) { [Windows.Media.ColorConverter]::ConvertFromString($h) }
function New-Linear($angle, $stops) {
  $c = New-Object Windows.Media.GradientStopCollection
  for ($i = 0; $i -lt $stops.Count; $i += 2) { $c.Add((New-Object Windows.Media.GradientStop (Get-Color $stops[$i]), $stops[$i + 1])) }
  $b = New-Object Windows.Media.LinearGradientBrush $c, ([double]$angle); $b.Freeze(); $b
}
function New-Radial($cx, $cy, $stops) {
  $b = New-Object Windows.Media.RadialGradientBrush
  $b.GradientOrigin = New-Object Windows.Point $cx, $cy; $b.RadiusX = 0.62; $b.RadiusY = 0.62
  for ($i = 0; $i -lt $stops.Count; $i += 2) { $b.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-Color $stops[$i]), $stops[$i + 1])) }
  $b.Freeze(); $b
}
$theme = @{
  Gold  = New-Linear 60 @('#5c4520', 0.0, '#e8cd8a', 0.22, '#8a6a32', 0.45, '#f3dfa6', 0.68, '#6e5327', 0.85, '#b8945a', 1.0)
  Panel = New-Linear 90 @('#e6120e0b', 0.0, '#e61d1611', 0.5, '#e60e0b09', 1.0)
  Stone = New-Linear 90 @('#3a3129', 0.0, '#1c1713', 0.55, '#0d0a08', 1.0)
  Red   = New-Linear 90 @('#a53620', 0.0, '#64180d', 0.55, '#2e0a05', 1.0)
  Name  = New-Linear 90 @('#fff0c4', 0.0, '#e2bd6e', 0.5, '#a8833c', 1.0)
  Serif = New-Object Windows.Media.FontFamily 'Palatino Linotype, Georgia'
}
[Ornate]::Gold = $theme.Gold
[Ornate]::Gem = New-Radial 0.35 0.3 @('#ff9a7a', 0.0, '#a3231a', 0.55, '#3a0705', 1.0)

function New-Glow($color, $radius) { New-Object Windows.Media.Effects.DropShadowEffect -Property @{ Color = (Get-Color $color); BlurRadius = $radius; ShadowDepth = 0; Opacity = 0.9 } }

# the stone background is computed once
function Get-StoneBrush($w = 640, $h = 1000) {
  $bmp = [Windows.Media.Imaging.BitmapSource]::Create($w, $h, 96, 96, [Windows.Media.PixelFormats]::Bgra32, $null, [Stone]::Make($w, $h), $w * 4)
  $b = New-Object Windows.Media.ImageBrush $bmp; $b.Stretch = 'UniformToFill'; $b
}

function Add-Shape($canvas, $type, $x, $y, $props) {
  $s = New-Object "Windows.Shapes.$type" -Property $props
  [Windows.Controls.Canvas]::SetLeft($s, $x); [Windows.Controls.Canvas]::SetTop($s, $y); [void]$canvas.Children.Add($s); $s
}
function Add-Label($canvas, $text, $y, $size, $color, [switch]$Bold) {
  $t = New-Object Windows.Controls.TextBlock -Property @{ Text = $text; Width = $canvas.Width; TextAlignment = 'Center'; FontSize = $size; FontFamily = $theme.Serif; Foreground = (Get-Brush $color) }
  if ($Bold) { $t.FontWeight = 'Bold' }
  [Windows.Controls.Canvas]::SetTop($t, $y); [void]$canvas.Children.Add($t); $t
}

# a glass globe that fills toward 75 %
function New-Orb($name, [int]$value, $sub, $subColor = '#8d8069') {
  $colors = @{ Fire = @('#3a0c04', '#b8361a', '#ff9a4a'); Cold = @('#04142e', '#1d5fae', '#8fd4ff'); Lightning = @('#2a2104', '#a98a14', '#fff08a'); Chaos = @('#160426', '#7b2aa8', '#e0a0ff') }[$name]
  $r = 34.0; $d = 2 * $r; $cv = New-Object Windows.Controls.Canvas -Property @{ Width = 96; Height = 120 }
  $x = (96 - $d) / 2; $y = 8.0
  [void](Add-Shape $cv Ellipse $x $y @{ Width = $d; Height = $d; Fill = (New-Radial 0.5 0.5 @('#1c1714', 0.0, '#090706', 1.0)) })
  $frac = [Math]::Max(0.0, [Math]::Min(1.0, $value / 75.0))
  if ($frac -gt 0) {
    $top = 1.0 - $frac; $level = $d * $top
    $fill = New-Linear 90 @($colors[0], 0.0, $colors[2], $top, $colors[1], [Math]::Min(1.0, $top + $frac * 0.45), $colors[0], 1.0)
    $e = Add-Shape $cv Ellipse $x $y @{ Width = $d; Height = $d; Fill = $fill }
    $e.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect 0, $level, $d, ($d - $level))
    $half = [Math]::Sqrt([Math]::Max(0.0, $r * $r - [Math]::Pow($level - $r, 2)))
    if ($half -gt 4) {
      $sh = [Math]::Min(8.0, $half / 3)
      [void](Add-Shape $cv Ellipse ($x + $r - $half + 1) ($y + $level - $sh / 2) @{ Width = 2 * $half - 2; Height = $sh; Fill = (Get-Brush ('#99' + $colors[2].Substring(1))) })
    }
  }
  [void](Add-Shape $cv Ellipse ($x + $r * 0.42) ($y + $r * 0.12) @{ Width = $r * 1.16; Height = $r * 0.62; Fill = (New-Linear 90 @('#8cffffff', 0.0, '#05ffffff', 1.0)) })
  [void](Add-Shape $cv Ellipse ($x - 6) ($y - 6) @{ Width = $d + 12; Height = $d + 12; Stroke = $theme.Gold; StrokeThickness = 5.5 })
  [void](Add-Shape $cv Ellipse ($x - 8) ($y - 8) @{ Width = $d + 16; Height = $d + 16; Stroke = (Get-Brush '#0a0806'); StrokeThickness = 1.5 })
  foreach ($a in 45, 135, 225, 315) {
    $px = $x + $r + ($r + 3) * [Math]::Cos($a * [Math]::PI / 180); $py = $y + $r + ($r + 3) * [Math]::Sin($a * [Math]::PI / 180)
    [void](Add-Shape $cv Ellipse ($px - 3.5) ($py - 3.5) @{ Width = 7; Height = 7; Fill = (New-Radial 0.3 0.3 @('#fff0c0', 0.0, '#a88444', 0.5, '#2e210c', 1.0)) })
  }
  (Add-Label $cv "$value%" ($y + $r - 12) 17 '#fff6e4' -Bold).Effect = New-Glow '#000000' 6
  [void](Add-Label $cv $name ($y + $d + 9) 12 '#d9bd80')
  $lb = Add-Label $cv $sub ($y + $d + 25) 10.5 $subColor; if ($subColor -ne '#8d8069') { $lb.FontWeight = 'Bold' }
  $cv
}

# the gem icon in front of a minion
function New-Gem($name) {
  $c = if ($name -match 'Protector|Companion|Silverfist') { @('#7cc36a', '#24561c') } elseif ($name -match 'Skeletal') { @('#e8d9b0', '#6e5e38') } elseif ($name -match 'Swarm') { @('#c58ae0', '#4c1f66') } else { @('#8fd4ff', '#1d4f7e') }
  $cv = New-Object Windows.Controls.Canvas -Property @{ Width = 34; Height = 34; VerticalAlignment = 'Top' }
  [void](Add-Shape $cv Rectangle 0 0 @{ Width = 34; Height = 34; RadiusX = 3; RadiusY = 3; Fill = (New-Radial 0.35 0.3 @($c[0], 0.0, $c[1], 0.6, '#0a0806', 1.0)); Stroke = $theme.Gold; StrokeThickness = 1.5 })
  [void](Add-Shape $cv Path 0 0 @{ Data = [Windows.Media.Geometry]::Parse('M17,6 L27,17 L17,28 L7,17 Z'); Fill = (Get-Brush '#26ffffff'); Stroke = (Get-Brush $c[0]); StrokeThickness = 1.2 })
  @{ icon = $cv; bar = (New-Linear 0 @($c[1], 0.0, $c[0], 1.0)) }
}

# the gold frame around the whole window, and the title style
function Set-Theme {
  $ui.Root.Background = Get-StoneBrush
  $frame = New-Object Ornate -Property @{ BorderBrush = $theme.Gold; BorderThickness = '2'; Margin = '3'; IsHitTestVisible = $false }
  $frame.CornerScale = 0.62
  [void]$ui.Root.Children.Add($frame)
  $inner = $ui.Head.Child
  $ui.Head.Child = $null
  $box = New-Object Ornate -Property @{ Child = $inner; Background = $theme.Panel; BorderBrush = $theme.Gold; BorderThickness = '1.4'; Padding = '18,10' }
  $ui.Head.Child = $box
  $ui.Title.Foreground = $theme.Name
}
