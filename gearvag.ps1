param([string]$TestItem, [string]$Shot, [switch]$TestSync, [string]$TestCall, [string]$TestArg, [string]$TestFixture)
# Exile Compass: reads the item text you copy in the game and calculates it with Path of Building 2.
$ErrorActionPreference = 'Stop'
# there is no console window to read errors in, so they go to gearvag.log
trap { if (-not $TestCall -and -not $TestItem) { try { Add-Content -Path (Join-Path $PSScriptRoot 'gearvag.log') -Value "$(Get-Date -Format 'HH:mm:ss') stopped: $($_.Exception.GetBaseException().Message) ($($_.InvocationInfo.ScriptLineNumber))" -Encoding utf8 } catch {} }; break }
$pob = "$env:APPDATA\Path of Building Community (PoE2)"
$builds = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Path of Building (PoE2)\Builds'
if (-not (Test-Path "$pob\lua51.dll")) {
  Add-Type -AssemblyName PresentationFramework
  [void][Windows.MessageBox]::Show("Exile Compass needs Path of Building (PoE2).`n`nGet it at https://pathofbuilding.community, install it and start Exile Compass again.", 'Exile Compass')
  return
}
$env:PATH = "$pob;$env:PATH"
[Environment]::CurrentDirectory = $pob

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.Collections.Concurrent;
// an engine call that runs on its own thread, so the window keeps answering
public class LuaJob { public volatile bool Done; public string Result; public string Error; public string Fn; public string Arg; public int Gen; }
public static class Lua {
  const CallingConvention C = CallingConvention.Cdecl;
  [DllImport("lua51.dll", CallingConvention=C)] static extern IntPtr luaL_newstate();
  [DllImport("lua51.dll", CallingConvention=C)] static extern void luaL_openlibs(IntPtr L);
  [DllImport("lua51.dll", CallingConvention=C)] static extern int luaL_loadbuffer(IntPtr L, byte[] b, IntPtr n, string name);
  [DllImport("lua51.dll", CallingConvention=C)] static extern int lua_pcall(IntPtr L, int a, int r, int e);
  [DllImport("lua51.dll", CallingConvention=C)] static extern IntPtr lua_tolstring(IntPtr L, int i, out IntPtr len);
  [DllImport("lua51.dll", CallingConvention=C)] static extern void lua_getfield(IntPtr L, int i, string k);
  [DllImport("lua51.dll", CallingConvention=C)] static extern void lua_pushlstring(IntPtr L, byte[] s, IntPtr n);
  [DllImport("lua51.dll", CallingConvention=C)] static extern void lua_settop(IntPtr L, int i);
  static IntPtr S;
  // one call at a time: the engine has a single state
  static readonly object Gate = new object();
  // calls that took long, for the GV_PERF log
  public static readonly ConcurrentQueue<string> Slow = new ConcurrentQueue<string>();
  static string Pop(int rc) {
    IntPtr n; IntPtr p = lua_tolstring(S, -1, out n);
    string s = "";
    if (p != IntPtr.Zero) { byte[] o = new byte[(int)n]; Marshal.Copy(p, o, 0, (int)n); s = Encoding.UTF8.GetString(o); }
    lua_settop(S, 0);
    if (rc != 0) throw new Exception(s);
    return s;
  }
  public static string Start(string code) {
    S = luaL_newstate(); luaL_openlibs(S);
    byte[] b = Encoding.UTF8.GetBytes(code);
    int rc = luaL_loadbuffer(S, b, (IntPtr)b.Length, "engine");
    if (rc == 0) rc = lua_pcall(S, 0, 1, 0);
    return Pop(rc);
  }
  public static string Call(string fn, string arg) {
    Stopwatch w = Stopwatch.StartNew();
    lock (Gate) {
      long waited = w.ElapsedMilliseconds;
      try {
        lua_getfield(S, -10002, fn);
        byte[] b = Encoding.UTF8.GetBytes(arg);
        lua_pushlstring(S, b, (IntPtr)b.Length);
        return Pop(lua_pcall(S, 1, 1, 0));
      } finally {
        if (w.ElapsedMilliseconds >= 200) Slow.Enqueue(fn + " " + w.ElapsedMilliseconds + " ms, waited " + waited + " ms" + (Thread.CurrentThread.IsBackground ? " (background)" : ""));
      }
    }
  }
  // false instead of waiting when a background call has the engine
  public static bool TryCall(string fn, string arg, out string answer) {
    answer = null;
    if (!Monitor.TryEnter(Gate)) return false;
    try { answer = Call(fn, arg); } finally { Monitor.Exit(Gate); }
    return true;
  }
  // starts a call on a thread with a large stack (PoB's calculations go deep); poll Done
  public static LuaJob Begin(string fn, string arg, int gen) {
    LuaJob j = new LuaJob(); j.Fn = fn; j.Arg = arg; j.Gen = gen;
    Thread t = new Thread(() => { try { j.Result = Call(fn, arg); } catch (Exception e) { j.Error = e.Message; } j.Done = true; }, 16 * 1024 * 1024);
    t.IsBackground = true; t.Start();
    return j;
  }
}
'@

function Get-NewestBuild {
  if ($script:buildPath) { return Get-Item -LiteralPath $script:buildPath -ErrorAction SilentlyContinue }
  Get-ChildItem $builds -Recurse -Filter *.xml -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
[void][Lua]::Start([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'engine.lua'), [Text.Encoding]::UTF8))
# test entry: loads the test character from tests\fixtures and calls an engine function, without a window and without a real profile
if ($TestCall) {
  [Console]::OutputEncoding = [Text.Encoding]::UTF8
  [void][Lua]::Call('Load', "$TestFixture\gubbe.xml`n0`n000`n0")
  # several calls in a row: "Name=arg;Name2=arg2" (| becomes a line break, @fixture becomes the test folder); the answer is the last call's
  $steps = if ($TestCall.Contains('=')) { $TestCall -split ';' } else { @("$TestCall=$TestArg") }
  $answer = ''
  foreach ($step in $steps) {
    $name, $arg = $step -split '=', 2
    $answer = [Lua]::Call($name, (($arg -replace '\|', "`n") -replace '@fixture', $TestFixture))
  }
  $answer
  return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing
Add-Type -Namespace Gv -Name Clip -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();'
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Exile Compass - Path of Exile 2 helper" Width="500" Height="760" Topmost="True" Background="#14120f" Foreground="#e8e0d0" FontFamily="Segoe UI" FontSize="14">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#f0e2c0"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="14,6"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#3a3129" Offset="0"/><GradientStop Color="#1c1713" Offset="0.55"/><GradientStop Color="#0d0a08" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="#8a6a32" BorderThickness="1.2" CornerRadius="3" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#f3dfa6"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Tab" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="FontFamily" Value="Palatino Linotype, Georgia"/><Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Margin" Value="2,0"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid Height="34">
            <Path x:Name="p" Data="M10,0 L90,0 L100,17 L90,34 L10,34 L0,17 Z" Stretch="Fill" Fill="{TemplateBinding Background}" Stroke="#b8945a" StrokeThickness="1.3"/>
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="p" Property="Stroke" Value="#f3dfa6"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#f0e2c0"/><Setter Property="Padding" Value="8,4"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ComboBoxItem">
          <Border x:Name="b" Background="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="b" Property="Background" Value="#64180d"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="#f0e2c0"/><Setter Property="MinHeight" Value="24"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ComboBox">
          <Grid>
            <ToggleButton Focusable="False" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
              <ToggleButton.Template>
                <ControlTemplate TargetType="ToggleButton">
                  <Border Background="#15110e" BorderBrush="#8a6a32" BorderThickness="1.2" CornerRadius="3">
                    <Path Data="M0,0 L4,4 L8,0" Stroke="#d9bd80" StrokeThickness="1.6" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,8,0"/>
                  </Border>
                </ControlTemplate>
              </ToggleButton.Template>
            </ToggleButton>
            <ContentPresenter IsHitTestVisible="False" Margin="8,3,22,3" VerticalAlignment="Center" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
            <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False">
              <Border Background="#15110e" BorderBrush="#b8945a" BorderThickness="1.2" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="300">
                <ScrollViewer><ItemsPresenter/></ScrollViewer>
              </Border>
            </Popup>
          </Grid>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Track x:Name="PART_Track" IsDirectionReversed="True">
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#8a6a32" CornerRadius="4" Margin="1,0"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="#a09684"/><Setter Property="Margin" Value="0,0,12,0"/><Setter Property="FontSize" Value="12"/></Style>
    <Style TargetType="Expander">
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Expander">
          <StackPanel>
            <ToggleButton IsChecked="{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}" Cursor="Hand" HorizontalAlignment="Left" Content="{TemplateBinding Header}" ContentTemplate="{TemplateBinding HeaderTemplate}" Foreground="#e8c878" FontFamily="Palatino Linotype, Georgia" FontWeight="Bold" FontSize="13">
              <ToggleButton.Template>
                <ControlTemplate TargetType="ToggleButton">
                  <StackPanel Orientation="Horizontal" Background="Transparent" Margin="4,2,8,2">
                    <Grid Width="20" Height="20" Margin="0,0,10,0">
                      <Rectangle x:Name="d" Width="13" Height="13" Fill="#1a140d" Stroke="#d8b26a" StrokeThickness="1.3" RenderTransformOrigin="0.5,0.5"><Rectangle.RenderTransform><RotateTransform Angle="45"/></Rectangle.RenderTransform></Rectangle>
                      <Path x:Name="a" Data="M0,0 L4,4 L0,8" Stroke="#ffe7b0" StrokeThickness="1.6" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Grid>
                    <ContentPresenter VerticalAlignment="Center"/>
                  </StackPanel>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsChecked" Value="True"><Setter TargetName="d" Property="Fill" Value="#6b4a18"/><Setter TargetName="a" Property="Data" Value="M0,0 L4,4 L8,0"/></Trigger>
                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="d" Property="Stroke" Value="#f3dfa6"/></Trigger>
                    <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="d" Property="Stroke" Value="#ffffff"/></Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </ToggleButton.Template>
            </ToggleButton>
            <ContentPresenter x:Name="body" Visibility="Collapsed"/>
          </StackPanel>
          <ControlTemplate.Triggers><Trigger Property="IsExpanded" Value="True"><Setter TargetName="body" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="Root">
  <DockPanel Margin="12">
    <Border x:Name="Head" DockPanel.Dock="Top" Margin="4,4,4,0">
      <StackPanel>
        <DockPanel Margin="0,0,0,6">
          <Button x:Name="Cog" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="8,0,0,0" Padding="7,4" FontFamily="Segoe MDL2 Assets" FontSize="14" ToolTip="Settings" AutomationProperties.Name="Settings">&#xE713;</Button>
          <ComboBox x:Name="Prof" DockPanel.Dock="Right" MinWidth="120" VerticalAlignment="Center" ToolTip="Profile: character and guide" Margin="8,0,0,0"/>
          <StackPanel>
            <TextBlock x:Name="Title" FontFamily="Palatino Linotype, Georgia" FontSize="20" FontWeight="Bold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="Sub" FontFamily="Palatino Linotype, Georgia" FontSize="12" Foreground="#b4a586" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="LiveChange" FontSize="12" FontWeight="Bold" Margin="0,4,0,0" Visibility="Collapsed"/>
            <TextBlock x:Name="Live" FontSize="11" Foreground="#a09684" TextWrapping="Wrap" Margin="0,3,0,0"/>
            <Grid x:Name="LiveBar" Height="2" Margin="0,4,0,0" Visibility="Collapsed">
              <Grid.ColumnDefinitions><ColumnDefinition x:Name="LiveDone" Width="0*"/><ColumnDefinition x:Name="LiveRest" Width="60*"/></Grid.ColumnDefinitions>
              <Border Background="#d8b26a"/><Border Grid.Column="1" Background="#2a241a"/>
            </Grid>
          </StackPanel>
        </DockPanel>
        <WrapPanel x:Name="Chips" Visibility="Collapsed"/>
        <Border x:Name="Alert" Visibility="Collapsed" Background="#2a1815" BorderBrush="#7a3a33" BorderThickness="1" CornerRadius="8" Padding="10,8" Margin="0,4,0,0">
          <DockPanel>
            <Button x:Name="AlertOpen" DockPanel.Dock="Right" Margin="8,0,0,0" VerticalAlignment="Center">Open PoB2</Button>
            <TextBlock x:Name="AlertText" Foreground="#f0b4ad" FontSize="12" TextWrapping="Wrap"/>
          </DockPanel>
        </Border>
        <Border x:Name="UpdBar" Visibility="Collapsed" Background="#1f2a1c" BorderBrush="#7fc97f" BorderThickness="1" CornerRadius="8" Padding="10,8" Margin="0,4,0,0">
          <DockPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="UpdNow" Padding="10,4" Margin="8,0,0,0">Update now</Button>
              <Button x:Name="UpdLater" Padding="10,4" Margin="6,0,0,0">Later</Button>
            </StackPanel>
            <TextBlock x:Name="UpdText" Foreground="#bfe6bf" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center"/>
          </DockPanel>
        </Border>
        <Border x:Name="NewRow" Visibility="Collapsed" Background="#27210f" BorderBrush="#d8b26a" BorderThickness="1" CornerRadius="8" Padding="10,8" Margin="0,4,0,0">
          <DockPanel>
            <Button x:Name="NewHere" DockPanel.Dock="Right" Margin="8,0,0,0" VerticalAlignment="Center">Create profile</Button>
            <TextBlock x:Name="NewText" Foreground="#e8e0d0" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center"/>
          </DockPanel>
        </Border>
        <Border x:Name="GuideBar" Visibility="Collapsed" Background="#27210f" BorderBrush="#d8b26a" BorderThickness="1" CornerRadius="8" Padding="10,8" Margin="0,4,0,0">
          <StackPanel>
            <TextBlock x:Name="GuideText" Foreground="#e8e0d0" FontSize="12" TextWrapping="Wrap"/>
            <StackPanel Orientation="Horizontal" Margin="0,6,0,0">
              <Button x:Name="GuideAdd" Padding="10,3">Add guide</Button>
              <Button x:Name="GuideNo" Padding="10,3" Margin="6,0,0,0">No thanks</Button>
            </StackPanel>
          </StackPanel>
        </Border>
        <StackPanel x:Name="Settings" Visibility="Collapsed" Margin="0,8,0,0">
          <StackPanel Margin="0,8,0,0">
            <TextBlock x:Name="SyncInfo" Foreground="#a09684" Margin="0,0,0,8" TextWrapping="Wrap"/>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
              <Button x:Name="OpenPob" Padding="10,4">Open PoB2</Button>
              <Button x:Name="Sync" Padding="10,4" ToolTip="Only if you turned off automatic sync">Sync now</Button>
            </StackPanel>
            <TextBlock Text="Guide for this profile" Margin="0,0,0,4"/>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
              <ComboBox x:Name="Guide" Width="220" Margin="0,0,8,0"/>
              <Button x:Name="AddGuide" Padding="10,3" ToolTip="Copies a .build guide file (for example from Maxroll) into the game's Build Planner folder">Add file...</Button>
            </StackPanel>
            <TextBlock Text="New profile for another character" Margin="0,0,0,4"/>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
              <ComboBox x:Name="NewChar" Width="220" Margin="0,0,8,0"/>
              <Button x:Name="NewMake" Padding="10,3">Create</Button>
              <Button x:Name="NewFetch" Padding="10,3">Fetch characters</Button>
            </StackPanel>
            <CheckBox x:Name="Follow" IsChecked="True" Margin="0,0,0,8">Switch profile to the character I play</CheckBox>
            <CheckBox x:Name="Auto" IsChecked="True" Margin="0,0,0,8">Sync automatically</CheckBox>
            <CheckBox x:Name="OnTop" IsChecked="True" Margin="0,0,0,8">Keep this window on top of the game</CheckBox>
            <WrapPanel Margin="0,0,0,8">
              <Button x:Name="CheckNow" Padding="10,4" Margin="0,0,8,0">Check for updates</Button>
              <TextBlock x:Name="UpdState" Foreground="#a09684" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center"/>
            </WrapPanel>
            <Expander Header="QUEST REWARDS" Margin="0,4,0,4">
              <StackPanel Margin="0,6,0,0">
                <TextBlock Foreground="#a09684" TextWrapping="Wrap" Margin="0,0,0,6">The game does not tell us which quest rewards you have taken. Tick them once, or your numbers will be too low.</TextBlock>
                <ScrollViewer MaxHeight="240" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Quests" Margin="0,0,8,0"/></ScrollViewer>
              </StackPanel>
            </Expander>
            <Expander Header="MORE SETTINGS" Margin="0,4,0,0">
              <StackPanel Margin="0,8,0,0">
              <CheckBox x:Name="SoundOn" IsChecked="True" Margin="0,0,0,8">Play a sound when an item is worth a look</CheckBox>
              <CheckBox x:Name="CheckUpd" IsChecked="True" Margin="0,0,0,8" ToolTip="Asks github.com at start and then every hour if there is a new version. Nothing is installed until you click Update now.">Check for new versions</CheckBox>
              <CheckBox x:Name="Hide" IsChecked="True" Margin="0,0,0,8">Hide the comparison after 90 seconds</CheckBox>
              <CheckBox x:Name="Toast" IsChecked="True" Margin="0,0,0,8">Quick verdict when you press Ctrl+C</CheckBox>
              <TextBlock Text="Quick verdict position" Foreground="#a09684" Margin="0,0,0,4"/>
              <ComboBox x:Name="ToastPos" Margin="0,0,0,8"/>
              <TextBlock Text="Act you are in (sets the resistance penalty):" Foreground="#a09684" Margin="0,0,0,4"/>
              <ComboBox x:Name="Act" Width="120" HorizontalAlignment="Left"/>
              <TextBlock Text="Guide step:" Foreground="#a09684" Margin="0,8,0,4"/>
              <ComboBox x:Name="Step" Width="180" HorizontalAlignment="Left"/>
              <TextBlock x:Name="VerText" Foreground="#a09684" FontSize="11" Margin="0,10,0,0"/>
              <Button x:Name="ShowWelcome" Padding="10,3" HorizontalAlignment="Left" Margin="0,10,0,0">Show welcome again</Button>
              <TextBlock Foreground="#a09684" FontSize="11" TextWrapping="Wrap" Margin="0,12,0,0">Unofficial, not affiliated with Grinding Gear Games. Numbers by Path of Building Community.</TextBlock>
              </StackPanel>
            </Expander>
          </StackPanel>
        </StackPanel>
      </StackPanel>
    </Border>
    <UniformGrid x:Name="Tabs" DockPanel.Dock="Top" Rows="1" Margin="4,10,4,0">
      <Button x:Name="TabItem" Style="{StaticResource Tab}">Now</Button>
      <Button x:Name="TabChar" Style="{StaticResource Tab}">Character</Button>
      <Button x:Name="TabGear" Style="{StaticResource Tab}">Gear</Button>
      <Button x:Name="TabGuide" Style="{StaticResource Tab}">Guide</Button>
    </UniformGrid>
    <TextBlock DockPanel.Dock="Bottom" HorizontalAlignment="Center" FontSize="11" Foreground="#a09684" Margin="0,2,0,0">Exile Compass, a Path of Exile 2 helper by <Hyperlink x:Name="Author" NavigateUri="https://github.com/Buffa0" Foreground="#d8b26a">Buffa0</Hyperlink></TextBlock>
    <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="0,8,0,4"><StackPanel x:Name="Body" Margin="4,4,8,4"/></ScrollViewer>
  </DockPanel>
  </Grid>
</Window>
"@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
# our own icon and name in the title bar and taskbar; without this Windows shows the program as PowerShell
$iconFile = Join-Path $PSScriptRoot 'assets\exile-compass.ico'
if (Test-Path -LiteralPath $iconFile) { try { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$iconFile) } catch {} }
try {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Gv {
  public static class Taskbar {
    [StructLayout(LayoutKind.Sequential, Pack = 4)] struct Key { public Guid Id; public uint Pid; }
    [StructLayout(LayoutKind.Sequential)] struct Value { public ushort Type; public ushort A, B, C; public IntPtr Text; public IntPtr Rest; }
    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IStore { void GetCount(out uint n); void GetAt(uint i, out Key k); void GetValue(ref Key k, out Value v); void SetValue(ref Key k, ref Value v); void Commit(); }
    [DllImport("shell32.dll", PreserveSig = false)] static extern void SHGetPropertyStoreForWindow(IntPtr window, ref Guid iid, out IStore store);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    static void Set(IStore s, uint pid, string text) {
      Key k = new Key(); k.Id = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); k.Pid = pid;
      Value v = new Value(); v.Type = 31; v.Text = Marshal.StringToCoTaskMemUni(text);
      try { s.SetValue(ref k, ref v); } finally { Marshal.FreeCoTaskMem(v.Text); }
    }
    public static void SetProcess(string id) { SetCurrentProcessExplicitAppUserModelID(id); }
    // 2 = the command a pinned button runs, 3 = its icon, 4 = its name, 5 = the program id (written last)
    public static void SetWindow(IntPtr window, string id, string name, string command, string icon) {
      Guid iid = typeof(IStore).GUID; IStore s;
      SHGetPropertyStoreForWindow(window, ref iid, out s);
      try { Set(s, 2, command); if (icon != "") Set(s, 3, icon); Set(s, 4, name); Set(s, 5, id); s.Commit(); } finally { Marshal.ReleaseComObject(s); }
    }
  }
}
'@
  [Gv.Taskbar]::SetProcess('Buffa0.ExileCompass')
  $win.Add_SourceInitialized({
    try {
      $cmd = "`"$env:SystemRoot\System32\conhost.exe`" --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File `"$PSCommandPath`""
      $ico = if (Test-Path -LiteralPath $iconFile) { "$iconFile,0" } else { '' }
      [Gv.Taskbar]::SetWindow((New-Object Windows.Interop.WindowInteropHelper $win).Handle, 'Buffa0.ExileCompass', 'Exile Compass', $cmd, $ico)
    } catch { Write-Log "taskbar name: $($_.Exception.Message)" }
  })
} catch {}
$ui = @{}; foreach ($n in 'Step','ToastPos','Toast','Hide','Prof','Guide','AddGuide','NewRow','NewText','NewHere','NewChar','NewMake','NewFetch','Follow','GuideBar','GuideText','GuideAdd','GuideNo','TabItem','TabChar','TabGear','TabGuide','Cog','Settings','Alert','AlertText','AlertOpen','Auto','Sync','OpenPob','Title','SyncInfo','Chips','Root','Head','Sub','Act','Quests','Body','Author','ShowWelcome','OnTop','SoundOn','CheckUpd','VerText','Live','LiveChange','LiveBar','LiveDone','LiveRest','UpdBar','UpdText','UpdNow','UpdLater','CheckNow','UpdState') { $ui[$n] = $win.FindName($n) }
$ui.ShowWelcome.Add_Click({ Remove-Item -LiteralPath $welcomeFile -ErrorAction SilentlyContinue; Open-View { Show-Latest } })
$ui.Author.Add_RequestNavigate({ param($s, $e) Start-Process 'https://github.com/Buffa0'; $e.Handled = $true })
. (Join-Path $PSScriptRoot 'tema.ps1')
. (Join-Path $PSScriptRoot 'update.ps1')
Set-Theme
$script:Version = $(try { "$(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.txt') -TotalCount 1)".Trim() } catch { '1.0.0' })
$updateBase = 'https://raw.githubusercontent.com/Buffa0/exile-compass/main'
'Act 1','Act 2','Act 3','Act 4','Act 5','Act 6','Endgame' | ForEach-Object { [void]$ui.Act.Items.Add($_) }
$ui.Act.SelectedIndex = 0
'Top center', 'Top left', 'Top right', 'At the mouse' | ForEach-Object { [void]$ui.ToastPos.Items.Add($_) }
$topFile = Join-Path $PSScriptRoot 'ontop.txt'
$ui.OnTop.IsChecked = -not ((Test-Path $topFile) -and ((Get-Content $topFile -TotalCount 1) -eq '0'))
$win.Topmost = [bool]$ui.OnTop.IsChecked
$ui.OnTop.Add_Click({ $win.Topmost = [bool]$ui.OnTop.IsChecked; try { Set-Content -LiteralPath $topFile -Value $(if ($ui.OnTop.IsChecked) { '1' } else { '0' }) } catch {} })
function Link-Pref($box, $file) {
  $path = Join-Path $PSScriptRoot $file
  $box.IsChecked = -not ((Test-Path -LiteralPath $path) -and ((Get-Content -LiteralPath $path -TotalCount 1) -eq '0'))
  $box.Tag = $path
  $box.Add_Click({ try { Set-Content -LiteralPath $this.Tag -Value $(if ($this.IsChecked) { '1' } else { '0' }) } catch {} })
}
Link-Pref $ui.SoundOn 'ljud.txt'
Link-Pref $ui.CheckUpd 'uppd.txt'
$ui.VerText.Text = "Exile Compass version $($script:Version)"
$posFile = Join-Path $PSScriptRoot 'plats.txt'
$ui.ToastPos.SelectedIndex = $(if (Test-Path $posFile) { [int](Get-Content $posFile -TotalCount 1) } else { 0 })
$ui.ToastPos.Add_SelectionChanged({ try { Set-Content -LiteralPath $posFile -Value $ui.ToastPos.SelectedIndex } catch {} })
$script:seq = 0; $script:browse = $null; $script:ascended = $false; $script:loading = $false; $script:logLevel = 0; $script:loaded = ''; $script:last = ''; $script:item = ''; $script:shownAt = Get-Date

# the engine is slow: the same question is answered from memory until the character changes
$script:cache = @{}
function Invoke-Engine($name, $arg = '') {
  $key = "$name`n$arg"
  if (-not $script:cache.ContainsKey($key)) { $script:cache[$key] = [Lua]::Call($name, [string]$arg) }
  $script:cache[$key]
}
# the next heavy part that is not worked out yet, or nothing
function Get-WarmJob {
  $jobs = @(, @('Character', ''))
  if ($script:isMinion) { $jobs += , @('Minions', '') }
  $file = [string]$script:files[(Get-Step)]
  if ($file) { $jobs += , @('MissedSteps', $file) }
  $jobs += , @('NextUp', [string](Get-EngineStep))
  foreach ($job in $jobs) { if (-not $script:cache.ContainsKey("$($job[0])`n$($job[1])")) { return , $job } }
  # the guide's gem advice, one skill at a time
  for ($k = 1; $file -and $k -le 30; $k++) {
    $arg = "$file`n`n$k"
    if ($script:cache.ContainsKey("AdviceCheck`n$arg")) { if ($script:cache["AdviceCheck`n$arg"] -eq 'END') { break }; continue }
    return , @('AdviceCheck', $arg)
  }
}
# a part is worked out: keep it and redraw what depends on it
function Complete-Warm($name, $arg, $answer) {
  $script:cache["$name`n$arg"] = $answer
  if ($name -eq 'Minions') { [void](Get-TotalDps) }   # tells the engine how many skeletons you have, before anything is measured
  if ($name -eq 'MissedSteps' -and $answer) { Update-HomeLater }
  if ($name -eq 'AdviceCheck' -and $answer -ne 'END' -and (Test-Lowers ($answer -split "`t"))) { Update-HomeLater }
}
# precomputes the heavy parts, one step at a time, so the tabs open instantly. True = did one part, there may be more
function Invoke-Warm {
  $job = Get-WarmJob
  if (-not $job) { return $false }
  Complete-Warm $job[0] $job[1] ([Lua]::Call($job[0], [string]$job[1]))
  $true
}
# something new is worked out: redraw Now if it is the one showing
function Update-HomeLater { if ($script:homeBox -and $script:view -eq 'item' -and -not $script:item) { Update-Home $script:homeBox } }
# half a percent is noise, not a warning
function Test-Lowers($f) { $f[0] -eq 'CHECK' -and [double]$f[5] -lt [double]$f[4] * 0.995 }
# the guide's advice. A gem that would lower your total DPS becomes a warning instead of something to do
function Get-Advice($step) {
  $file = [string]$script:files[$step]
  $lowers = @{}
  for ($k = 1; $k -le 30; $k++) {
    $answer = $script:cache["AdviceCheck`n$file`n`n$k"]
    if ($null -eq $answer -or $answer -eq 'END') { break }
    $f = $answer -split "`t"; if (Test-Lowers $f) { $lowers[$f[1]] = $f }
  }
  foreach ($line in ((Invoke-Engine 'Advise' "$step`n$([int][bool]$script:quests['King In The Mists'])`n$file") -split "`n")) {
    $f = $line -split "`t"
    $low = if ($f[1] -eq 'todo' -and $f[2] -eq 'Skills' -and $f[3] -match '^(.+?): add ') { $lowers[$Matches[1]] }
    if (-not $low) { $line; continue }
    $keep = if ($low[3]) { "keep $($low[3]) and wait with $($low[2])" } else { "wait with $($low[2])" }
    "ADVICE`twarn`tSkills`t$($low[1]): $keep (the guide has this, but right now it would lower your total DPS from $('{0:N0}' -f [int]$low[4]) to $('{0:N0}' -f [int]$low[5]))"
  }
}
# the heavy parts run on their own thread; these timers only start them and pick up the answers.
# gen goes up when the character or the counts change, so an answer for the old one is thrown away
$script:gen = 0; $script:warmJob = $null; $script:powerJob = $null; $script:cmpJob = $null
$script:warm = New-Object Windows.Threading.DispatcherTimer
$script:warm.Interval = [TimeSpan]::FromMilliseconds(250)
$script:warm.Add_Tick({
  try {
    if (-not $script:loaded) { return }
    $j = $script:warmJob
    if ($j) {
      if (-not $j.Done) { return }
      $script:warmJob = $null
      if ($j.Gen -eq $script:gen) {
        if ($j.Error) { throw $j.Error }
        Complete-Warm $j.Fn $j.Arg $j.Result
      }
    }
    $next = Get-WarmJob
    if ($next) { $script:warmJob = [Lua]::Begin($next[0], [string]$next[1], $script:gen) } else { $script:warm.Stop() }
  } catch { $script:warm.Stop(); Write-Log "precompute: $($_.Exception.Message)" }
})
# next passives are computed in the background, one slice at a time, until something changes
$script:passBox = $null; $script:homeBox = $null
$script:isMinion = $true   # set on every load: the Spirit and minion boxes are only shown for minion builds
$script:power = New-Object Windows.Threading.DispatcherTimer
$script:power.Interval = [TimeSpan]::FromMilliseconds(250)
$script:power.Add_Tick({
  try {
    if (-not $script:loaded) { return }
    $j = $script:powerJob
    if ($j) {
      if (-not $j.Done) { return }
      $script:powerJob = $null
      if ($j.Gen -eq $script:gen) {
        if ($j.Error) { throw $j.Error }
        if ($j.Result -eq '0') { $script:power.Stop(); if ($script:passBox) { Update-Passives $script:passBox }; Update-HomeLater; return }
      }
    }
    $script:powerJob = [Lua]::Begin('PowerStep', '', $script:gen)
  } catch { $script:power.Stop(); Write-Log "passives: $($_.Exception.Message)" }
})
function Clear-Cache { $script:gen++; $script:warmJob = $null; $script:powerJob = $null; $script:cache = @{}; $script:warm.Stop(); $script:warm.Start(); $script:power.Stop(); $script:power.Start() }
function Get-Brush($c) { [Windows.Media.BrushConverter]::new().ConvertFromString($c) }
function New-Text($text, $color = '#e8e0d0', $size = 14, [switch]$Bold) {
  $t = New-Object Windows.Controls.TextBlock -Property @{ Text = $text; Foreground = (Get-Brush $color); FontSize = $size; TextWrapping = 'Wrap' }
  if ($Bold) { $t.FontWeight = 'Bold'; $t.FontFamily = $theme.Serif }
  $t
}
function New-Box($child, $back = '#1d1a16', $edge = '#3a332a') {
  $b = New-Object Ornate -Property @{ Child = $child; Padding = '14,10'; Margin = '0,0,0,10'; BorderThickness = '1.4' }
  $b.Background = if ($back -eq '#1d1a16') { $theme.Panel } else { Get-Brush ($back -replace '^#', '#eb') }
  $b.BorderBrush = if ($edge -eq '#3a332a' -or $edge -eq '#d8b26a') { $theme.Gold } else { Get-Brush $edge }
  $b
}
function Get-Tone([double]$v) { if ($v -ge 1) { '#7fc97f' } elseif ($v -le -1) { '#e8766b' } else { '#a09684' } }
function Format-Signed([double]$v, $unit = '') { $(if ($v -gt 0) { '+' } else { '' }) + [Math]::Round($v, 1) + $unit }
function New-Grid([string[]]$widths) {
  $g = New-Object Windows.Controls.Grid
  foreach ($w in $widths) {
    $c = New-Object Windows.Controls.ColumnDefinition
    $c.Width = [Windows.GridLengthConverter]::new().ConvertFromString($w)
    $g.ColumnDefinitions.Add($c)
  }
  $g
}
function New-Head($title, $sub) {
  $p = New-Object Windows.Controls.StackPanel
  [void]$p.Children.Add((New-Text $title '#d8b26a' 12 -Bold))
  if ($sub) { $t = New-Text $sub '#a09684' 11; $t.Margin = '0,1,0,4'; $t.TextWrapping = 'Wrap'; [void]$p.Children.Add($t) }
  $p
}
function Add-Cell($grid, $el, $col, $row = 0) { [Windows.Controls.Grid]::SetColumn($el, $col); [Windows.Controls.Grid]::SetRow($el, $row); [void]$grid.Children.Add($el) }
# one row: name | now | new | difference | percent, every other row tinted
function New-Row($cells, $back) {
  $g = New-Grid '*', '58', '62', '64', '58'
  for ($i = 0; $i -lt $cells.Count; $i++) {
    $cells[$i].VerticalAlignment = 'Center'
    if ($i -gt 0) { $cells[$i].TextAlignment = 'Right' }
    Add-Cell $g $cells[$i] $i
  }
  New-Object Windows.Controls.Border -Property @{ Child = $g; Background = (Get-Brush $back); CornerRadius = '4'; Padding = '8,6' }
}
function New-Table($title, $rows) {
  $stack = New-Object Windows.Controls.StackPanel
  $head = @((New-Text $title '#d8b26a' 12 -Bold)) + @('NOW', 'NEW', 'CHANGE' | ForEach-Object { New-Text $_ '#a09684' 10 -Bold })
  [void]$stack.Children.Add((New-Row $head '#00000000'))
  $n = 0
  foreach ($r in $rows) {
    $name = New-Text ($r[0] -replace ' \((DPS|DMG)\)$', '') '#e8e0d0' 14
    if ($r[0] -match '\((DPS|DMG)\)$') {
      $unit = New-Object Windows.Documents.Run "  $($Matches[1])"
      $unit.Foreground = Get-Brush '#a09684'; $unit.FontSize = 10
      $name.Inlines.Add($unit)
    }
    $same = [Math]::Abs($r[4]) -lt 0.05
    $delta = New-Text $(if ($same) { [string][char]0x2013 } else { $r[3] }) $(if ($same) { '#a09684' } else { Get-Tone $r[4] }) 14 -Bold
    $cells = @($name, (New-Text $r[1] '#a09684' 14), (New-Text $r[2] '#ffffff' 14 -Bold), $delta)
    if ($r.Count -gt 5) { $cells += New-Text $r[5] (Get-Tone $r[4]) 12 }
    [void]$stack.Children.Add((New-Row $cells $(if ($n++ % 2) { '#00000000' } else { '#22d9bd80' })))
  }
  $box = New-Box $stack; $box.Padding = '4,6'
  $box
}
# the guides are read from the build files in the game's Build Planner folder
function G($base, $stats) { @{ base = $base; stats = $stats } }
$planner = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Path of Exile 2\BuildPlanner'
$script:guide = [ordered]@{}; $script:guideName = ''; $script:files = @{}; $script:mins = @(); $script:minion = $false

function Get-Guides {
  $all = @{}
  foreach ($f in @(Get-ChildItem -LiteralPath $planner -Filter *.build -ErrorAction SilentlyContinue)) {
    if ($f.BaseName -match '^(.+?) (\d+) (.+)$') { $name, $order, $title = $Matches[1], [int]$Matches[2], $Matches[3] }
    elseif ($f.BaseName -match '^(.+) - (.+)$') { $name, $order, $title = $Matches[1], 0, $Matches[2] }
    else { $name, $order, $title = $f.BaseName, 0, $f.BaseName }
    $title = $title -replace ' \(level \d+\)$', ''
    $title = switch ($title) { 'Crossbow' { 'Campaign Crossbow' } 'Minions' { 'Campaign Minions' } default { $title } }
    if (-not $all.ContainsKey($name)) { $all[$name] = @() }
    $all[$name] += @{ title = $title; order = $order; file = $f.FullName }
  }
  $all
}
# a browser names a second download "name (1).build"
function Get-BuildTarget($path) { ([IO.Path]::GetFileNameWithoutExtension($path) -replace ' \(\d+\)$', '') + '.build' }
function Get-GuideName($file) {
  $base = [IO.Path]::GetFileNameWithoutExtension($file)
  if ($base -match '^(.+?) (\d+) (.+)$') { $Matches[1] } elseif ($base -match '^(.+) - (.+)$') { $Matches[1] } else { $base }
}
# build files in Downloads that are not in the Build Planner folder yet, or are newer than the copy there
function Find-NewBuilds($downloads, $planner, $declined) {
  $seen = @{}
  foreach ($f in @(Get-ChildItem -LiteralPath $downloads -Filter *.build -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)) {
    $file = Get-BuildTarget $f.Name
    if ($seen.ContainsKey($file)) { continue }
    $seen[$file] = $true
    $key = "$($f.Name)|$($f.LastWriteTimeUtc.Ticks)"
    if ($declined -contains $key) { continue }
    $old = Get-Item -LiteralPath (Join-Path $planner $file) -ErrorAction SilentlyContinue
    if ($old -and ($f.LastWriteTime -le $old.LastWriteTime -or (Get-FileHash -LiteralPath $f.FullName).Hash -eq (Get-FileHash -LiteralPath $old.FullName).Hash)) { continue }
    try { $j = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json } catch { continue }
    if (-not ($j.PSObject.Properties.Name -match '^(passives|skills|inventory_slots)$')) { continue }
    @{ path = $f.FullName; file = $file; key = $key; update = [bool]$old }
  }
}
# copies the files (the originals stay) and gives the name of the last guide
function Add-BuildFiles($items, $planner) {
  [void](New-Item -ItemType Directory -Force $planner)
  foreach ($i in $items) { Copy-Item -LiteralPath $i.path -Destination (Join-Path $planner $i.file) -Force }
  Get-GuideName @($items)[-1].file
}
function ConvertTo-Stat($t) {
  $t = $t -replace 'local_energy_shield_\+% \(local\)', '% energy shield' -replace 'local_energy_shield \(local\)', 'energy shield' -replace 'Pseudo ', '' -replace ' \(local\)', ''
  $t = $t -replace '^\+?#%? (to |total )?', '' -replace '# to # ', '' -replace '#% ', '% '
  $t -replace '^Level of all Minion Skills', '+ minion skill levels' -replace '^Resistance$', 'resistances' -replace '^maximum Life$', 'life' -replace '^Attributes$', 'attributes' -replace '^increased Movement Speed$', 'movement speed' -replace '^all Elemental Resistances', 'all elemental res'
}
$slotIds = [ordered]@{ Weapon1 = 'Weapon'; Offhand1 = 'Offhand'; Helm1 = 'Helmet'; BodyArmour1 = 'Body Armour'; Gloves1 = 'Gloves'; Boots1 = 'Boots'; Amulet1 = 'Amulet'; Ring1 = 'Ring'; Belt1 = 'Belt' }
function Read-Slots($json, $level) {
  $slots = [ordered]@{}
  foreach ($id in $slotIds.Keys) {
    $mine = @($json.inventory_slots | Where-Object { $_.inventory_id -eq $id } | Sort-Object { $_.level_interval[0] })
    if (-not $mine.Count) { continue }
    $pick = @($mine | Where-Object { $level -ge $_.level_interval[0] -and $level -le $_.level_interval[1] })
    $it = if ($pick.Count) { $pick[0] } else { $mine[0] }
    $lines = @(($it.additional_text -replace '<[^>]*>\{', '' -replace '[{}]', '') -split "`r?`n")
    $base = $lines[0].Trim()
    if ($it.unique_name) { $base = "$($it.unique_name) (unique)" }
    $stats = @(); $raw = @(); $must = $false
    foreach ($l in $lines) {
      if ($l -match '^\s*Required:') { $must = $true }
      elseif ($l -match '^\s*Optional:') { $must = $false }
      elseif ($l -match '^\s*\d+\.\s*(.+?)\s*$') { $stats += $(if ($must) { '* ' } else { '' }) + (ConvertTo-Stat $Matches[1]); $raw += $Matches[1] }
    }
    $slots[$slotIds[$id]] = G $base $stats
    $slots[$slotIds[$id]].raw = $raw
  }
  $slots
}
function Import-Guide($name) {
  $script:guideName = $name; $script:guide = [ordered]@{}; $script:files = @{}; $script:mins = @(); $script:minion = $false
  $all = Get-Guides
  if (-not $name -or -not $all.ContainsKey($name)) { return }
  $steps = foreach ($s in $all[$name]) {
    try { $j = [IO.File]::ReadAllText($s.file, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json } catch { Write-Log "cannot read $($s.file)"; continue }
    $min = (@($j.inventory_slots | ForEach-Object { $_.level_interval[0] }) + 100 | Measure-Object -Minimum).Minimum
    @{ title = $s.title; order = $s.order; file = $s.file; json = $j; min = [int]$min }
  }
  foreach ($s in @($steps | Sort-Object { $_.min }, { $_.order })) {
    $script:guide[$s.title] = Read-Slots $s.json $script:level
    $script:files[$s.title] = $s.file
    $script:mins += , @($s.title, $s.min)
  }
  $script:minion = [bool](@($script:guide.Values | ForEach-Object { $_.Values } | ForEach-Object { $_.stats }) -match 'minion skill')
}
$slotNames = @{ 'Weapon' = 'Weapon'; 'Offhand' = 'Offhand'; 'Helmet' = 'Helmet'; 'Body Armour' = 'Body armour'; 'Gloves' = 'Gloves'; 'Boots' = 'Boots'; 'Amulet' = 'Amulet'; 'Ring' = 'Rings'; 'Belt' = 'Belt' }

function Set-Tab($view) {
  $script:view = $view
  $ui.Chips.Visibility = 'Collapsed'
  foreach ($pair in @(@('item', 'TabItem'), @('char', 'TabChar'), @('gear', 'TabGear'), @('guide', 'TabGuide'))) {
    $on = $pair[0] -eq $view
    $ui[$pair[1]].Background = if ($on) { $theme.Red } else { $theme.Stone }
    $ui[$pair[1]].Foreground = Get-Brush $(if ($on) { '#ffe7b0' } else { '#a7987b' })
    $ui[$pair[1]].Effect = if ($on) { New-Glow '#ff5a20' 14 } else { $null }
  }
}

function New-Tile($label, $value, $color, $sub, $subColor = '#a09684') {
  $s = New-Object Windows.Controls.StackPanel
  $l = New-Text $label.ToUpper() '#a09684' 10 -Bold; $l.TextAlignment = 'Center'; [void]$s.Children.Add($l)
  $v = New-Text "$value" $color 22 -Bold; $v.TextAlignment = 'Center'; $v.Effect = New-Glow "$color" 9; [void]$s.Children.Add($v)
  if ($sub) { $t = New-Text $sub $subColor 11; $t.TextAlignment = 'Center'; [void]$s.Children.Add($t) }
  $b = New-Box $s; $b.Margin = '3'; $b.Padding = '4,6'; $b
}
function New-TileRow($tiles) {
  $g = New-Object Windows.Controls.Primitives.UniformGrid
  $g.Rows = 1; $g.Margin = '-3,0,-3,4'
  foreach ($t in $tiles) { [void]$g.Children.Add($t) }
  $g
}

# how many of each minion you have: a manual choice is saved in antal.txt, otherwise skeletons get an automatic count
$script:auto = @{}   # automatic skeleton count: as many as fit in free Spirit
$script:counts = @{}

function Set-Count($name, $by) {
  $now = Get-Count $name
  $script:counts[$name] = [Math]::Max(0, [Math]::Min(30, $now + $by))
  Send-Counts
  try { Set-Content -LiteralPath (Join-Path $script:pdir 'antal.txt') -Encoding UTF8 -Value ($script:counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) } catch {}
  Show-Character
}

# removes the manual choice for some minions, so the count is computed automatically again
function Reset-Counts($names) {
  foreach ($n in $names) { [void]$script:counts.Remove($n) }
  try { Set-Content -LiteralPath (Join-Path $script:pdir 'antal.txt') -Encoding UTF8 -Value @($script:counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) } catch {}
  Send-Counts
  Show-Character
}

function New-Fold($header, $content) {
  New-Object Windows.Controls.Expander -Property @{ Header = "$header".ToUpper(); Content = $content; Foreground = (Get-Brush '#d9bd80'); Margin = '0,4,0,4' }
}
function Add-Head($text) { $t = New-Text "$([char]0x25C6)  $text  $([char]0x25C6)" '#c9a862' 12 -Bold; $t.TextAlignment = 'Center'; $t.Margin = '0,8,0,6'; [void]$ui.Body.Children.Add($t) }

# best way to fill free Spirit with skeletons: try every count of the first type, fill the rest with the second
function Get-Mix($types, $free) {
  if (-not $types.Count) { return @() }
  $a = $types[0]; $b = if ($types.Count -gt 1) { $types[1] }
  $best = $null
  for ($i = 0; $i -le [Math]::Floor($free / $a.cost); $i++) {
    $j = if ($b) { [Math]::Floor(($free - $i * $a.cost) / $b.cost) } else { 0 }
    $sum = $i * $a.without + $(if ($b) { $j * $b.without } else { 0 })
    if (-not $best -or $sum -gt $best.sum) { $best = @{ sum = $sum; counts = @($i, $j) } }
  }
  for ($k = 0; $k -lt $types.Count; $k++) { if ($best.counts[$k]) { [pscustomobject]@{ type = $types[$k]; n = [int]$best.counts[$k] } } }
}
# what the sacrifice costs in DPS: the average of your skeletons, times the number it takes. $null = too few.
function Get-Lost($groups, $takes) {
  $n = 0; $sum = 0
  foreach ($x in $groups) { $n += $x.n; $sum += $x.n * $x.with }
  if (-not $takes -or $n -lt $takes) { return $null }
  $takes * $sum / $n
}
# ---------------- Spirit: what it goes to and what fits ----------------
function Add-Spirit($rows, $mine, $spirit, $used) {
  $stack = New-Object Windows.Controls.StackPanel
  $lines = @(); $listed = 0; $skeletons = 0
  foreach ($r in $mine) {
    if ($r.cost -le 0) { continue }
    if ($r.skeleton) { if (-not $r.n) { continue }; $sum = $r.cost * $r.n; $skeletons += $sum; $lines += , @("$($r.n) x $($r.name)  (each $($r.cost))$(if ($r.auto) { '  auto' })", $sum) }
    else { $listed += $r.cost; $lines += , @($r.name, $r.cost) }
  }
  if ($used - $listed -gt 0) { $lines += , @('Other', ($used - $listed)) }
  $left = $spirit - $used - $skeletons
  foreach ($l in $lines) {
    $g = New-Grid '*', '50'; $g.Margin = '0,3,0,0'
    Add-Cell $g (New-Text $l[0] '#c9c0ad' 13) 0
    $v = New-Text "$($l[1])" '#ffffff' 13 -Bold; $v.TextAlignment = 'Right'; Add-Cell $g $v 1
    [void]$stack.Children.Add($g)
  }
  $t = New-Text $(if ($left -lt 0) { "$(-$left) too much. Reduce the skeletons with the minus button below." } else { "Free: $left" }) $(if ($left -lt 0) { '#e8766b' } else { '#7fc97f' }) 14 -Bold
  $t.Margin = '0,6,0,0'; [void]$stack.Children.Add($t)
  if ($left -gt 0) {
    $tips = @()
    if (-not ($mine | Where-Object { $_.name -eq 'Wolf Pack' }) -and $script:level -ge 35 -and $left -ge 60) { $tips += 'Wolf Pack (60 Spirit) fits, the guide has it from level 35.' }
    else {
      # the guide wants Snipers first
      foreach ($r in @($rows | Where-Object { $_.skeleton -and $_.cost -gt 0 } | Sort-Object @{ Expression = { $_.name -ne 'Skeletal Sniper' } })) {
        $fit = [Math]::Floor($left / $r.cost)
        if ($fit) { $tips += "Add $fit more $($r.name)."; break }
      }
    }
    if (-not $tips.Count) { $tips += 'Nothing more fits right now.' }
    foreach ($tip in $tips) { [void]$stack.Children.Add((New-Text $tip '#e8c46a' 13)) }
  }
  $hand = @($mine | Where-Object { $_.skeleton -and $script:counts.ContainsKey($_.name) })
  $n = New-Text $(if ($hand.Count) { 'You set the skeleton count yourself.' } else { 'The skeleton count is computed automatically. Change it with minus and plus below.' }) '#a09684' 11; $n.Margin = '0,4,0,0'; [void]$stack.Children.Add($n)
  if ($hand.Count) {
    $reset = New-Object Windows.Controls.Button -Property @{ Content = 'Auto'; FontSize = 11; Padding = '8,3'; HorizontalAlignment = 'Left'; Margin = '0,4,0,0' }
    $reset.ToolTip = 'Compute the skeleton count automatically again.'
    $reset.Tag = @($hand | ForEach-Object name)
    $reset.Add_Click({ Reset-Counts @($this.Tag) })
    [void]$stack.Children.Add($reset)
  }
  $state = if ($left -lt 0) { "$(-$left) over" } else { "$left free" }
  $script:spiritFold = New-Fold "SPIRIT  $spirit   $([char]0x25C6)   $state" (New-Box $stack '#27210f' '#d8b26a')
}

# computes how many skeletons fit, for types you have not set yourself and that the game does not count for you
function Update-Auto($mine, $spirit, $used) {
  $script:auto = @{}
  $fixed = Get-Summons
  $taken = 0
  foreach ($r in $mine) { if ($r.skeleton -and $fixed.ContainsKey($r.name)) { $taken += $r.cost * $fixed[$r.name] } }
  $skel = @($mine | Where-Object { $_.skeleton -and $_.cost -gt 0 -and -not $fixed.ContainsKey($_.name) })
  if ($skel.Count) {
    $arg = "$($spirit - $used - $taken)`n" + (($skel | ForEach-Object { "$($_.name)=$($_.cost)" }) -join "`n")
    foreach ($line in ((Invoke-Engine 'SkeletonFit' $arg) -split "`n")) { $f = $line -split "`t"; if ($f[0] -eq 'FIT') { $script:auto[$f[1]] = [int]$f[2] } }
  }
  Send-Counts
}
# the profile remembers which skills count in Full DPS ("-" = none, empty = Path of Building's own marks)
function Apply-FullDps {
  $v = Read-Value 'fulldps.txt'
  if ($v -ne '') { [void][Lua]::Call('SetFullDps', ($v -split ';') -join "`n") }
}
function Set-FullDps {
  $names = @($script:fullBoxes | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Content })
  Save-Value 'fulldps.txt' $(if ($names.Count) { $names -join ';' } else { '-' })
  Apply-FullDps; Clear-Cache; $script:fullOpen = $true; Show-Character
}
# DPS for builds without minions: the skills marked "Include in Full DPS" in PoB, or else the main skill
function Get-AttackDps {
  $r = @{ mode = ''; total = 0; name = ''; rows = @() }
  foreach ($line in ((Invoke-Engine 'Attack') -split "`n")) {
    $f = $line -split "`t"
    if ($f[0] -eq 'ATTACK') { $r.mode = $f[1]; $r.total = [int]$f[2]; $r.name = $f[3] }
    elseif ($f[0] -eq 'SKILL') { $r.rows += , @($f[1], [int]$f[2]) }
  }
  $r
}
function Add-AttackDps {
  $d = Get-AttackDps
  $top = New-Object Windows.Controls.StackPanel
  $h = New-Text $(if ($d.mode -eq 'full') { 'FULL DPS' } else { 'MAIN SKILL DPS' }) '#c9a862' 12 -Bold; $h.TextAlignment = 'Center'; [void]$top.Children.Add($h)
  $big = New-Text ('{0:N0}' -f $d.total) '#ffffff' 46 -Bold
  $big.TextAlignment = 'Center'; $big.Foreground = New-Linear 90 @('#fffdf4', 0.0, '#ffdd92', 0.6, '#c98a2c', 1.0); $big.Effect = New-Glow '#ff7a1c' 20
  [void]$top.Children.Add($big)
  $sub = if ($d.mode -eq 'full') { 'skills marked in Path of Building' } else { $d.name }
  $u = New-Text $sub '#a2937a' 12; $u.TextAlignment = 'Center'; $u.Margin = '0,0,0,4'; [void]$top.Children.Add($u)
  $max = ($d.rows | ForEach-Object { $_[1] } | Measure-Object -Maximum).Maximum
  foreach ($r in $d.rows) {
    $g = New-Grid '*', '80'; $g.Margin = '0,8,0,0'
    foreach ($height in 1, 2) { $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto })) }
    Add-Cell $g (New-Text $r[0] '#f0e2c0' 14 -Bold) 0
    $v = New-Text ('{0:N0}' -f $r[1]) '#ffffff' 16 -Bold; $v.TextAlignment = 'Right'; Add-Cell $g $v 1
    $share = if ($max) { [Math]::Max(0.002, [Math]::Min(0.998, $r[1] / $max)) } else { 0.002 }
    $bar = New-Object Windows.Controls.Grid
    foreach ($part in $share, (1 - $share)) { $bar.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = (New-Object Windows.GridLength ([double]$part), ([Windows.GridUnitType]::Star)) })) }
    Add-Cell $bar (New-Object Windows.Controls.Border -Property @{ Background = (Get-Brush '#7fc97f'); Height = 4 }) 0
    $back = New-Object Windows.Controls.Border -Property @{ Child = $bar; Background = (Get-Brush '#070504'); BorderBrush = (Get-Brush '#2e2416'); BorderThickness = '1'; Margin = '0,4,0,0' }
    [Windows.Controls.Grid]::SetColumnSpan($back, 2); Add-Cell $g $back 0 1
    [void]$top.Children.Add($g)
  }
  if ($d.mode -ne 'full') { $n = New-Text 'Only your main skill is counted. Tick the skills you use together below to get a Full DPS.' '#a09684' 11; $n.Margin = '0,8,0,0'; $n.TextWrapping = 'Wrap'; [void]$top.Children.Add($n) }
  [void]$ui.Body.Children.Add((New-Box $top))
  # choose which skills count in Full DPS (kept in the profile, nothing is changed in Path of Building)
  $pick = New-Object Windows.Controls.StackPanel
  $script:fullBoxes = @()
  $seen = @{}
  foreach ($line in ([Lua]::Call('SkillList', '') -split "`n" | Where-Object { $_.StartsWith('SKILLGROUP') })) {
    $f = $line -split "`t"; if ($seen[$f[1]]) { continue }; $seen[$f[1]] = $true
    $cb = New-Object Windows.Controls.CheckBox -Property @{ Content = $f[1]; IsChecked = ($f[2] -eq '1'); Margin = '0,3,0,0'; Foreground = (Get-Brush '#e8e0d0') }
    $cb.Add_Click({ Open-View { Set-FullDps } }); $script:fullBoxes += $cb; [void]$pick.Children.Add($cb)
  }
  $reset = New-Object Windows.Controls.Button -Property @{ Content = "Use Path of Building's own marks"; Margin = '0,8,0,0'; Padding = '8,2'; HorizontalAlignment = 'Left' }
  $reset.Add_Click({ Open-View { Save-Value 'fulldps.txt' ''; Update-Character -Force | Out-Null; $script:fullOpen = $true; Show-Character } })
  [void]$pick.Children.Add($reset)
  $fold = New-Fold 'Choose skills for Full DPS' (New-Box $pick '#27210f' '#d8b26a')
  if ($script:fullOpen) { $fold.IsExpanded = $true; $script:fullOpen = $false }
  [void]$ui.Body.Children.Add($fold)
}
# how much of the total Pain Offering gives: a bar with the part without it and the bonus
function Add-OfferBar($box, $with, $without) {
  $bonus = $with - $without
  if ($without -le 0 -or [Math]::Round($bonus) -eq 0) {
    $t = New-Text 'Pain Offering adds nothing right now' '#a2937a' 12; $t.TextAlignment = 'Center'; $t.Margin = '0,0,0,4'; [void]$box.Children.Add($t); return
  }
  $good = $bonus -gt 0
  $g = New-Grid "$([Math]::Round([Math]::Min($with, $without)))*", '2', "$([Math]::Round([Math]::Abs($bonus)))*"
  $g.Height = 9; $g.Margin = '24,4,24,0'
  $base = New-Object Windows.Controls.Border -Property @{ Background = (Get-Brush '#8a7a5c'); CornerRadius = '5,0,0,5' }
  $extra = New-Object Windows.Controls.Border -Property @{ Background = (Get-Brush $(if ($good) { '#e8872c' } else { '#7a3a33' })); CornerRadius = '0,5,5,0' }
  if ($good) { $extra.Effect = New-Glow '#ff7a1c' 10 }
  Add-Cell $g $base 0; Add-Cell $g $extra 2; [void]$box.Children.Add($g)
  $d = New-Object Windows.Controls.DockPanel; $d.Margin = '24,5,24,4'
  $sign = if ($good) { '+' } else { '-' }
  $gain = New-Text ("$sign{0:N0} ($sign{1:N0} %) Pain Offering" -f [Math]::Abs($bonus), [Math]::Abs($bonus / $without * 100)) $(if ($good) { '#f0a055' } else { '#e8766b' }) 12 -Bold
  [Windows.Controls.DockPanel]::SetDock($gain, 'Right'); [void]$d.Children.Add($gain)
  [void]$d.Children.Add((New-Text ("{0:N0} without it" -f $without) '#b4a88e' 12))
  [void]$box.Children.Add($d)
}
function Add-Dps {
  if (-not $script:isMinion) { Add-AttackDps; return }
  $script:spiritFold = $null
  $rows = @(); $spirit = 0; $used = 0; $takes = 0
  foreach ($line in ((Invoke-Engine 'Minions') -split "`n")) {
    $f = $line -split "`t"
    if ($f[0] -eq 'SPIRIT') { $spirit = [int]$f[1]; $used = [int]$f[2] }
    elseif ($f[0] -eq 'OFFER') { $takes = [int]$f[1] }
    elseif ($f[0] -eq 'MIN') { $rows += [pscustomobject]@{ name = $f[1]; with = [int]$f[2]; without = [int]$f[3]; hit = [int]$f[4]; cost = [int]$f[5]; skeleton = $f[6] -eq '1'; mine = $f[7] -eq '1'; n = 0; auto = $false } }
  }
  $mine = @($rows | Where-Object mine)
  if (-not $mine.Count) { [void]$ui.Body.Children.Add((New-Box (New-Text 'No minions found. Add minion skills and change area, and they will be synced.' '#c9c0ad' 13))); return }
  Update-Auto $mine $spirit $used
  foreach ($r in $mine) { $r.n = Get-Count $r.name; $r.auto = $script:auto.ContainsKey($r.name) -and -not $script:counts.ContainsKey($r.name) -and -not (Get-Summons).ContainsKey($r.name) }
  Add-Spirit $rows $mine $spirit $used
  $with = 0; $without = 0
  foreach ($r in $mine) { $with += $r.with * $r.n; $without += $r.without * $r.n }
  $skel = @($mine | Where-Object skeleton)
  $lost = Get-Lost @($skel | ForEach-Object { [pscustomobject]@{ n = $_.n; with = $_.with } }) $takes
  # too few to sacrifice: then it gives no buff at all
  if ($takes -and $null -eq $lost) { $with = $without } elseif ($takes) { $with -= $lost }

  $top = New-Object Windows.Controls.StackPanel
  $h = New-Text 'TOTAL DPS' '#c9a862' 12 -Bold; $h.TextAlignment = 'Center'; [void]$top.Children.Add($h)
  $big = New-Text ("{0:N0}" -f $(if ($takes) { $with } else { $without })) '#ffffff' 46 -Bold
  $big.TextAlignment = 'Center'; $big.Foreground = New-Linear 90 @('#fffdf4', 0.0, '#ffdd92', 0.6, '#c98a2c', 1.0); $big.Effect = New-Glow '#ff7a1c' 20
  [void]$top.Children.Add($big)
  if ($takes) { Add-OfferBar $top $with $without }
  else { $u = New-Text 'all minions' '#a2937a' 12; $u.TextAlignment = 'Center'; $u.Margin = '0,0,0,4'; [void]$top.Children.Add($u) }
  $sorted = @($mine | Sort-Object { $(if ($takes) { $_.with } else { $_.without }) * $_.n } -Descending)
  $max = ($sorted | ForEach-Object { $(if ($takes) { $_.with } else { $_.without }) * $_.n } | Measure-Object -Maximum).Maximum
  foreach ($r in $sorted) {
    $gem = New-Gem $r.name
    $g = New-Grid '44', '*', '24', '28', '24', '66'; $g.Margin = '0,10,0,0'
    foreach ($height in 1, 2) { $g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = [Windows.GridLength]::Auto })) }
    Add-Cell $g $gem.icon 0
    $col = New-Object Windows.Controls.StackPanel
    [void]$col.Children.Add((New-Text $r.name '#f0e2c0' 14 -Bold))
    $col.VerticalAlignment = 'Center'
    $col.ToolTip = "$($r.without) DPS each, $($r.hit) per hit" + $(if ($r.cost) { ", $($r.cost) Spirit" })
    Add-Cell $g $col 1
    $fixed = (Get-Summons).ContainsKey($r.name)
    foreach ($b in @(@('-', -1, 2), @('+', 1, 4))) {
      if ($fixed) { continue }
      $btn = New-Object Windows.Controls.Button -Property @{ Content = $b[0]; Padding = '0,1'; Margin = '0'; VerticalAlignment = 'Center'; Tag = @($r.name, $b[1]) }
      $btn.Add_Click({ Open-View { Set-Count $this.Tag[0] $this.Tag[1] } })
      Add-Cell $g $btn $b[2]
    }
    $num = New-Text "$($r.n)" '#f0e2c0' 14 -Bold; $num.TextAlignment = 'Center'; $num.VerticalAlignment = 'Center'; Add-Cell $g $num 3
    $sum = (New-Object Windows.Controls.StackPanel -Property @{ VerticalAlignment = 'Center' })
    $mineDps = $(if ($takes) { $r.with } else { $r.without }) * $r.n
    # the sacrificed ones are deducted from the skeleton rows, so the rows add up to the total
    $count = ($skel | Measure-Object n -Sum).Sum
    if ($takes -and $r.skeleton -and $count -ge $takes) { $mineDps *= 1 - $takes / $count }
    $v = New-Text ("{0:N0}" -f $mineDps) '#ffffff' 18 -Bold; $v.TextAlignment = 'Right'; [void]$sum.Children.Add($v)
    Add-Cell $g $sum 5
    # the bar shows the share of the strongest
    $share = if ($max) { [Math]::Max(0.002, [Math]::Min(0.998, $mineDps / $max)) } else { 0.002 }
    $bar = New-Object Windows.Controls.Grid
    foreach ($part in $share, (1 - $share)) { $bar.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = (New-Object Windows.GridLength ([double]$part), ([Windows.GridUnitType]::Star)) })) }
    Add-Cell $bar (New-Object Windows.Controls.Border -Property @{ Background = $gem.bar; Height = 4 }) 0
    $back = New-Object Windows.Controls.Border -Property @{ Child = $bar; Background = (Get-Brush '#070504'); BorderBrush = (Get-Brush '#2e2416'); BorderThickness = '1'; Margin = '0,4,0,0' }
    [Windows.Controls.Grid]::SetColumnSpan($back, 5); Add-Cell $g $back 1 1
    [void]$top.Children.Add($g)
  }
  if ($takes -and $null -eq $lost) { $note = New-Text "Too few skeletons for Pain Offering, it takes $takes." '#e8c46a' 11; $note.Margin = '0,8,0,0'; [void]$top.Children.Add($note) }
  [void]$ui.Body.Children.Add((New-Box $top))
  if ($script:spiritFold) { [void]$ui.Body.Children.Add($script:spiritFold) }
  # suggestions for your Spirit
  $types = @($rows | Where-Object { $_.skeleton -and $_.cost -gt 0 })
  if (-not $types.Count) { return }
  $free = $spirit - $used
  $rest = 0; $restWith = 0
  foreach ($r in @($mine | Where-Object { -not $_.skeleton })) { $rest += $r.without * $r.n; $restWith += $r.with * $r.n }
  $box = New-Object Windows.Controls.StackPanel
  $box.ToolTip = "$free of $spirit Spirit goes to skeletons. The gas arrow and Warriors dying are not counted."
  $guideFirst = @($types | Sort-Object { $_.name -ne 'Skeletal Sniper' })
  $sniper = $guideFirst[0]
  $options = @(, @('Highest DPS', @(Get-Mix $types $free)))
  if ($types.Count -gt 1 -and $sniper.name -eq 'Skeletal Sniper') {
    $n = [Math]::Floor($free / $sniper.cost); $other = $guideFirst[1]; $m = [Math]::Floor(($free - $n * $sniper.cost) / $other.cost)
    $mix = @(); if ($n) { $mix += [pscustomobject]@{ type = $sniper; n = [int]$n } }; if ($m) { $mix += [pscustomobject]@{ type = $other; n = [int]$m } }
    $options += , @('Per the guide, Snipers first', $mix)
  }
  [Array]::Reverse($options)
  foreach ($o in $options) {
    $names = @($o[1] | ForEach-Object { "$($_.n) $($_.type.name)" }) -join ' + '
    if (-not $names) { $names = 'none fit' }
    $a = $rest; $b = $restWith; foreach ($x in $o[1]) { $a += $x.n * $x.type.without; $b += $x.n * $x.type.with }
    $gone = Get-Lost @($o[1] | ForEach-Object { [pscustomobject]@{ n = $_.n; with = $_.type.with } }) $takes
    if ($takes -and $null -eq $gone) { $b = $a } elseif ($takes) { $b -= $gone }
    $label = $o[0]
    $t = New-Text ("{0}  {1}  {2:N0} DPS" -f $label, [char]0x25C6, $b) '#a09684' 11; $t.Margin = '0,8,0,0'; [void]$box.Children.Add($t)
    [void]$box.Children.Add((New-Text $names '#ffffff' 14 -Bold))
  }
  [void]$ui.Body.Children.Add((New-Fold 'Skeleton suggestions' (New-Box $box '#27210f' '#d8b26a')))
}
function Get-Character {
  $info = @{}
  foreach ($line in ((Invoke-Engine 'Character') -split "`n")) {
    $f = $line -split "`t"
    if (-not $info.ContainsKey($f[1])) { $info[$f[1]] = @() }
    $info[$f[1]] += , @($f[2], $f[3])
  }
  $info
}
function New-Resistances($res) {
  New-TileRow @($res | ForEach-Object {
    $v = $_[1] -split '\|'
    $left = 75 - [int]$v[0]
    $sub = if ($_[0] -eq 'Chaos') { '' } elseif ($left -gt 0) { "$left to go" } else { 'capped' }
    # the shortfall is coloured on the orb itself: red when far from the cap, amber halfway, yellow close
    $subColor = if ($_[0] -eq 'Chaos' -or $left -le 0) { '#8d8069' } elseif ([int]$v[0] -lt 30) { '#ff8a7a' } elseif ([int]$v[0] -lt 60) { '#f0b060' } else { '#e8e0a0' }
    New-Orb $_[0] ([int]$v[0]) $sub $subColor
  })
}
function Show-Character {
  Set-Tab 'char'
  $ui.Body.Children.Clear()
  $info = Get-Character
  $colors = @{ Strength = '#e8766b'; Dexterity = '#9fd89f'; Intelligence = '#8fb8f0'; Life = '#e8766b'; 'Energy Shield' = '#8fd0e8'; Mana = '#80a0f0'; Spirit = '#d8b26a'; Armour = '#c9c0ad'; Evasion = '#9fd89f'; Block = '#c9c0ad'; Fire = '#f09060'; Cold = '#80b0f0'; Lightning = '#e8d860'; Chaos = '#c090e0' }
  Add-Head 'RESISTANCES'
  [void]$ui.Body.Children.Add((New-Resistances $info.res))
  $sbox = New-Object Windows.Controls.StackPanel
  foreach ($group in 'pool', 'def', 'attr') {
    [void]$sbox.Children.Add((New-TileRow @($info[$group] | ForEach-Object { New-Tile $_[0] $_[1] $colors[$_[0]] })))
  }
  $stack = New-Object Windows.Controls.StackPanel
  $n = 0
  foreach ($r in $info.more) {
    $g = New-Grid '*', '80'
    Add-Cell $g (New-Text $r[0] '#c9c0ad' 13) 0
    $v = New-Text $r[1] '#ffffff' 13 -Bold; $v.TextAlignment = 'Right'; Add-Cell $g $v 1
    [void]$stack.Children.Add((New-Object Windows.Controls.Border -Property @{ Child = $g; Background = (Get-Brush $(if ($n++ % 2) { '#00000000' } else { '#22d9bd80' })); CornerRadius = '4'; Padding = '8,5' }))
  }
  if ($n) { [void]$sbox.Children.Add((New-Fold 'MORE STATS' $stack)) }
  $sf = New-Fold "STATS  level $($info.top[0][1])" $sbox; $sf.IsExpanded = $true
  [void]$ui.Body.Children.Add($sf)
  Add-Dps
  if (-not $script:isMinion) { Add-SkillDamage $info.skill $info.detail }
  Add-History
}

# one row per skill, click it for the breakdown; value is "damage per hit|DPS"
function Add-SkillDamage($skills, $detail) {
  if (-not $skills) { return }
  $box = New-Object Windows.Controls.StackPanel
  foreach ($r in $skills) {
    $dps = [int]($r[1] -split '\|')[1]
    $body = New-Object Windows.Controls.StackPanel; $body.Margin = '8,2,0,6'
    foreach ($d in @($detail | Where-Object { $_[0] -ceq $r[0] })) {
      $part = $d[1].StartsWith('# ')
      $line = New-Text ($d[1] -replace '^# ', '') $(if ($part) { '#c9a862' } else { '#c9c0ad' }) 12 -Bold:$part
      $line.TextWrapping = 'Wrap'; [void]$body.Children.Add($line)
    }
    $head = New-Text ('{0}:  {1:N0} DPS' -f $r[0], $dps) '#f0e2c0' 13 -Bold; $head.TextWrapping = 'Wrap'
    [void]$box.Children.Add((New-Object Windows.Controls.Expander -Property @{ Header = $head; Content = $body; Margin = '0,4,0,0' }))
  }
  $hint = New-Text 'Click a skill to see what it does.' '#a09684' 11; [void]$box.Children.Insert(0, $hint)
  $fold = New-Fold 'DAMAGE PER SKILL' (New-Box $box); $fold.IsExpanded = $true
  [void]$ui.Body.Children.Add($fold)
}
function Get-PictureDir($step) {
  Join-Path $PSScriptRoot "bilder\$($script:guideName)\$step"
}
# ---------------- next passives: the guide's order and what PoB computes, together ----------------
function Update-Passives($box) {
  $box.Children.Clear()
  $rows = @(([Lua]::Call('NextPassives', "$($script:files[(Get-Step)])")) -split "`n" | Where-Object { $_.StartsWith('PASSIVE') })
  $waiting = $false
  $look = @{ 'both' = @('Guide + computed', '#7fc97f'); 'guide' = @('Guide', '#d8b26a'); 'calc' = @('Computed', '#8fb4e8') }
  $order = @{ 'both' = 0; 'guide' = 1; 'calc' = 2 }
  $items = @()
  foreach ($line in $rows) {
    $f = $line -split "`t"
    if ($f[1] -eq 'wait') { $waiting = $true; continue }
    $items += , @($f[1], $f[2], $f[3], $f[4], $items.Count)
  }
  foreach ($it in @($items | Sort-Object @{ Expression = { $order[$_[0]] } }, @{ Expression = { $_[4] } } | Select-Object -First 3)) {
    $style = $look[$it[0]]
    $g = New-Grid '104', '*'; $g.Margin = '0,3,0,0'
    Add-Cell $g (New-Text $style[0] $style[1] 11 -Bold) 0
    $col = New-Object Windows.Controls.StackPanel
    $cost = if ($it[2] -eq '?') { 'unknown path' } elseif ($it[2] -eq '1') { '1 point' } else { "$($it[2]) points" }
    [void]$col.Children.Add((New-Text "$($it[1])   ($cost)" '#ffffff' 13 -Bold))
    if ($it[3]) { [void]$col.Children.Add((New-Text $it[3] '#a09684' 11)) }
    Add-Cell $g $col 1
    [void]$box.Children.Add($g)
  }
  if ($waiting) { $w = New-Text 'Computing the best according to Path of Building...' '#a09684' 11; $w.Margin = '0,4,0,0'; [void]$box.Children.Add($w) }
  elseif (-not $items.Count) { [void]$box.Children.Add((New-Text 'No passives to suggest right now.' '#c9c0ad' 12)) }
}
function Add-Passives {
  if (-not $script:loaded) { return }
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Head 'NEXT PASSIVES' 'Click these on your passive tree'))
  $box = New-Object Windows.Controls.StackPanel
  $script:passBox = $box
  Update-Passives $box
  [void]$stack.Children.Add($box)
  [void]$ui.Body.Children.Add((New-Box $stack))
}
function Show-Gear {
  Set-Tab 'gear'
  $step = if ($script:browse) { $script:browse } else { Get-Step }
  # the guide's lists can change at a new level
  if ($script:guideName) { Import-Guide $script:guideName }
  $ui.Body.Children.Clear()
  Add-NextUp (Get-Step)
  if (-not $guide.Count) { return }
  $lookFor = New-Object Windows.Controls.StackPanel
  foreach ($slot in $guide[$step].Keys) {
    $g = $guide[$step][$slot]
    $stack = New-Object Windows.Controls.StackPanel
    $stack.Margin = '18,2,0,6'
    $i = 0
    foreach ($stat in $g.stats) {
      $i++
      $must = $stat.StartsWith('* ')
      $text = $stat -replace '^\* ', ''
      [void]$stack.Children.Add((New-Text "$i.  $text$(if ($must) { '   (required)' })" $(if ($must) { '#ffffff' } else { '#c9c0ad' }) 13))
    }
    $header = $slotNames[$slot] + $(if ($g.base) { "   $([char]0x25C6)   $($g.base)" })
    [void]$lookFor.Children.Add((New-Fold $header $stack))
  }
  $fold = New-Fold "What to look for  ($step)" $lookFor; $fold.IsExpanded = $true
  [void]$ui.Body.Children.Add($fold)
}
function Show-Plan {
  Set-Tab 'guide'
  $step = if ($script:browse) { $script:browse } else { Get-Step }
  if ($script:guideName) { Import-Guide $script:guideName }
  $ui.Body.Children.Clear()
  Add-Passives
  Add-GuideCheck $step
  Add-ComingUp
  if (-not $guide.Count) { return }
  # pick a step, like the tabs on Maxroll
  $wrap = New-Object Windows.Controls.WrapPanel
  foreach ($k in $guide.Keys) {
    $b = New-Object Windows.Controls.Button -Property @{ Content = $k; Tag = $k; FontSize = 11; Padding = '8,4'; Margin = '0,0,4,4' }
    if ($k -eq $step) { $b.Background = $theme.Red }
    $b.Add_Click({ $script:browse = [string]$this.Tag; Show-Plan })
    [void]$wrap.Children.Add($b)
  }
  [void]$ui.Body.Children.Add((New-Fold "Guide step: $step" $wrap))
  $pics = New-Object Windows.Controls.StackPanel

  $dir = Get-PictureDir $step
  foreach ($file in @(Get-ChildItem $dir -Filter *.png -ErrorAction SilentlyContinue | Sort-Object Name)) {
    # loaded into memory so the file is not locked
    $bmp = New-Object Windows.Media.Imaging.BitmapImage
    $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.CreateOptions = 'IgnoreImageCache'; $bmp.UriSource = [Uri]$file.FullName; $bmp.EndInit()
    $img = New-Object Windows.Controls.Image -Property @{ Source = $bmp; Stretch = 'Uniform'; Margin = '0,4,0,2' }
    [void]$pics.Children.Add($img)
    $del = New-Object Windows.Controls.Button -Property @{ Content = 'Remove the picture'; Tag = $file.FullName; FontSize = 11; Padding = '6,2'; HorizontalAlignment = 'Right'; Margin = '0,0,0,8' }
    $del.Add_Click({ Remove-Item -LiteralPath ([string]$this.Tag) -Confirm:$false; Show-Plan })
    [void]$pics.Children.Add($del)
  }
  $add = New-Object Windows.Controls.Button -Property @{ Content = 'Save picture from clipboard'; ToolTip = 'Take a screen clip with Win+Shift+S and click here'; HorizontalAlignment = 'Left'; Margin = '0,4,0,10' }
  $add.Add_Click({
    if (-not [Windows.Clipboard]::ContainsImage()) { $this.Content = 'No picture on the clipboard. Press Win+Shift+S first.'; return }
    $shown = if ($script:browse) { $script:browse } else { Get-Step }
    $target = Get-PictureDir $shown
    [void](New-Item -ItemType Directory -Force $target)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create([Windows.Clipboard]::GetImage()))
    $fs = [IO.File]::Create((Join-Path $target "$(Get-Date -Format 'yyyyMMdd-HHmmss').png")); $enc.Save($fs); $fs.Close()
    Show-Plan
  })
  [void]$pics.Children.Add($add)
  [void]$ui.Body.Children.Add((New-Object Windows.Controls.Expander -Property @{ Header = 'PICTURE FROM MAXROLL'; Content = $pics; Foreground = (Get-Brush '#a09684'); Margin = '0,4,0,0' }))
}

# the last step whose level you have reached; after ascendancy never the very first
function Get-Step {
  if ($ui.Step.SelectedIndex -gt 0) { return [string]$ui.Step.SelectedItem }
  if (-not $script:mins.Count) { return 'No guide' }
  $i = 0
  for ($k = 0; $k -lt $script:mins.Count; $k++) { if ($script:level -ge $script:mins[$k][1]) { $i = $k } }
  if ($script:ascended -and $i -eq 0 -and $script:mins.Count -gt 1) { $i = 1 }
  $script:mins[$i][0]
}
# for the engine: without a minion guide everything is judged as ordinary gear
function Get-EngineStep { if ($script:minion) { Get-Step } else { 'Campaign Crossbow' } }
function Get-Tip($slot) {
  $key = switch -regex ($slot) { '^Weapon 1' { 'Weapon' } '^Weapon 2' { 'Offhand' } '^Ring' { 'Ring' } default { $slot } }
  $slots = $guide[[string](Get-Step)]
  $g = if ($slots) { $slots[$key] }
  if ($g) { (@($g.stats | Select-Object -First 2) -replace '^\* ', '') -join ', ' }
}
function Update-Guide { if ($script:view -eq 'gear') { Show-Gear } elseif ($script:view -eq 'guide') { Show-Plan } }
$script:level = 1
# ---------------- checklist: itemets mods mot guidens lista ----------------
# numbers, ranges and markers are removed, so the item's lines and the guide's can be compared
function ConvertTo-ModKey($line) {
  $t = $line -replace '\s*\((implicit|rune|enchant|fractured|desecrated|crafted|local|augmented)\)', ''
  $t = $t -replace '\(-?[\d.]+\s*-\s*-?[\d.]+\)', '' -replace '[+-]?\d+(\.\d+)?', '#'
  ($t -replace '\s+', ' ').Trim()
}
function Test-GuideStat($raw, $mods) {
  $any = { param($pattern) [bool]($mods -match $pattern) }
  switch -regex ($raw) {
    'Pseudo .*total Elemental Resistance|Pseudo .*all Elemental Resistances' { return (& $any '^#% to (Fire|Cold|Lightning|all Elemental|(Fire|Cold|Lightning) and \w+) Resistances?$') }
    'Pseudo .*total Resistance' { return (& $any '^#% to .*Resistances?$') }
    'Pseudo .*total maximum Life' { return (& $any '^# to maximum Life$') }
    'Pseudo .*total to Intelligence' { return (& $any '^# to (.*Intelligence|all Attributes)') }
    'Pseudo .*total Attributes' { return (& $any '^# to (all Attributes|(Strength|Dexterity|Intelligence)( and \w+)?)$') }
    'Pseudo .*maximum Energy Shield|local_energy_shield_\+%' { return (& $any '^#% increased (.* )?(maximum )?Energy Shield$') }
    'local_energy_shield \(local\)' { return (& $any '^# to maximum Energy Shield$') }
  }
  $want = ConvertTo-ModKey $raw
  [bool]($mods | Where-Object { $_ -eq $want })
}
function New-CheckBoxList($item) {
  if ($item -notmatch '(?m)^Item Class:\s*(.+?)\s*$') { return $null }
  $class = $Matches[1]
  $slot = switch -regex ($class) {
    '^Helmets' { 'Helmet' } '^Body Armours' { 'Body Armour' } '^Gloves' { 'Gloves' } '^Boots' { 'Boots' }
    '^Amulets' { 'Amulet' } '^Rings' { 'Ring' } '^Belts' { 'Belt' } '^(Shields|Bucklers|Foci|Quivers)' { 'Offhand' }
    'Sceptres|Crossbows|Wands|Bows|Spears|Staves|Quarterstaves|Maces|Talismans|Swords|Axes|Flails|Claws|Daggers' { 'Weapon' }
  }
  $step = [string](Get-Step)
  if (-not $slot -or -not $guide[$step] -or -not $guide[$step][$slot]) { return $null }
  $g = $guide[$step][$slot]
  if (-not $g.stats.Count) { return $null }
  $mods = @($item -split "`r?`n" | ForEach-Object { ConvertTo-ModKey $_ })
  $hits = @(); for ($i = 0; $i -lt $g.stats.Count; $i++) { $hits += [bool](Test-GuideStat $g.raw[$i] $mods) }
  $stack = New-Object Windows.Controls.StackPanel
  $count = @($hits | Where-Object { $_ }).Count
  [void]$stack.Children.Add((New-Text "GUIDE: $count of $($g.stats.Count) stats" '#d8b26a' 15 -Bold))
  # the right kind of weapon or offhand
  foreach ($kind in 'Sceptre', 'Crossbow', 'Shield', 'Buckler', 'Focus') {
    if ($slot -in 'Weapon', 'Offhand' -and $g.base -match $kind) {
      $ok = $class -match $(if ($kind -eq 'Focus') { 'Foci' } else { $kind })
      [void]$stack.Children.Add((New-Text $(if ($ok) { "$([char]0x2713)  Right type ($kind)" } else { "$([char]0x2717)  Wrong type, the guide wants $kind" }) $(if ($ok) { '#7fc97f' } else { '#e8766b' }) 13 -Bold))
    }
  }
  if ($g.base -match '\(unique\)') { [void]$stack.Children.Add((New-Text "The guide wants $($g.base)" '#e8c46a' 12)) }
  for ($i = 0; $i -lt $g.stats.Count; $i++) {
    $must = $g.stats[$i].StartsWith('* ')
    $mark = if ($hits[$i]) { [string][char]0x2713 } else { [string][char]0x2717 }
    $color = if ($hits[$i]) { '#7fc97f' } elseif ($must) { '#e8766b' } else { '#a09684' }
    $row = New-Grid '22', '*'; $row.Margin = '0,3,0,0'
    Add-Cell $row (New-Text $mark $color 13 -Bold) 0
    Add-Cell $row (New-Text "$($i + 1).  $($g.stats[$i] -replace '^\* ', '')$(if ($must) { '   (required)' })" $color 13) 1
    [void]$stack.Children.Add($row)
  }
  New-Box $stack
}

# with two slots to choose from (rings): which one the item is better in, from the engine's verdict lines
function Get-BestSlot($text) {
  $rank = @{ take = 3; mixed = 2; same = 1; keep = 0 }; $slots = @(); $cur = $null
  foreach ($line in ($text -split "`n")) {
    $f = $line -split "`t"
    if ($f[0] -eq 'SLOT') { $cur = @{ slot = $f[1]; worn = $f[2] }; $slots += , $cur }
    elseif ($f[0] -eq 'VERDICT' -and $cur) { $cur.v = $f[1]; $cur.score = [double]$f[2] + [double]$f[3] }
  }
  if ($slots.Count -lt 2) { return }
  $best = $slots | Sort-Object { $rank[$_.v] * 1000 + $_.score } -Descending | Select-Object -First 1
  if ($best.v -eq 'take') { "Best swap: $($best.slot), in place of $($best.worn)." }
  elseif ($best.v -eq 'mixed') { "Closest to worth it: $($best.slot), in place of $($best.worn). It has a cost, so check the table." }
  else { 'Neither slot is clearly better with this item.' }
}
function Show-Result($text) {
  Set-Tab 'item'
  $ui.Body.Children.Clear()
  $dps = @(); $stats = @()
  $flush = {
    if ($stats.Count) { [void]$ui.Body.Children.Add((New-Table 'WHAT CHANGES' $stats)) }
    # only skills that actually change
    $changed = @($dps | Where-Object { [Math]::Abs($_[4]) -ge 0.05 })
    if ($changed.Count) { [void]$ui.Body.Children.Add((New-Table 'DAMAGE PER SKILL' $changed)) }
  }
  foreach ($line in ($text -split "`n")) {
    $f = $line -split "`t"
    switch ($f[0]) {
      'NEW' { $n = New-Text $f[1] '#e8e0d0' 17 -Bold; $n.Margin = '0,0,0,8'; [void]$ui.Body.Children.Add($n)
        $list = New-CheckBoxList $script:item
        if ($list) { [void]$ui.Body.Children.Add($list) }
        $pick = Get-BestSlot $text
        if ($pick) { [void]$ui.Body.Children.Add((New-Box (New-Text $pick '#e8e0d0' 13 -Bold) '#27210f' '#d8b26a')) }
        $url = Get-PriceUrl $script:item
        if ($url) {
          $b = New-Object Windows.Controls.Button -Property @{ Content = 'Check the price on trade'; Tag = $url; FontSize = 11; Padding = '8,3'; HorizontalAlignment = 'Left'; Margin = '0,0,0,8'; ToolTip = 'Searches for similar items on pathofexile.com' }
          $b.Add_Click({ Start-Process ([string]$this.Tag) })
          [void]$ui.Body.Children.Add($b)
        }
      }
      'WARN' { $w = New-Box (New-Text $f[1] '#f0b4ad' 13) '#2a1815' '#7a3a33'; $w.Margin = '0,6,0,10'; [void]$ui.Body.Children.Add($w) }
      'SLOT' {
        . $flush; $dps = @(); $stats = @()
        [void]$ui.Body.Children.Add((New-Text "$($f[1]): compared with $($f[2])" '#a09684' 12))
      }
      'SAME' { [void]$ui.Body.Children.Add((New-Box (New-Text "You are already wearing $($f[1])." '#c9c0ad' 14)))
        $list = New-CheckBoxList $script:item
        if ($list) { [void]$ui.Body.Children.Add($list) }
      }
      'FUTURE' {
        $look = @{ good = @('GOOD FOR MINIONS', '#c896ff', '#1f1730'); ok = @('OK FOR MINIONS', '#e8c46a', '#27210f'); bad = @('NOT FOR MINIONS', '#e8766b', '#281816') }[$f[1]]
        $stack = New-Object Windows.Controls.StackPanel
        [void]$stack.Children.Add((New-Text $look[0] $look[1] 22 -Bold))
        foreach ($m in ($f[2] -split ' \| ')) { [void]$stack.Children.Add((New-Text $m '#c9c0ad' 13)) }
        [void]$ui.Body.Children.Add((New-Box $stack $look[2] $look[1]))
      }
      'TAG' {
        $c = if ($f[1] -eq 'good') { @('#a8e0a8', '#17241a', '#3d6b43') } else { @('#f0b4ad', '#2a1815', '#7a3a33') }
        [void]$ui.Body.Children.Add((New-Box (New-Text $f[2] $c[0] 13 -Bold) $c[1] $c[2]))
      }
      'VERDICT' {
        $look = @{ take = @('TAKE THE NEW ONE', '#7fc97f', '#17241a'); keep = @('KEEP THE OLD ONE', '#e8766b', '#281816'); same = @('ALMOST EQUAL', '#c9c0ad', '#1d1a16'); mixed = @('MIXED, you choose', '#e8c46a', '#27210f') }[$f[1]]
        $stack = New-Object Windows.Controls.StackPanel
        $h = New-Text $look[0] $look[1] 24 -Bold; $h.TextAlignment = 'Center'; [void]$stack.Children.Add($h)
        $g = New-Grid '*', '*', '*'; $g.Margin = '0,6,0,0'
        $i = 0
        foreach ($pair in @(@('Damage', [double]$f[2]), @('Survivability', [double]$f[3]), @('Movement speed', [double]$f[4]))) {
          $col = New-Object Windows.Controls.StackPanel
          $v = New-Text (Format-Signed ([Math]::Round($pair[1])) ' %') (Get-Tone $pair[1]) 28 -Bold; $v.TextAlignment = 'Center'
          $l = New-Text $pair[0] '#a09684' 12; $l.TextAlignment = 'Center'
          [void]$col.Children.Add($v); [void]$col.Children.Add($l)
          Add-Cell $g $col $i; $i++
        }
        [void]$stack.Children.Add($g)
        $box = New-Box $stack $look[2] $look[1]; $box.Margin = '0,4,0,10'; [void]$ui.Body.Children.Add($box)
      }
      'DPS' { $dps += , @($f[1], $f[2], $f[3], (Format-Signed ([Math]::Round([double]$f[4])) ' %'), [double]$f[4]) }
      'STAT' {
        $isPct = $f[1] -match 'res$|Movement|chans|reduktion'
        $u = if ($isPct) { ' %' } else { '' }
        $rel = ''
        if (-not $isPct -and $f[1] -notmatch 'Armour|Evasion' -and [double]$f[2] -ne 0) { $rel = Format-Signed ([Math]::Round([double]$f[4] / [Math]::Abs([double]$f[2]) * 100)) ' %' }
        $stats += , @(($f[1] -replace ' %$', ''), "$($f[2])$u", "$($f[3])$u", (Format-Signed ([double]$f[4]) $u), [double]$f[4], $rel)
      }
    }
  }
  . $flush
}
# summarizes the comparison in one word; the best slot counts
function Get-Quick($text) {
  $best = $null; $warns = @(); $minion = $false; $cur = $null; $name = ''
  $rank = @{ take = 3; mixed = 2; same = 1; keep = 0 }
  foreach ($line in ($text -split "`n")) {
    $f = $line -split "`t"
    switch ($f[0]) {
      'NEW' { $name = $f[1] }
      'SAME' { return @{ word = 'ALREADY WORN'; color = '#c9c0ad'; name = $f[1]; info = ''; loud = $false } }
      'WARN' { $warns += $f[1] }
      'FUTURE' {
        $look = @{ good = @('KEEP (minions)', '#c896ff'); ok = @('MAYBE (minions)', '#e8c46a'); bad = @('JUNK', '#e8766b') }[$f[1]]
        return @{ word = $look[0]; color = $look[1]; name = $name; info = ($f[2] -replace ' \| ', "`n"); loud = ($f[1] -eq 'good') }
      }
      'SLOT' { $cur = @{ slot = $f[1]; why = ''; spirit = 0 } }
      'STAT' { if ($cur -and $f[1] -eq 'Spirit') { $cur.spirit = [double]$f[4] } }
      'VERDICT' {
        $cur.v = $f[1]; $cur.dmg = [double]$f[2]; $cur.ehp = [double]$f[3]; $cur.move = [double]$f[4]
        if (-not $best -or $rank[$cur.v] -gt $rank[$best.v]) { $best = $cur }
      }
      'FUTURE' {
        $look = @{ good = @('GOOD FOR MINIONS', '#c896ff', '#1f1730'); ok = @('OK FOR MINIONS', '#e8c46a', '#27210f'); bad = @('NOT FOR MINIONS', '#e8766b', '#281816') }[$f[1]]
        $stack = New-Object Windows.Controls.StackPanel
        [void]$stack.Children.Add((New-Text $look[0] $look[1] 22 -Bold))
        foreach ($m in ($f[2] -split ' \| ')) { [void]$stack.Children.Add((New-Text $m '#c9c0ad' 13)) }
        [void]$ui.Body.Children.Add((New-Box $stack $look[2] $look[1]))
      }
      'TAG' { if ($f[1] -eq 'good' -and $f[2] -match '^\+\d+ minion') { $minion = $true } elseif ($cur) { $cur.why = $f[2] } }
    }
  }
  if ($warns -like 'Unidentified*') { return @{ word = 'IDENTIFY FIRST'; color = '#c9c0ad'; name = $name; info = ''; loud = $false } }
  if (-not $best) { return @{ word = 'UNKNOWN'; color = '#c9c0ad'; name = $name; info = "$($warns | Select-Object -First 1)"; loud = $false } }
  $map = @{ take = @('INTERESTING', '#7fc97f'); mixed = @('MAYBE', '#e8c46a'); same = @('NO DIFFERENCE', '#c9c0ad'); keep = @('JUNK', '#e8766b') }
  $word = $map[$best.v][0]; $color = $map[$best.v][1]; $loud = $best.v -eq 'take'
  $info = "$($best.slot): damage $(Format-Signed ([Math]::Round($best.dmg)) ' %'), survivability $(Format-Signed ([Math]::Round($best.ehp)) ' %')"
  if ([Math]::Abs($best.move) -ge 1) { $info += ", speed $(Format-Signed ([Math]::Round($best.move)) ' %')" }
  if ($best.why) { $info += "`n$($best.why)" }
  $blocked = $warns | Where-Object { $_ -like 'Cannot equip*' } | Select-Object -First 1
  $early = $warns | Where-Object { $_ -like 'Requires level*' } | Select-Object -First 1
  $breaks = $warns | Where-Object { $_ -like 'Equipping it*' } | Select-Object -First 1
  if ($breaks -and $best.v -eq 'keep') { return @{ word = 'BREAKS REQUIREMENTS'; color = '#e8766b'; name = $name; info = $breaks; loud = $false } }
  if ($blocked) { $word = 'CANNOT EQUIP'; $color = '#e8766b'; $loud = $false; $info = $blocked }
  elseif ($early -and $best.v -ne 'keep') { $word = 'KEEP'; $color = '#8fd0e8'; $info = "$early`n$info" }
  if ($minion -and $best.v -ne 'take') { $word = 'KEEP'; $color = '#8fd0e8'; $loud = $true; $info = "Has + minion skill levels`n$info" }
  @{ word = $word; color = $color; name = $name; info = $info; loud = $loud; best = $best; blocked = $blocked; early = $early; breaks = $breaks }
}

function New-ToastBox($q) {
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Text $q.word $q.color 22 -Bold))
  [void]$stack.Children.Add((New-Text $q.name '#ffffff' 12 -Bold))
  if ($q.info) { [void]$stack.Children.Add((New-Text $q.info '#c9c0ad' 12)) }
  $b = New-Box $stack '#15120e' $q.color
  $b.BorderThickness = '2'; $b.Margin = '0'; $b.MaxWidth = 340
  $b
}

# a small box at the mouse that does not take focus from the game and disappears by itself
$script:toast = $null
function Show-Toast($text) {
  if ($script:toast) { $script:toast.Close(); $script:toast = $null }
  $q = Get-Quick $text
  $t = New-Object Windows.Window -Property @{ WindowStyle = 'None'; AllowsTransparency = $true; Background = [Windows.Media.Brushes]::Transparent; ShowActivated = $false; ShowInTaskbar = $false; Topmost = $true; SizeToContent = 'WidthAndHeight'; ResizeMode = 'NoResize'; IsHitTestVisible = $false; Focusable = $false; Content = (New-ToastBox $q); Left = -3000; Top = -3000 }
  $t.Show(); $t.UpdateLayout()
  $mouse = [System.Windows.Forms.Cursor]::Position
  $screen = [System.Windows.Forms.Screen]::FromPoint($mouse).Bounds
  $scale = [Windows.PresentationSource]::FromVisual($t).CompositionTarget.TransformFromDevice.M11
  # the screen where the mouse is, that is, the game's
  $x0 = $screen.Left * $scale; $x1 = $screen.Right * $scale; $top = $screen.Top * $scale
  switch ($ui.ToastPos.SelectedIndex) {
    1 { $t.Left = $x0 + 12; $t.Top = $top + 90 }
    2 { $t.Left = $x1 - $t.ActualWidth - 12; $t.Top = $top + 90 }
    3 {
      $left = $mouse.X * $scale + 24
      if ($left + $t.ActualWidth -gt $x1) { $left = $mouse.X * $scale - $t.ActualWidth - 24 }
      $t.Left = $left
      $t.Top = [Math]::Max($top, [Math]::Min($mouse.Y * $scale - 20, $screen.Bottom * $scale - $t.ActualHeight - 8))
    }
    default { $t.Left = ($x0 + $x1 - $t.ActualWidth) / 2; $t.Top = $top + 8 }
  }
  $script:toast = $t
  $close = New-Object Windows.Threading.DispatcherTimer
  $close.Interval = [TimeSpan]::FromSeconds(5)
  $close.Tag = $t
  $close.Add_Tick({ $this.Stop(); $this.Tag.Close() })
  $close.Start()
}

function Show-Message($msg) {
  $ui.Body.Children.Clear()
  [void]$ui.Body.Children.Add((New-Box (New-Text $msg '#c9c0ad' 14)))
}
function Write-Log($m) { try { Add-Content -Path (Join-Path $PSScriptRoot 'gearvag.log') -Value "$(Get-Date -Format 'HH:mm:ss') $m" -Encoding utf8 } catch {} }
$help = "Hover over an item in the game and press Ctrl+C.`n`nJust changed gear? Change area in the game so pathofexile.com picks up the change. Then it syncs by itself."

function Update-Character([switch]$Force) {
  $f = Get-NewestBuild
  if (-not $f) { $ui.Title.Text = 'No saved character'; $ui.SyncInfo.Text = 'Import and save in PoB2 first.'; return $false }
  $penalty = -10 * $ui.Act.SelectedIndex
  $quests = Get-QuestText
  $key = "$($f.FullName)`n$penalty`n$quests`n$($script:logLevel)"
  $stamp = "$key|$($f.LastWriteTimeUtc.Ticks)"
  if (-not $Force -and $stamp -eq $script:loaded) { return $false }
  $c = [Lua]::Call('Load', $key) -split "`t"
  $script:loaded = $stamp
  $script:isMinion = ([Lua]::Call('IsMinionBuild', '') -eq 'YES')
  Apply-FullDps
  Clear-Cache
  $script:level = [int]$c[1]; Update-Guide
  $ui.SyncInfo.ToolTip = 'New gear can take until you change area in the game.'
  $ui.Title.Text = if ($script:charName) { $script:charName } else { $f.BaseName }; $ui.Title.ToolTip = $f.BaseName
  $ui.Sub.Text = "level $($c[1])" + $(if ($script:guideName) { "  $([char]0x25C6)  guide $($script:guideName)" })
  $ui.SyncInfo.Text = "Saved in PoB2 $($f.LastWriteTime.ToString('d/M HH:mm'))  ·  synced $((Get-Date).ToString('HH:mm:ss'))"
  if (-not $script:syncing) { $script:liveAt = Get-Date; Update-Live }
  $ui.Chips.Children.Clear()
  $low = @(@(@('Fire', [int][double]$c[5]), @('Cold', [int][double]$c[6]), @('Lightning', [int][double]$c[7])) | Where-Object { $_[1] -lt 75 } | Sort-Object { $_[1] })
  foreach ($r in $low) {
    # red when far from the cap, orange when halfway, yellow when close
    $tone = if ($r[1] -lt 30) { @('#f0b4ad', '#2a1815', '#7a3a33') } elseif ($r[1] -lt 60) { @('#f0c890', '#2a2013', '#8a6a33') } else { @('#e8e0a0', '#262412', '#6a6a33') }
    $b = New-Box (New-Text "$($r[0]) $($r[1]) %" $tone[0] 12 -Bold) $tone[1] $tone[2]; $b.Padding = '8,3'; $b.Margin = '0,0,6,4'; [void]$ui.Chips.Children.Add($b)
  }
  if (-not $low.Count) { [void]$ui.Chips.Children.Add((New-Text 'Resistances capped' '#7fc97f' 12)) }
  $worst = @(@(@('Fire', [int][double]$c[5]), @('Cold', [int][double]$c[6]), @('Lightning', [int][double]$c[7])) | Sort-Object { $_[1] })[0]
  Save-Value 'status.txt' "$([int]$c[1])|$($worst[0])|$($worst[1])"
  return $true
}
# red line only when sync does not work
function Set-Alert($msg) {
  $ui.AlertText.Text = $msg
  $ui.Alert.Visibility = $(if ($msg) { 'Visible' } else { 'Collapsed' })
}
function Update-View([switch]$Force) {
  try {
    $changed = Update-Character -Force:$Force
    if ($changed) { if ($script:view -eq 'char') { Show-Character } elseif ($script:view -in 'gear', 'guide') { Update-Guide } elseif ($script:item) { Show-Result (Invoke-Engine 'Compare' $script:item) } elseif ($script:profile) { Show-Home } }
  } catch { Show-Message "Something went wrong:`n$($_.Exception.Message)" }
}

# When the saved login has expired, renew it here (like PoB does) instead of sending you to PoB. Not while PoB is open, because PoB
# would write its old login back when it closes. Tries at most every 10 minutes.
$script:loginTry = [datetime]::MinValue
function Update-Login {
  if ((Get-Date) -lt $script:loginTry) { return $false }
  $script:loginTry = (Get-Date).AddMinutes(10)
  if (Get-Process 'Path of Building*' -ErrorAction SilentlyContinue) { Write-Log 'login: PoB is open, not renewing'; return $false }
  try { $r = [Lua]::Call('Refresh', (Get-SettingsFile)); Write-Log 'login renewed'; return ($r -eq 'ok') }
  catch { Write-Log "login: $($_.Exception.GetBaseException().Message)"; return $false }
}
function Invoke-WithLogin([scriptblock]$act) {
  try { & $act }
  catch { if ($_.Exception.GetBaseException().Message -match 'login has expired' -and (Update-Login)) { & $act } else { throw } }
}
function Sync-Character { Invoke-WithLogin { Sync-Core } }
function Sync-Core {
  $path = if ($script:buildPath) { $script:buildPath } else { (Get-NewestBuild).FullName }
  if (-not $path) { throw 'Create a profile under Settings.' }
  $r = [Lua]::Call('Sync', "$(Get-SettingsFile)`n$path`n$(-10 * $ui.Act.SelectedIndex)`n$($script:charName)") -split "`t"
  $script:charName = $r[1]; $script:changed = $r[3] -eq '1'
  if ($script:changed) { Clear-Cache }
  Save-Value 'namn.txt' $r[1]
  if ($r.Count -gt 4 -and $r[4]) { Save-Value 'liga.txt' $r[4] }
  if ($r.Count -gt 6) { Save-Value 'summons.txt' $r[6]; Send-Counts }
  # a digit after the class name means the character has ascended
  if ($r.Count -gt 5 -and $r[5]) { $script:ascended = $r[5] -match '\d$'; Save-Value 'klass.txt' $r[5] }
  $script:recent += , (Get-Date); $script:lastSync = Get-Date
  return "$($r[1]), level $($r[2])"
}
function Format-Ago([TimeSpan]$span) {
  if ($span.TotalSeconds -lt 60) { 'just now' } elseif ($span.TotalMinutes -lt 60) { "$([int][Math]::Floor($span.TotalMinutes)) min ago" } else { "$([int][Math]::Floor($span.TotalHours)) h ago" }
}
# "DPS up 8 %" for the status line; way is 1 for better, -1 for worse
function Format-Change($name, $old, $new) {
  if (-not $old -or -not $new) { return }
  $way = [Math]::Sign([Math]::Round($new) - [Math]::Round($old))
  if (-not $way) { return @{ text = "$name unchanged"; way = 0 } }
  $p = [Math]::Abs(($new - $old) / $old * 100)
  $n = if ($p -lt 0.5) { '<1' } else { '{0:N0}' -f $p }
  @{ text = "$name $([char]$(if ($way -gt 0) { 0x25B2 } else { 0x25BC })) $n %"; way = $way }
}
# one line per sync that moved DPS or Def, with what the sync changed, in the profile's historik.txt
function Save-History($oldDps, $newDps, $oldEhp, $newEhp) {
  if (-not @($script:liveWhat | Where-Object { $_ -and $_.way }).Count) { return }
  $what = try { [Lua]::Call('LastChanges', '') } catch { '' }
  try { Add-Content -LiteralPath (Join-Path $script:pdir 'historik.txt') -Value (@((Get-Date).ToString('yyyy-MM-dd HH:mm'), $oldDps, $newDps, $oldEhp, $newEhp, $what) -join "`t") -Encoding UTF8 } catch {}
}
# "DPS 13,200 -> 14,260 (up 8 %)" as a coloured run
function New-HistoryRun($name, $old, $new) {
  $c = Format-Change $name ([double]$old) ([double]$new)
  if (-not $c) { $run = New-Object Windows.Documents.Run "$name -     "; $run.Foreground = Get-Brush '#9a907e'; return $run }
  $run = New-Object Windows.Documents.Run ("$name {0:N0} $([char]0x2192) {1:N0}  {2}     " -f [double]$old, [double]$new, ($c.text -replace '^\S+ ', ''))
  $run.Foreground = Get-Brush $(if ($c.way -gt 0) { '#8fd48f' } elseif ($c.way -lt 0) { '#e8766b' } else { '#9a907e' })
  $run
}
function Add-History {
  $lines = @(Get-Content -LiteralPath (Join-Path $script:pdir 'historik.txt') -Encoding UTF8 -Tail 15 -ErrorAction SilentlyContinue)
  if (-not $lines.Count) { return }
  [array]::Reverse($lines)
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Text 'Every sync that changed your DPS or Def, newest first.' '#9a907e' 11))
  foreach ($line in $lines) {
    $f = $line -split "`t"
    if ($f.Count -lt 6) { continue }
    $head = New-Object Windows.Controls.TextBlock -Property @{ FontSize = 12; FontWeight = 'Bold'; TextWrapping = 'Wrap'; Margin = '0,8,0,0' }
    $when = New-Object Windows.Documents.Run "$($f[0] -replace "^$((Get-Date).ToString('yyyy-MM-dd')) ", '')   "; $when.Foreground = Get-Brush '#9a907e'
    $head.Inlines.Add($when); $head.Inlines.Add((New-HistoryRun 'DPS' $f[1] $f[2])); $head.Inlines.Add((New-HistoryRun 'Def' $f[3] $f[4]))
    [void]$stack.Children.Add($head)
    [void]$stack.Children.Add((New-Text $(if ($f[5]) { $f[5] } else { 'No details' }) '#e8e0d0' 12))
  }
  [void]$ui.Body.Children.Add((New-Fold 'HISTORY' (New-Box $stack)))
}
function Show-Change($parts) {
  $ui.LiveChange.Inlines.Clear()
  foreach ($c in @($parts | Where-Object { $_ })) {
    $run = New-Object Windows.Documents.Run "$($c.text)     "
    $run.Foreground = Get-Brush $(if ($c.way -gt 0) { '#8fd48f' } elseif ($c.way -lt 0) { '#e8766b' } else { '#a09684' })
    [void]$ui.LiveChange.Inlines.Add($run)
  }
  $ui.LiveChange.Visibility = $(if ($ui.LiveChange.Inlines.Count) { 'Visible' } else { 'Collapsed' })
}
# one line with what changed, one with when, and a bar that fills until the next check
function Update-Live {
  $now = Get-Date
  $grey = '#a09684'
  if (-not $script:profile) { $ui.Live.Text = ''; Show-Change @(); $ui.LiveBar.Visibility = 'Collapsed'; return }
  $when = if ($script:liveAt) { "Updated $(Format-Ago ($now - $script:liveAt))" } else { 'Not updated yet' }
  $color = $grey; $done = $null
  if ($script:syncing) { $text = 'Updating...' }
  elseif (-not $script:playing) { $text = "Game not running $([char]0xB7) $when" }
  elseif (-not $ui.Auto.IsChecked) { $text = "Auto-update is off $([char]0xB7) $when"; $color = '#e8c46a' }
  elseif ($now -lt $script:pauseUntil) { $text = "Update paused until $($script:pauseUntil.ToString('HH:mm'))"; $color = '#e8766b' }
  elseif ($script:zoneAt) { $text = 'Area changed, updating...' }
  else {
    $left = [Math]::Max(0, [int](60 - ($now - $script:lastSync).TotalSeconds))
    $text = "$when $([char]0xB7) next in $left s"
    $done = [Math]::Max(0, [Math]::Min(60, 60 - $left))
  }
  $ui.Live.Text = $text; $ui.Live.Foreground = (Get-Brush $color)
  Show-Change $script:liveWhat
  $ui.LiveBar.Visibility = $(if ($null -eq $done) { 'Collapsed' } else { 'Visible' })
  if ($null -ne $done) {
    $ui.LiveDone.Width = [Windows.GridLength]::new($done, 'Star'); $ui.LiveRest.Width = [Windows.GridLength]::new(60 - $done, 'Star')
  }
}
# runs a sync with the status line showing "Updating", and reports what came of it
function Invoke-LiveSync($why) {
  $script:liveWhy = $why; $script:syncing = $true; Update-Live
  $win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
  $oldDps = $null; try { $oldDps = Get-TotalDps } catch {}
  $oldEhp = $null; try { $oldEhp = [double][Lua]::Call('Ehp', '') } catch {}
  try {
    $who = Sync-Character
    Set-Alert ''
    $script:liveAt = Get-Date
    if ($script:changed) {
      Write-Log "sync ($why), changed: $who"
      Update-View -Force
      $newDps = $null; try { $newDps = Get-TotalDps } catch {}
      $newEhp = $null; try { $newEhp = [double][Lua]::Call('Ehp', '') } catch {}
      $script:liveWhat = @((Format-Change 'DPS' $oldDps $newDps), (Format-Change 'Def' $oldEhp $newEhp))
      Save-History $oldDps $newDps $oldEhp $newEhp
    } else {
      $script:liveWhat = @(@{ text = 'DPS and Def unchanged'; way = 0 })
      $ui.SyncInfo.Text = ($ui.SyncInfo.Text -replace 'synced .*$', "synced $($script:liveAt.ToString('HH:mm:ss'))")
    }
    return $who
  } finally { $script:syncing = $false; Update-Live }
}
# automatic sync: on area change in the game and once a minute
$script:liveAt = $null; $script:liveWhy = ''; $script:liveWhat = @(); $script:syncing = $false
$script:charName = ''; $script:changed = $false; $script:recent = @(); $script:lastSync = [datetime]::MinValue
$script:actLog = ''; $script:pauseUntil = [datetime]::MinValue; $script:zoneAt = $null; $script:logPath = $null; $script:logPos = 0; $script:gameCheck = [datetime]::MinValue; $script:playing = $false
function Read-Level($text) {
  $f = Get-NewestBuild
  if (-not $f) { return }
  foreach ($m in [regex]::Matches($text, ': (\S+) \([^)]+\) is now level (\d+)')) {
    if ($m.Groups[1].Value -eq $script:charName) { $script:logLevel = [int]$m.Groups[2].Value }
  }
}
function Read-Act($text) {
  # the engine may be busy in the background: keep the lines for the next tick instead of making the window wait
  $script:actLog += $text; $i = $null
  if (-not [Lua]::TryCall('ActFromLog', $script:actLog, [ref]$i)) { return }
  $script:actLog = ''
  # the act only increases: the penalty follows how far the character has come, and a new character starts over on its own profile
  $i = "$i"
  if ($i -ne '' -and [int]$i -gt $ui.Act.SelectedIndex) { $ui.Act.SelectedIndex = [int]$i }
}
# a new ascendancy shows up directly in the log, before the next sync
function Read-Ascend($text) {
  if (-not $script:ascended -and $text.Length -lt 100000 -and $text -match 'Successfully allocated passive skill id: Ascendancy') { $script:ascended = $true; $script:loaded = '' }
}
function Watch-Game {
  $now = Get-Date
  if ($now -ge $script:gameCheck) {
    $script:gameCheck = $now.AddSeconds(5)
    $game = Get-Process PathOfExile* -ErrorAction SilentlyContinue | Select-Object -First 1
    $script:playing = [bool]$game
    if ($game -and $game.Path) {
      $log = Join-Path (Split-Path $game.Path) 'logs\Client.txt'
      if ($log -ne $script:logPath -and (Test-Path $log)) { $script:logPath = $log; $script:logPos = [Math]::Max(0, (Get-Item $log).Length - 2MB) }
    }
  }
  if (-not $script:logPath) { return }
  $fs = [IO.File]::Open($script:logPath, 'Open', 'Read', 'ReadWrite')
  try {
    if ($fs.Length -lt $script:logPos) { $script:logPos = 0 }
    if ($fs.Length -gt $script:logPos) {
      [void]$fs.Seek($script:logPos, 'Begin')
      $new = (New-Object IO.StreamReader $fs).ReadToEnd()
      $script:logPos = $fs.Length
      Read-Level $new
      Read-Act $new
      Read-Ascend $new
      if ($new.Length -lt 100000 -and $new -match 'Generating level') { $script:zoneAt = $now.AddSeconds(4) }
    }
  } finally { $fs.Dispose() }
}
function Invoke-AutoSync {
  Watch-Game
  $now = Get-Date
  if ($script:playing -and $ui.Follow.IsChecked -and $now -ge $script:followAt -and $now -ge $script:pauseUntil) {
    $script:followAt = $now.AddSeconds(90)
    try { Invoke-Follow } catch { Write-Log "character check: $($_.Exception.GetBaseException().Message)" }
  }
  if (-not $script:profile) { return }
  if (-not $ui.Auto.IsChecked -or -not $script:playing -or $now -lt $script:pauseUntil) { return }
  $since = ($now - $script:lastSync).TotalSeconds
  $zone = $script:zoneAt -and $now -ge $script:zoneAt -and $since -ge 15
  if (-not $zone -and $since -lt 60) { return }
  # never more than 20 fetches in 5 minutes (the limit is 30, and PoB shares it)
  $script:recent = @($script:recent | Where-Object { ($now - $_).TotalSeconds -lt 300 })
  if ($script:recent.Count -ge 20) { return }
  $script:zoneAt = $null; $script:lastSync = $now
  try {
    [void](Invoke-LiveSync $(if ($zone) { 'area change' } else { 'the regular check' }))
  } catch {
    $msg = $_.Exception.GetBaseException().Message
    Write-Log "autosync: $msg"
    $script:pauseUntil = $now.AddMinutes(5)
    Set-Alert "Sync is not working, trying again in 5 minutes. $msg"
  }
}

$ui.Step.Add_SelectionChanged({ if ($script:loading) { return }; $script:seq = 0; $script:browse = $null; Update-Guide; if ($script:view -eq 'item' -and $script:item -and $script:loaded) { Show-Result (Invoke-Engine 'Compare' $script:item) } })
$script:view = 'item'

# ---------------- profiles: one character + one guide, with their own settings ----------------
$profiles = Join-Path $PSScriptRoot 'profiler'
$currentFile = Join-Path $PSScriptRoot 'profil.txt'
$script:profile = ''; $script:pdir = $PSScriptRoot; $script:buildPath = $null
$script:chars = @(); $script:followAt = [datetime]::MinValue; $script:lastCurrent = $null

# the engine calculates damage on your total DPS and needs to know how many you have
function Get-Summons {
  $found = @{}
  foreach ($pair in ((Read-Value 'summons.txt') -split ';')) { $k, $v = $pair -split '=', 2; if ($v) { $found[$k] = [int]$v } }
  $found
}
function Get-Count($name) {
  $s = Get-Summons
  if ($s.ContainsKey($name)) { return $s[$name] }
  if ($script:counts.ContainsKey($name)) { return $script:counts[$name] }
  if ($script:auto.ContainsKey($name)) { return $script:auto[$name] }
  1
}
function Send-Counts {
  $all = @{}
  foreach ($k in $script:auto.Keys) { $all[$k] = $script:auto[$k] }
  foreach ($k in $script:counts.Keys) { $all[$k] = $script:counts[$k] }
  $s = Get-Summons
  foreach ($k in $s.Keys) { $all[$k] = $s[$k] }
  $text = @($all.GetEnumerator() | Sort-Object Key | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join "`n"
  if ($text -ceq $script:sentCounts) { return }
  $script:sentCounts = $text
  $script:gen++; $script:warmJob = $null
  [void][Lua]::Call('SetCounts', $text)
  # only these answers depend on the count
  foreach ($k in @($script:cache.Keys)) { if ($k -match '^(Compare|NextUp|MissedSteps|AdviceCheck)') { $script:cache.Remove($k) } }
}
function Get-SettingsFile { Join-Path (Split-Path $builds) 'Settings.xml' }
function Read-Value($file, $default = '') {
  $path = Join-Path $script:pdir $file
  if (Test-Path -LiteralPath $path) { "$(Get-Content -LiteralPath $path -TotalCount 1 -Encoding UTF8)" } else { $default }
}
function Save-Value($file, $value) { try { Set-Content -LiteralPath (Join-Path $script:pdir $file) -Value $value -Encoding UTF8 } catch {} }
function Get-Profiles { @(Get-ChildItem -LiteralPath $profiles -Directory -ErrorAction SilentlyContinue | ForEach-Object Name | Sort-Object) }

# quest rewards: name -> 1 (taken) or the number of the chosen option
$script:quests = @{}; $script:questBoxes = @{}
function Get-QuestText {
  $t = @($script:quests.Keys | Sort-Object | ForEach-Object { "$_=$($script:quests[$_])" }) -join ';'
  if ($t) { $t } else { '-' }
}
function Set-Quests($text) {
  $script:quests = @{}
  if ($text -match '^[01]+$') {
    # the old file only had the three Spirit bosses
    $i = 0
    foreach ($n in 'King In The Mists', 'Ignagduk', 'Lythara') { if ($i -lt $text.Length -and $text[$i] -eq '1') { $script:quests[$n] = 1 }; $i++ }
  } else {
    foreach ($p in $text -split ';') { $k, $v = $p -split '=', 2; if ($v) { $script:quests[$k] = [int]$v } }
  }
  foreach ($k in $script:questBoxes.Keys) {
    $c = $script:questBoxes[$k]
    if ($c -is [Windows.Controls.CheckBox]) { $c.IsChecked = $script:quests.ContainsKey($k) } else { $c.SelectedIndex = [int]$script:quests[$k] }
  }
}
function Save-Quest($name, $value) {
  if ($script:loading) { return }
  if ($value -gt 0) { $script:quests[$name] = $value } else { $script:quests.Remove($name) }
  Save-Value 'quests.txt' (Get-QuestText)
}
foreach ($line in ([Lua]::Call('Quests', '') -split "`n")) {
  $f = $line -split "`t"
  if ($f[0] -ne 'QUEST') { continue }
  $label = "$($f[2]), $($f[1])"
  if ($f[4]) {
    $c = New-Object Windows.Controls.CheckBox -Property @{ Content = "$($label): $($f[4])"; Tag = $f[1]; Margin = '0,0,0,6' }
    $c.Add_Click({ Save-Quest ([string]$this.Tag) ([int][bool]$this.IsChecked) })
  } else {
    [void]$ui.Quests.Children.Add((New-Text $label '#a09684' 12))
    $c = New-Object Windows.Controls.ComboBox -Property @{ Tag = $f[1]; Margin = '0,2,0,8' }
    [void]$c.Items.Add('Not taken')
    foreach ($o in $f[5..($f.Count - 1)]) { [void]$c.Items.Add($o) }
    $c.SelectedIndex = 0
    $c.Add_SelectionChanged({ Save-Quest ([string]$this.Tag) $this.SelectedIndex })
  }
  $script:questBoxes[$f[1]] = $c
  [void]$ui.Quests.Children.Add($c)
}

function Switch-Profile($name) {
  $script:loading = $true
  try {
    $script:profile = $name; $script:pdir = Join-Path $profiles $name
    Set-Content -LiteralPath $currentFile -Value $name -Encoding UTF8
    $script:buildPath = Read-Value 'build.txt'
    $script:charName = Read-Value 'namn.txt'
    $script:ascended = (Read-Value 'klass.txt') -match '\d$'
    $ui.Act.SelectedIndex = [int](Read-Value 'akt.txt' 0)
    Set-Quests (Read-Value 'quests.txt' '100')
    $script:counts = @{}
    $countPath = Join-Path $script:pdir 'antal.txt'
    if (Test-Path -LiteralPath $countPath) { Get-Content -LiteralPath $countPath -Encoding UTF8 | ForEach-Object { $k, $v = $_ -split '=', 2; if ($v) { $script:counts[$k] = [int]$v } } }
    Send-Counts
    $script:level = 1; $script:logLevel = 0; $script:loaded = ''; $script:browse = $null; $script:item = ''
    $script:lastSync = [datetime]::MinValue
    if ($ui.Prof.SelectedItem -ne $name) { $ui.Prof.SelectedItem = $name }
    Set-Guide (Read-Value 'guide.txt')
    $ui.NewRow.Visibility = 'Collapsed'
  } finally { $script:loading = $false }
}
function Set-Guide($name) {
  Import-Guide $name
  $ui.Guide.Items.Clear()
  [void]$ui.Guide.Items.Add('No guide')
  foreach ($n in @((Get-Guides).Keys | Sort-Object)) { [void]$ui.Guide.Items.Add($n) }
  $ui.Guide.SelectedItem = $(if ($script:guide.Count) { $name } else { 'No guide' })
  $ui.Step.Items.Clear()
  [void]$ui.Step.Items.Add('Auto (by level)')
  foreach ($k in $script:guide.Keys) { [void]$ui.Step.Items.Add($k) }
  $ui.Step.SelectedIndex = 0
}
function Update-ProfileList {
  $ui.Prof.Items.Clear()
  foreach ($n in Get-Profiles) { [void]$ui.Prof.Items.Add($n) }
  if ($script:profile) { $ui.Prof.SelectedItem = $script:profile }
}
function Get-Chars {
  $script:chars = @((Invoke-WithLogin { [Lua]::Call('Chars', (Get-SettingsFile)) }) -split "`n" | Where-Object { $_.StartsWith('CHAR') } | ForEach-Object {
    $f = $_ -split "`t"; [pscustomobject]@{ name = $f[1]; class = $f[2]; level = [int]$f[3]; league = $f[4]; current = $f[5] -eq '1' }
  })
  $ui.NewChar.Items.Clear()
  $have = Get-Profiles
  foreach ($c in @($script:chars | Where-Object { $have -notcontains $_.name } | Sort-Object @{ Expression = { $_.current }; Descending = $true }, @{ Expression = { $_.level }; Descending = $true })) {
    [void]$ui.NewChar.Items.Add("$($c.name)  ·  level $($c.level)  ·  $($c.league)")
  }
  if ($ui.NewChar.Items.Count) { $ui.NewChar.SelectedIndex = 0 }
}
# the guide whose ascendancy matches the character is chosen from the start
function Find-Guide($class) {
  $all = Get-Guides
  foreach ($n in @($all.Keys | Sort-Object)) {
    try { $j = [IO.File]::ReadAllText($all[$n][0].file, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json } catch { continue }
    if ($j.ascendancy -and ($j.ascendancy -replace '\d$', '') -eq ($class -replace '\d$', '')) { return $n }
  }
  ''
}
function New-Profile($char) {
  $dir = Join-Path $profiles $char.name
  [void](New-Item -ItemType Directory -Force $dir)
  $own = Get-ChildItem $builds -Recurse -Filter *.xml -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -match "(^|\W)$([regex]::Escape($char.name))(\W|$)" } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  $path = if ($own) { $own.FullName } else { Join-Path $builds "$($char.class -replace '\d$', '') - $($char.name) (Gearvag).xml" }
  $script:pdir = $dir
  Save-Value 'build.txt' $path; Save-Value 'namn.txt' $char.name; Save-Value 'klass.txt' $char.class; Save-Value 'liga.txt' $char.league
  Save-Value 'guide.txt' (Find-Guide $char.class); Save-Value 'akt.txt' 0; Save-Value 'quests.txt' '000'
  Switch-Profile $char.name
  $who = Sync-Character
  Write-Log "new profile: $who"
  Update-ProfileList
  Update-View -Force
  Get-Chars
}
# pathofexile.com notices the character you play. Only switch when it changes, so that a choice of your own stays.
function Invoke-Follow {
  Get-Chars
  $now = @($script:chars | Where-Object current)[0]
  if (-not $now -or $now.name -eq $script:lastCurrent) { return }
  $script:lastCurrent = $now.name
  if ($now.name -eq $script:charName) { $ui.NewRow.Visibility = 'Collapsed'; return }
  if ((Get-Profiles) -contains $now.name) { Switch-Profile $now.name; Update-View -Force; Show-Latest; Write-Log "switched profile: $($now.name)" }
  else { $ui.NewText.Text = "You are playing $($now.name) (level $($now.level)), who has no profile."; $ui.NewRow.Tag = $now.name; $ui.NewRow.Visibility = 'Visible' }
}

$ui.Prof.Add_SelectionChanged({ if (-not $script:loading -and $ui.Prof.SelectedItem -and $ui.Prof.SelectedItem -ne $script:profile) { Open-View { Switch-Profile ([string]$ui.Prof.SelectedItem); Update-View -Force; Show-Latest } } })
$ui.Guide.Add_SelectionChanged({
  if ($script:loading -or -not $ui.Guide.SelectedItem) { return }
  $name = if ($ui.Guide.SelectedIndex -gt 0) { [string]$ui.Guide.SelectedItem } else { '' }
  if ($name -eq $script:guideName) { return }
  $script:loading = $true
  try { Save-Value 'guide.txt' $name; Set-Guide $name; $script:browse = $null } finally { $script:loading = $false }
  Open-View { if ($script:view -in 'gear', 'guide') { Update-Guide } elseif ($script:view -eq 'item' -and -not $script:item -and $script:profile) { Show-Home } }
})
$ui.AddGuide.Add_Click({
  Open-View {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'Build guides (*.build)|*.build'; $dlg.Multiselect = $true
    $down = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'
    if (Test-Path -LiteralPath $down) { $dlg.InitialDirectory = $down }
    if (-not $dlg.ShowDialog()) { return }
    Use-Guide (Add-BuildFiles @($dlg.FileNames | ForEach-Object { @{ path = $_; file = Get-BuildTarget $_ } }) $planner)
  }
})
function Use-Guide($name) {
  $script:loading = $true
  try { Save-Value 'guide.txt' $name; Set-Guide $name; $script:browse = $null } finally { $script:loading = $false }
  Write-Log "guide added: $name"
  if ($script:view -in 'gear', 'guide') { Update-Guide } elseif ($script:view -eq 'item' -and -not $script:item -and $script:profile) { Show-Home } elseif (-not $script:profile) { Show-Start }
}
# build files the user has downloaded (the program never downloads them itself) are offered in a bar
$downloads = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'
$declinedFile = Join-Path $PSScriptRoot 'builds-nej.txt'
$script:offered = @(); $script:nextScan = Get-Date
function Show-BuildOffer($found) {
  $script:offered = @($found)
  if (-not $script:offered.Count) { $ui.GuideBar.Visibility = 'Collapsed'; return }
  $names = @($script:offered | ForEach-Object { Get-GuideName $_.file } | Sort-Object -Unique) -join ', '
  $count = if ($script:offered.Count -eq 1) { '1 file' } else { "$($script:offered.Count) files" }
  $ui.GuideText.Text = if (@($script:offered | Where-Object { -not $_.update }).Count) {
    "New build guide in your Downloads folder: $names ($count). Add it, so Exile Compass can show you what to get next?"
  } else {
    "A newer version of the guide $names is in your Downloads folder ($count). Replace the one you have?"
  }
  $ui.GuideBar.Visibility = 'Visible'
}
function Update-Downloads {
  if ((Get-Date) -lt $script:nextScan) { return }
  $script:nextScan = (Get-Date).AddSeconds(3)
  $declined = @(if (Test-Path -LiteralPath $declinedFile) { Get-Content -LiteralPath $declinedFile -Encoding UTF8 })
  Show-BuildOffer @(Find-NewBuilds $downloads $planner $declined)
}
$ui.GuideAdd.Add_Click({
  Open-View {
    $name = Add-BuildFiles $script:offered $planner
    Show-BuildOffer @()
    Use-Guide $name
  }
})
$ui.GuideNo.Add_Click({
  try { Add-Content -LiteralPath $declinedFile -Value @($script:offered | ForEach-Object { $_.key }) -Encoding UTF8 } catch {}
  Show-BuildOffer @()
})
$ui.Act.Add_SelectionChanged({ if (-not $script:loading) { Save-Value 'akt.txt' $ui.Act.SelectedIndex } })
$ui.NewFetch.Add_Click({ Open-View { Get-Chars } })
$ui.NewMake.Add_Click({ Open-View {
  if (-not $ui.NewChar.SelectedItem) { Get-Chars; return }
  $want = ([string]$ui.NewChar.SelectedItem -split '  ')[0]
  New-Profile (@($script:chars | Where-Object { $_.name -ceq $want })[0])
} })
$ui.NewHere.Add_Click({ Open-View { New-Profile (@($script:chars | Where-Object { $_.name -ceq $ui.NewRow.Tag })[0]) } })

# the first time, the old settings become the first profile
function Initialize-Profiles {
  if (-not (Get-Profiles).Count) {
    $f = Get-ChildItem $builds -Recurse -Filter *.xml -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { Set-Guide ''; return }
    $name = $f.BaseName -replace '^[^-]+ - ', ''; $class = ''
    try {
      $match = @([Lua]::Call('Chars', (Get-SettingsFile)) -split "`n" | ForEach-Object { , ($_ -split "`t") } | Where-Object { $_.Count -gt 2 -and $f.BaseName -match "(^|\W)$([regex]::Escape($_[1]))(\W|$)" })
      if ($match.Count) { $name = $match[0][1]; $class = $match[0][2] }
    } catch {}
    $script:pdir = Join-Path $profiles $name
    [void](New-Item -ItemType Directory -Force $script:pdir)
    foreach ($old in 'akt.txt', 'antal.txt', 'liga.txt') { $src = Join-Path $PSScriptRoot $old; if (Test-Path $src) { Copy-Item $src $script:pdir -Force } }
    Save-Value 'build.txt' $f.FullName; Save-Value 'namn.txt' $name; Save-Value 'klass.txt' $class
    Save-Value 'guide.txt' (Find-Guide $class); Save-Value 'quests.txt' '000'
  }
  $all = @(Get-Profiles)
  $last = if (Test-Path $currentFile) { "$(Get-Content -LiteralPath $currentFile -TotalCount 1 -Encoding UTF8)" }
  Update-ProfileList
  Switch-Profile $(if ($all -contains $last) { $last } else { $all[0] })
}

# link to the official trade site; the search itself is packed in the address
function Get-TradeUrl($slot, $keys, $str, $dex, $int, $level, $dpsMin) {
  $leagueFile = Join-Path $script:pdir 'liga.txt'
  if (-not (Test-Path $leagueFile)) { return $null }
  $league = (Get-Content $leagueFile -TotalCount 1 -Encoding UTF8).Trim()
  $step = Get-Step
  $category = switch -regex ($slot) {
    '^Weapon' { if ($step -eq 'Campaign Crossbow') { 'weapon.crossbow' } else { 'weapon.sceptre' } }
    '^Helmet' { 'armour.helmet' } '^Body' { 'armour.chest' } '^Gloves' { 'armour.gloves' } '^Boots' { 'armour.boots' }
    '^Amulet' { 'accessory.amulet' } '^Ring' { 'accessory.ring' } '^Belt' { 'accessory.belt' }
  }
  $ids = @{
    ms = @('pseudo.pseudo_increased_movement_speed'); life = @('pseudo.pseudo_total_life')
    fire = @('pseudo.pseudo_total_fire_resistance'); cold = @('pseudo.pseudo_total_cold_resistance'); lightning = @('pseudo.pseudo_total_lightning_resistance')
    minion = @('explicit.stat_2162097452'); spirit = @('explicit.stat_3981240776', 'explicit.stat_2704225257')
  }
  # the first stat is required, of the rest one is enough
  $wanted = @($keys -split ',' | Where-Object { $_ -and $_ -notlike 'eres:*' })
  $stats = @()
  if ($wanted.Count) {
    $first = @($ids[$wanted[0]])
    if ($first.Count -gt 1) { $stats += @{ type = 'count'; value = @{ min = 1 }; filters = @($first | ForEach-Object { @{ id = $_ } }) } }
    else { $stats += @{ type = 'and'; filters = @(@{ id = $first[0] }) } }
    $rest = @($wanted | Select-Object -Skip 1 | ForEach-Object { $ids[$_] } | ForEach-Object { @{ id = $_ } })
    if ($rest.Count) { $stats += @{ type = 'count'; value = @{ min = 1 }; filters = $rest } }
  } else { $stats += @{ type = 'and'; filters = @() } }
  # at least as much elemental resistance as what you swap out
  if ($keys -match 'eres:(\d+)') { $stats += @{ type = 'and'; filters = @(@{ id = 'pseudo.pseudo_total_elemental_resistance'; value = @{ min = [int]$Matches[1] } }) } }
  $filters = @{
    type_filters = @{ filters = @{ category = @{ option = $category } } }
    req_filters = @{ filters = @{ lvl = @{ max = [int]$level }; str = @{ max = [int]$str }; dex = @{ max = [int]$dex }; int = @{ max = [int]$int } } }
  }
  if ([int]$dpsMin -gt 0) { $filters.equipment_filters = @{ filters = @{ dps = @{ min = [int]$dpsMin } } } }
  ConvertTo-TradeLink $league @{ status = @{ option = 'securable' }; stats = $stats; filters = $filters }
}

function ConvertTo-TradeLink($league, $query) {
  $json = $query | ConvertTo-Json -Depth 10 -Compress
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $ms = New-Object IO.MemoryStream
  $gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Compress, $true)
  $gz.Write($bytes, 0, $bytes.Length); $gz.Close()
  $code = [Convert]::ToBase64String($ms.ToArray()).Replace('+', '-').Replace('/', '_')
  "https://www.pathofexile.com/trade2/search/poe2/$([Uri]::EscapeDataString($league))/$code"
}

# search for similar items, to see what they sell for
function Get-PriceUrl($item) {
  $leagueFile = Join-Path $script:pdir 'liga.txt'
  if (-not (Test-Path $leagueFile)) { return $null }
  $rows = @((Invoke-Engine 'PriceQuery' $item) -split "`n")
  $head = $rows[0] -split "`t"
  if ($head[0] -ne 'PRICE') { return $null }
  $query = @{ status = @{ option = 'securable' }; stats = @(@{ type = 'and'; filters = @() }) }
  if ($head[2]) { $query.name = $head[2]; $query.type = $head[3] }
  else {
    if (-not $head[1]) { return $null }
    $query.filters = @{ type_filters = @{ filters = @{ category = @{ option = $head[1] } } } }
    $mods = @($rows | Select-Object -Skip 1 | ForEach-Object { $f = $_ -split "`t"; @{ id = $f[1]; value = @{ min = [int]$f[2] } } })
    # all but one of the mods must be present
    if ($mods.Count) { $query.stats = @(@{ type = 'count'; value = @{ min = [Math]::Max(1, $mods.Count - 1) }; filters = $mods }) }
  }
  ConvertTo-TradeLink ((Get-Content $leagueFile -TotalCount 1 -Encoding UTF8).Trim()) $query
}

# the engine's short reason for a weak slot, said in full for the Now tab
function Get-ItemWhy($why) {
  if ($why -match '^gives (.+) compared with an empty slot$') { "Compared with an empty slot, what you wear there gives $($Matches[1]). A better one helps." }
  elseif ($why -match 'empty') { 'You have nothing in this slot.' } else { $why }
}
function Add-NextUp($step) {
  $rows = @((Invoke-Engine 'NextUp' (Get-EngineStep)) -split "`n" | Where-Object { $_.StartsWith('NEXT') })
  if (-not $rows.Count) { [void]$ui.Body.Children.Add((New-Box (New-Text 'No item stands out as weak right now.' '#c9c0ad' 13))); return }
  $names = @{ 'Weapon 1' = 'Weapon'; 'Weapon 1 Swap' = 'Weapon'; 'Helmet' = 'Helmet'; 'Body Armour' = 'Body armour'; 'Gloves' = 'Gloves'; 'Boots' = 'Boots'; 'Amulet' = 'Amulet'; 'Ring 1' = 'Ring 1'; 'Ring 2' = 'Ring 2'; 'Belt' = 'Belt' }
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Head 'SWAP THESE NEXT' 'Your weakest slots first. Trade opens a search, you buy it yourself.'))
  $i = 0
  foreach ($line in $rows) {
    $f = $line -split "`t"
    $i++
    $g = New-Grid '*', '72'; $g.Margin = '0,5,0,0'
    $col = New-Object Windows.Controls.WrapPanel; $col.VerticalAlignment = 'Center'
    $nm = New-Text $names[$f[1]] '#ffffff' 13 -Bold; $nm.Margin = '0,0,8,0'; [void]$col.Children.Add($nm)
    [void]$col.Children.Add((New-Text $f[2] '#c9c0ad' 12))
    Add-Cell $g $col 0
    $b = New-Object Windows.Controls.Button -Property @{ Content = 'Trade'; FontSize = 11; Padding = '6,3'; VerticalAlignment = 'Center'; Margin = '6,0,0,0' }
    $b.Tag = Get-TradeUrl $f[1] $f[3] $f[4] $f[5] $f[6] $f[7] $f[8]
    $b.ToolTip = 'Opens a search on pathofexile.com. You buy yourself.'
    $b.Add_Click({ if ($this.Tag) { Start-Process ([string]$this.Tag) } else { $this.Content = 'Sync first' } })
    Add-Cell $g $b 1
    [void]$stack.Children.Add($g)
  }
  [void]$ui.Body.Children.Add((New-Box $stack '#27210f' '#d8b26a'))
}

function Add-GuideCheck($step) {
  $cats = [ordered]@{}
  foreach ($line in (Get-Advice $step)) {
    $f = $line -split "`t"
    if ($f[0] -ne 'ADVICE' -or $f[1] -eq 'ok') { continue }
    if (-not $cats.Contains($f[2])) { $cats[$f[2]] = @() }
    $cats[$f[2]] += , @($f[1], $(if ($f[1] -eq 'none') { 'No guide chosen. Pick a guide for the character under Settings.' } else { $f[3] }))
  }
  $look = @{ ok = @([string][char]0x2713, '#7fc97f', '#a09684'); todo = @([string][char]0x25CB, '#e8c46a', '#e8e0d0'); warn = @('!', '#e8766b', '#f0b4ad'); next = @([string][char]0x2192, '#a09684', '#c9c0ad'); none = @('i', '#a09684', '#c9c0ad') }
  if (-not $cats.Count) { return }
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Head 'TO DO' 'From your guide and your character'))
  $more = New-Object Windows.Controls.StackPanel
  $n = 0
  foreach ($cat in $cats.Keys) {
    foreach ($r in @($cats[$cat])) {
      $style = $look[$r[0]]
      $g = New-Grid '22', '*'; $g.Margin = '0,3,0,0'
      Add-Cell $g (New-Text $style[0] $style[1] 13 -Bold) 0
      $main = $r[1]; $quiet = ''
      if ($main -match '^(.*?)\s*\((the guide has[^)]*)\)$') { $main = $Matches[1]; $quiet = $Matches[2].Substring(0, 1).ToUpper() + $Matches[2].Substring(1) }
      $colx = New-Object Windows.Controls.StackPanel
      [void]$colx.Children.Add((New-Text $main $style[2] 13))
      if ($quiet) { [void]$colx.Children.Add((New-Text $quiet '#a09684' 11)) }
      Add-Cell $g $colx 1
      if ($n++ -lt 3) { [void]$stack.Children.Add($g) } else { [void]$more.Children.Add($g) }
    }
  }
  if ($more.Children.Count) { [void]$stack.Children.Add((New-Fold "$($more.Children.Count) more" $more)) }
  [void]$ui.Body.Children.Add((New-Box $stack))
}
# ---------------- getting started: shown until there is a profile ----------------
function Test-Login {
  $file = Get-SettingsFile
  if (-not (Test-Path -LiteralPath $file)) { return $false }
  $t = [IO.File]::ReadAllText($file)
  if ($t -notmatch 'lastToken="(?!nil")[^"]+"' -or $t -notmatch 'tokenExpiry="(\d+)"') { return $false }
  [long]$Matches[1] -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 30
}
function New-Step($done, $title, $help) {
  $g = New-Grid '26', '*'; $g.Margin = '0,10,0,0'
  Add-Cell $g (New-Text $(if ($done) { [string][char]0x2713 } else { [string][char]0x25CB }) $(if ($done) { '#7fc97f' } else { '#e8c46a' }) 16 -Bold) 0
  $col = New-Object Windows.Controls.StackPanel
  [void]$col.Children.Add((New-Text $title '#ffffff' 14 -Bold))
  if (-not $done -and $help) { [void]$col.Children.Add((New-Text $help '#c9c0ad' 12)) }
  Add-Cell $g $col 1
  $g
}
# first-run welcome: short, shown once (welcome.txt remembers it), brought back from Settings
$welcomeFile = if ($env:GV_WELCOME_FILE) { $env:GV_WELCOME_FILE } else { Join-Path $PSScriptRoot 'welcome.txt' }
function Add-Welcome {
  if (Test-Path -LiteralPath $welcomeFile) { return }
  $s = New-Object Windows.Controls.StackPanel
  [void]$s.Children.Add((New-Text 'WELCOME TO EXILE COMPASS' '#d8b26a' 14 -Bold))
  $intro = New-Text 'A Path of Exile 2 helper by Buffa0. It runs Path of Building in the background, so you never have to open it.' '#c9c0ad' 12
  $intro.TextWrapping = 'Wrap'; $intro.Margin = '0,3,0,4'; [void]$s.Children.Add($intro)
  $points = @(
    @('1', 'Compare any item', 'Hover over it in the game and press Ctrl+C. You see if it beats what you wear.'),
    @('2', 'See what to do next', 'The Now tab shows your most important next steps. The Guide tab has the rest.'),
    @('3', 'Follow a guide (optional)', 'Add a Maxroll .build file and the advice follows that guide.'))
  foreach ($p in $points) {
    $g = New-Grid '26', '*'; $g.Margin = '0,8,0,0'
    Add-Cell $g (New-Text $p[0] '#d8b26a' 16 -Bold) 0
    $col = New-Object Windows.Controls.StackPanel
    [void]$col.Children.Add((New-Text $p[1] '#ffffff' 14 -Bold))
    $d = New-Text $p[2] '#c9c0ad' 12; $d.TextWrapping = 'Wrap'; [void]$col.Children.Add($d)
    Add-Cell $g $col 1; [void]$s.Children.Add($g)
  }
  $ok = New-Object Windows.Controls.Button -Property @{ Content = 'Got it'; Padding = '14,4'; Margin = '0,12,0,0'; HorizontalAlignment = 'Left' }
  $ok.Add_Click({ Save-Welcome; Open-View { Show-Latest } })
  [void]$s.Children.Add($ok)
  [void]$ui.Body.Children.Add((New-Box $s '#1f2a1c' '#7fc97f'))
}
function Save-Welcome { try { Set-Content -LiteralPath $welcomeFile -Value (Get-Date -Format 'yyyy-MM-dd') -Encoding UTF8 } catch {} }
function Show-Start($problem) {
  Set-Tab 'item'
  $ui.Body.Children.Clear()
  Add-Welcome
  $login = Test-Login
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Text 'GET STARTED' '#d8b26a' 16 -Bold))
  [void]$stack.Children.Add((New-Step $true 'Path of Building is installed' ''))
  [void]$stack.Children.Add((New-Step $login 'Logged in to pathofexile.com' 'Open PoB2, go to Import/Export Build, log in and fetch the character list once.'))
  [void]$stack.Children.Add((New-Step $false 'Pick your character' 'Fetch the characters and click the one you play.'))
  [void]$stack.Children.Add((New-Step ([bool]@((Get-Guides).Keys).Count) 'Guide (optional)' "Click ""Get guides (Maxroll)"" and download the guide's .build file (section ""Build File Export"", beta). Exile Compass notices the file in your Downloads folder and asks if you want to add it. Then you get the checklist."))
  $row = New-Object Windows.Controls.WrapPanel; $row.Margin = '0,12,0,0'
  # the next step's button first and bold
  foreach ($b in @(@('Fetch my characters', { try { Get-Chars; Show-Start } catch { Show-Start $_.Exception.GetBaseException().Message } }), @('Open PoB2', { & $openPob }), @('Get guides (Maxroll)', { Start-Process 'https://maxroll.gg/poe2/build-guides' }), @('Check again', { Show-Start }))) {
    $btn = New-Object Windows.Controls.Button -Property @{ Content = $b[0]; Margin = '0,0,8,6'; Padding = '10,4' }
    if ($b[0] -eq 'Fetch my characters') { $btn.FontWeight = 'Bold'; $btn.Padding = '14,6' }
    $btn.Add_Click($b[1])
    [void]$row.Children.Add($btn)
  }
  [void]$stack.Children.Add($row)
  foreach ($c in @($script:chars)) {
    $btn = New-Object Windows.Controls.Button -Property @{ Content = "$($c.name), level $($c.level) ($($c.league))"; Tag = $c.name; Margin = '0,0,0,6'; HorizontalAlignment = 'Left' }
    $btn.Add_Click({
      $want = [string]$this.Tag
      try { [void](New-Item -ItemType Directory -Force $builds); New-Profile (@($script:chars | Where-Object { $_.name -ceq $want })[0]) }
      catch { Show-Start $_.Exception.GetBaseException().Message }
      if ($script:profile) { Show-Home }
    })
    [void]$stack.Children.Add($btn)
  }
  if ($problem) { [void]$stack.Children.Add((New-Text "That did not work: $problem" '#f0b4ad' 12)) }
  [void]$ui.Body.Children.Add((New-Box $stack))
}

function Get-TotalDps {
  if (-not $script:isMinion) { $t = (Get-AttackDps).total; if ($t) { return $t } else { return $null } }
  $rows = @(); $spirit = 0; $used = 0; $takes = 0
  foreach ($line in ((Invoke-Engine 'Minions') -split "`n")) {
    $f = $line -split "`t"
    if ($f[0] -eq 'SPIRIT') { $spirit = [int]$f[1]; $used = [int]$f[2] }
    elseif ($f[0] -eq 'OFFER') { $takes = [int]$f[1] }
    elseif ($f[0] -eq 'MIN') { $rows += [pscustomobject]@{ name = $f[1]; with = [int]$f[2]; without = [int]$f[3]; cost = [int]$f[5]; skeleton = $f[6] -eq '1'; mine = $f[7] -eq '1'; n = 0 } }
  }
  $mine = @($rows | Where-Object mine)
  if (-not $mine.Count) { return $null }
  Update-Auto $mine $spirit $used
  $with = 0; $without = 0
  foreach ($r in $mine) { $r.n = Get-Count $r.name; $with += $r.with * $r.n; $without += $r.without * $r.n }
  $lost = Get-Lost @(@($mine | Where-Object skeleton) | ForEach-Object { [pscustomobject]@{ n = $_.n; with = $_.with } }) $takes
  if ($takes -and $null -eq $lost) { $with = $without } elseif ($takes) { $with -= $lost }
  if ($takes) { $with } else { $without }
}
# the few most useful things to do right now, from all over the program
function Get-ComingUp($step) {
  $arg = [string]$script:files[$step]
  if (-not $arg) { return }
  $n = @($script:mins | Where-Object { $_[1] -gt $script:level } | Select-Object -First 1)
  $soon = @((Invoke-Engine 'ComingUp' "$arg`n$(if ($n.Count) { $script:files[$n[0][0]] })`n$(if ($n.Count) { $n[0][1] })") -split "`n" | Where-Object { $_ })
  $spirit = @($soon -match '^SPIRIT' | ForEach-Object { $f = $_ -split "`t"; "Your $($f[2]) gives $($f[1]) Spirit. The guide swaps it for another item ($($f[3])), so you lose that Spirit unless the new one has some." })
  foreach ($line in $soon) {
    $f = $line -split "`t"
    if ($f[0] -eq 'STAGE') { , @('COMING UP', "At level $($f[1]) your guide moves on to $($n[0][0])", ($spirit -join ' ')) }
    elseif ($f[0] -eq 'ASC') { , @('ASCENDANCY', "Your $(@{ '3' = 'third'; '4' = 'fourth' }[$f[1]]) ascendancy needs a Djinn Barya with area level $($f[3]) or higher", "Clear $($f[4]) floors in the Trial of the Sekhemas with it. The guide then picks $($f[2]).") }
  }
}
function Add-ComingUp {
  $rows = @(Get-ComingUp (Get-Step))
  if (-not $rows.Count) { return }
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Head 'COMING UP' 'What your guide changes next'))
  foreach ($r in $rows) {
    $t = New-Text $r[1] '#ffffff' 13 -Bold; $t.Margin = '0,6,0,0'; [void]$stack.Children.Add($t)
    if ($r[2]) { [void]$stack.Children.Add((New-Text $r[2] '#a09684' 11)) }
  }
  [void]$ui.Body.Children.Add((New-Box $stack))
}
# one next step: the title is shown, the reason opens on click
function New-NextRow($t) {
  $head = New-Object Windows.Controls.StackPanel
  $head.MaxWidth = 370
  [void]$head.Children.Add((New-Text $t[0] '#d8b26a' 10 -Bold))
  [void]$head.Children.Add((New-Text $t[1] '#ffffff' 13 -Bold))
  # nothing to open: no arrow, but the same indent as the others
  if (-not $t[2]) { $head.Margin = '34,0,0,0'; return New-Object Windows.Controls.Border -Property @{ Child = $head; BorderBrush = (Get-Brush '#3a332a'); BorderThickness = '0,0,0,1'; Padding = '0,5,0,7' } }
  $why = New-Text $t[2] '#c9c0ad' 12; $why.Margin = '34,2,0,0'
  $row = New-Object Windows.Controls.Expander -Property @{ Header = $head; Content = $why }
  $row.Tag = $t[1]
  $row.IsExpanded = $script:openRows.ContainsKey($t[1])
  $row.Add_Expanded({ $script:openRows[[string]$this.Tag] = 1 })
  $row.Add_Collapsed({ $script:openRows.Remove([string]$this.Tag) })
  New-Object Windows.Controls.Border -Property @{ Child = $row; BorderBrush = (Get-Brush '#3a332a'); BorderThickness = '0,0,0,1'; Padding = '0,5,0,7' }
}
$script:openRows = @{}
function Update-Home($box) {
  $box.Children.Clear()
  $todo = @()
  $items = @(); $waiting = $false
  $order = @{ 'both' = 0; 'guide' = 1; 'calc' = 2 }
  foreach ($line in @(([Lua]::Call('NextPassives', "$($script:files[(Get-Step)])")) -split "`n" | Where-Object { $_.StartsWith('PASSIVE') })) {
    $f = $line -split "`t"
    if ($f[1] -eq 'wait') { $waiting = $true; continue }
    $items += , @($f[1], $f[2], $f[3], $f[4], $items.Count)
  }
  $step = Get-Step
  $hasGuide = [bool]$script:files[$step]
  if (-not $hasGuide) { $items = @(); $waiting = $false; $todo += , @('GUIDE', 'No guide chosen', 'Download a .build file from a Maxroll build guide (section "Build File Export", beta). Then click "Add file..." below, or put it in Documents\My Games\Path of Exile 2\BuildPlanner.') }
  $p = @($items | Sort-Object @{ Expression = { $order[$_[0]] } }, @{ Expression = { $_[4] } })
  # a gap in the guide is one row for the whole group; it takes the place of the next single step
  $gap = @(); $arg = [string]$script:files[$step]
  if ($hasGuide) {
    $gap = $script:cache["MissedSteps`n$arg"]
    if ($null -eq $gap) { $gap = Invoke-Engine 'MissedSteps' "$arg`nquick" }
    $gap = @($gap -split "`t")
  }
  if ($gap[0] -eq 'MISSED') {
    $one = $gap[3] -eq '1'
    $what = if ($one) { "You skipped step $($gap[1]) in your guide (1 point)" } else { "You skipped steps $($gap[1]) to $($gap[2]) in your guide ($($gap[3]) points)" }
    $gives = if ($gap.Count -lt 6) { 'Working out what they give you...' } elseif ([int]$gap[5] -gt [int]$gap[4]) { "Taking them raises your total DPS from $('{0:N0}' -f [int]$gap[4]) to $('{0:N0}' -f [int]$gap[5])." } else { 'They do not raise your total DPS, but they can help in other ways.' }
    if ($one) { $gives = $gives -replace '\bthem\b', 'it' -replace '^They do', 'It does' -replace '\bthey can\b', 'it can' -replace '\bthey give\b', 'it gives' }
    $todo += , @('SKIPPED STEPS', $what, "You have already taken later steps. $gives")
    $items = @($items | Where-Object { $_[3] -notmatch '^guide step #' }); $items = @($null) + $items
  } elseif ($p.Count) {
    $cost = if ($p[0][2] -eq '?') { 'unknown path' } elseif ($p[0][2] -eq '1') { '1 point' } else { "$($p[0][2]) points" }
    $why = if ($p[0][3] -match '^guide step #(\d+)') { "Next in your guide (step #$($Matches[1])). Click it on your passive tree." } else { $p[0][3] }
    $todo += , @('PASSIVE POINT', "$($p[0][1])   ($cost)", $why)
  } elseif ($waiting) { $todo += , @('PASSIVE', 'Computing...', '') }
  $advice = @()
  foreach ($line in (Get-Advice $step)) {
    $f = $line -split "`t"
    if ($f[0] -eq 'ADVICE' -and ($f[1] -eq 'todo' -or $f[1] -eq 'warn')) { $advice += , @($f[1], $f[2], $f[3]) }
  }
  # warnings (resistances far from the cap etc.) come before gem suggestions
  $advice = @($advice | Sort-Object @{ Expression = { if ($_[0] -ne 'warn') { 2 } elseif ($_[1] -eq 'Skills') { 1 } else { 0 } } })
  $soon = @(Get-ComingUp $step)
  if ($soon | Where-Object { $_[0] -eq 'ASCENDANCY' }) { $advice = @($advice | Where-Object { $_[1] -ne 'Ascendancy' }) }
  $rows = @(); $got = 0
  foreach ($f in $advice) {
    if ($got -ge 2) { break }; $got++
    $sub = if ($f[2] -match '\((the guide has[^)]*)\)$') { $Matches[1].Substring(0, 1).ToUpper() + $Matches[1].Substring(1) + '.' } else { '' }
    if ($f[2] -match '^(\w+) res (-?\d+) %, (\d+) to go') { $f = @($f[0], $f[1], "Your $($Matches[1].ToLower()) resistance is $($Matches[2]) %"); $sub = "It should be 75 %, so you need $($Matches[3]) more from your gear." }
    $lab = if ($f[1] -eq 'Skills' -and $f[0] -eq 'warn') { 'WAIT WITH GEM' } elseif ($f[1] -eq 'Skills') { 'MISSING GEM' } elseif ($f[1] -eq 'Defence') { 'DEFENCE' } else { $f[1].ToUpper() }
    $rows += , @($lab, ($f[2] -replace '\s*\(the guide has.*\)$', ''), $sub, $f[0])
  }
  # warnings first, then what is coming up, then suggestions
  foreach ($r in $rows) { if ($r[3] -eq 'warn') { $todo += , $r } }
  $todo += $soon
  $names = @{ 'Weapon 1' = 'Weapon'; 'Weapon 1 Swap' = 'Weapon'; 'Helmet' = 'Helmet'; 'Body Armour' = 'Body armour'; 'Gloves' = 'Gloves'; 'Boots' = 'Boots'; 'Amulet' = 'Amulet'; 'Ring 1' = 'Ring 1'; 'Ring 2' = 'Ring 2'; 'Belt' = 'Belt' }
  $next = @(); if ($hasGuide) { $next = @((Invoke-Engine 'NextUp' (Get-EngineStep)) -split "`n" | Where-Object { $_.StartsWith('NEXT') }) }
  if ($next.Count) {
    $f = $next[0] -split "`t"; $slot = ([string]$names[$f[1]]).ToLower()
    $why = Get-ItemWhy $f[2]
    $todo += , @('ITEM', "Replace your $slot", $why)
  }
  foreach ($r in $rows) { if ($r[3] -ne 'warn') { $todo += , $r } }
  if (-not $todo.Count) { [void]$box.Children.Add((New-Text 'Nothing urgent right now.' '#7fc97f' 13)); return }
  for ($i = 0; $i -lt [Math]::Min(3, $todo.Count); $i++) { [void]$box.Children.Add((New-NextRow $todo[$i])) }
  if ($todo.Count -gt 3) {
    $rest = New-Object Windows.Controls.StackPanel
    foreach ($t in $todo[3..($todo.Count - 1)]) { [void]$rest.Children.Add((New-NextRow $t)) }
    $fold = New-Fold "$($todo.Count - 3) more" $rest; $fold.Margin = '0,8,0,0'
    $fold.IsExpanded = $script:openRows.ContainsKey('more')
    $fold.Add_Expanded({ $script:openRows['more'] = 1 })
    # Collapsed bubbles up from the rows inside, so only react to the fold itself
    $fold.Add_Collapsed({ if ($_.OriginalSource -eq $this) { $script:openRows.Remove('more') } })
    [void]$box.Children.Add($fold)
  }
  if (-not $hasGuide) {
    $row = New-Object Windows.Controls.WrapPanel; $row.Margin = '0,8,0,0'
    foreach ($b in @(@('Get guides (Maxroll)', { Start-Process 'https://maxroll.gg/poe2/build-guides' }), @('Add file...', { $ui.AddGuide.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }))) {
      $btn = New-Object Windows.Controls.Button -Property @{ Content = $b[0]; Margin = '0,0,8,0'; Padding = '10,3' }
      $btn.Add_Click($b[1]); [void]$row.Children.Add($btn)
    }
    [void]$box.Children.Add($row)
  }
}
function Show-Home {
  Set-Tab 'item'
  if (-not $script:loaded) { Show-Message $help; return }
  $ui.Body.Children.Clear()
  Add-Welcome
  # the resistances in short, above the fold (the Character tab has the big ones)
  [void]$ui.Body.Children.Add((New-TileRow @((Get-Character).res | ForEach-Object {
    $v = [int]($_[1] -split '\|')[0]
    $sub = if ($_[0] -eq 'Chaos') { ' ' } elseif ($v -lt 75) { "$(75 - $v) to go" } else { 'capped' }
    New-Tile "$($_[0]) res" "$v%" @{ Fire = '#f09060'; Cold = '#80b8f0'; Lightning = '#f0e080'; Chaos = '#c090e8' }[$_[0]] $sub $(if ($_[0] -ne 'Chaos' -and $v -lt 30) { '#e8766b' } elseif ($_[0] -ne 'Chaos' -and $v -lt 60) { '#f0c890' } else { '#a09684' })
  })))
  $stack = New-Object Windows.Controls.StackPanel
  [void]$stack.Children.Add((New-Head 'NEXT STEPS' 'Most important first. Click one to see why.'))
  $box = New-Object Windows.Controls.StackPanel
  $script:homeBox = $box
  Update-Home $box
  [void]$stack.Children.Add($box)
  [void]$ui.Body.Children.Add((New-Box $stack '#27210f' '#d8b26a'))
  $t = New-Text 'Found an item? Hover over it in the game and press Ctrl+C to compare it.' '#a09684' 12; $t.Margin = '4,10,4,0'; [void]$ui.Body.Children.Add($t)
}
function Show-Latest {
  if ($script:item) { $script:shownAt = Get-Date; Show-Result (Invoke-Engine 'Compare' $script:item) }
  elseif (-not $script:profile) { Show-Start }
  else { Show-Home }
}
function Open-View($action) { try { & $action } catch { Show-Message "Something went wrong:`n$($_.Exception.GetBaseException().Message)" } }
$ui.TabItem.Add_Click({ Open-View { Show-Latest } })
$ui.TabChar.Add_Click({ Open-View { Show-Character } })
$ui.TabGear.Add_Click({ Open-View { Show-Gear } })
$ui.TabGuide.Add_Click({ Open-View { Show-Plan } })
$ui.Cog.Add_Click({ $ui.Settings.Visibility = $(if ($ui.Settings.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }) })
Set-Tab 'item'
$ui.Sync.Add_Click({
  $ui.Sync.IsEnabled = $false
  $ui.SyncInfo.Text = 'Fetching the character from pathofexile.com…'
  $win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
  try {
    $who = Invoke-LiveSync 'you pressed Sync now'
    Write-Log "synced: $who"
    Update-View -Force
    if (-not $script:item -and $script:view -eq 'item') { Show-Message "Synced: $who.`n`n$help" }
  } catch {
    $msg = $_.Exception.GetBaseException().Message
    Write-Log "sync error: $msg"
    Set-Alert "Sync failed. $msg"
  }
  $ui.Sync.IsEnabled = $true
})
if ($TestSync) { $who = Sync-Character; [void](Update-Character -Force); return "synced: $who`n$($ui.SyncInfo.Text)`n$(($ui.Chips.Children | ForEach-Object { $_.Child.Text }) -join ' | ')" }
$openPob = { Start-Process -FilePath "$pob\Path of Building-PoE2.exe" -WorkingDirectory $pob }
$ui.OpenPob.Add_Click($openPob)
$ui.AlertOpen.Add_Click($openPob)

Initialize-Profiles
if ($TestItem) {
  [void](Update-Character)
  if ($Shot -and $TestItem -eq 'home') { while (Invoke-Warm) { } }
  if ($TestItem -eq 'welcome') { $welcomeFile = Join-Path $env:TEMP 'gv-welcome-shot.txt'; Remove-Item -LiteralPath $welcomeFile -ErrorAction SilentlyContinue; Show-Home; $text = 'ok' } elseif ($TestItem -eq 'start') { Show-Start; $text = 'ok' } elseif ($TestItem -eq 'newguide') { Show-Home; Show-BuildOffer @(1..5 | ForEach-Object { @{ file = "Minion Army Spirit Walker $_ Late.build" } }); $text = 'ok' } elseif ($TestItem -eq 'alert') { Set-Alert 'Sync is not working, trying again in 5 minutes. The login has expired. Open PoB2 and fetch the character list once.'; Show-Home; $text = 'ok' } elseif ($TestItem -eq 'noguide') { Import-Guide ''; Show-Home; $text = 'ok' } elseif ($TestItem -eq 'attack') { $script:isMinion = $false; Show-Character; $text = 'ok' } elseif ($TestItem -eq 'home') { Show-Home; $text = 'ok' } elseif ($TestItem -eq 'char') { Show-Character; $text = (Invoke-Engine 'Character') } elseif ($TestItem -eq 'guide') { [void][Lua]::Call('PowerAll', '300'); Show-Plan; $text = 'ok' } elseif ($TestItem -eq 'gear') { [void][Lua]::Call('PowerAll', '300'); Show-Gear;$text = (Invoke-Engine 'Advise' "$(Get-Step)`n1") } else {
  $script:item = [IO.File]::ReadAllText($TestItem, [Text.Encoding]::UTF8)
  $text = (Invoke-Engine 'Compare' $script:item)
  Show-Result $text
  }
  if ($Shot) {
    # test hooks for design review: GV_SHOT_HEIGHT = taller window, GV_SHOT_OPEN = open every fold
    if ($env:GV_SHOT_HEIGHT) { $win.Height = [double]$env:GV_SHOT_HEIGHT }
    if ($env:GV_LIVE) { $script:playing = $true; $script:lastSync = (Get-Date).AddSeconds(-19); $script:liveWhy = 'area change'; $script:liveAt = (Get-Date).AddMinutes(-2); $script:liveWhat = @((Format-Change 'DPS' 100 108), (Format-Change 'Def' 100 97)); Update-Live }
    if ($env:GV_SHOT_OPEN) { function Open-All($o) { foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($o)) { if ($c -is [Windows.Controls.Expander]) { $c.IsExpanded = $true }; if ($c -is [Windows.DependencyObject]) { Open-All $c } } }; Open-All $win }
    $win.Topmost = $false; $win.ShowActivated = $false; $win.Left = -3000; $win.Show(); $win.UpdateLayout()
    $root = $win.Content
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $rect = New-Object Windows.Rect 0, 0, $root.ActualWidth, $root.ActualHeight
    $dc.DrawRectangle($win.Background, $null, $rect)
    $dc.DrawRectangle((New-Object Windows.Media.VisualBrush $root), $null, $rect)
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$root.ActualWidth), ([int]$root.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($Shot); $enc.Save($fs); $fs.Close(); $win.Close()
    if ($text -match '(?m)^(NEW|SAME)') { Show-Toast $text; $q = Get-Quick $text; Write-Host "snabbdom: $($q.word) | $($q.info)"; $script:toast.Close() }
  }
  return $text
}

$winFile = Join-Path $PSScriptRoot 'fonster.txt'
if (Test-Path $winFile) {
  $v = @((Get-Content $winFile -TotalCount 1) -split ';' | ForEach-Object { [double]::Parse($_, [Globalization.CultureInfo]::InvariantCulture) })
  $area = [System.Windows.SystemParameters]
  # only if the position is still visible, otherwise a screen has been unplugged
  if ($v.Count -eq 4 -and $v[0] -lt $area::VirtualScreenLeft + $area::VirtualScreenWidth - 60 -and $v[0] + $v[2] -gt $area::VirtualScreenLeft + 60 -and $v[1] -ge $area::VirtualScreenTop - 10 -and $v[1] -lt $area::VirtualScreenTop + $area::VirtualScreenHeight - 60) {
    $win.WindowStartupLocation = 'Manual'; $win.Left = $v[0]; $win.Top = $v[1]; $win.Width = $v[2]; $win.Height = $v[3]
  }
}
$win.Add_Closing({
  $r = $win.RestoreBounds
  if (-not $r.IsEmpty) { try { Set-Content -LiteralPath $winFile -Value (($r.Left, $r.Top, $r.Width, $r.Height | ForEach-Object { $_.ToString([Globalization.CultureInfo]::InvariantCulture) }) -join ';') } catch {} }
})
# saved even while open, in case the program is closed from outside
$save = New-Object Windows.Threading.DispatcherTimer
$save.Interval = [TimeSpan]::FromSeconds(10)
$save.Add_Tick({
  $r = $win.RestoreBounds
  if (-not $r.IsEmpty) { try { Set-Content -LiteralPath $winFile -Value (($r.Left, $r.Top, $r.Width, $r.Height | ForEach-Object { $_.ToString([Globalization.CultureInfo]::InvariantCulture) }) -join ';') } catch {} }
})
$save.Start()
if ($script:profile) { Show-Home } else { Show-Start }
# update check and install run in background jobs; the timer picks up the result
$script:updJob = $null; $script:updKind = ''; $script:updNext = (Get-Date).AddSeconds(3); $script:updAsked = $false; $script:updLatest = ''; $script:updSkip = ''
$updFile = Join-Path $PSScriptRoot 'update.ps1'
function Update-Jobs {
  if (-not $script:updJob) {
    if ($script:updAsked -or ($ui.CheckUpd.IsChecked -and (Get-Date) -ge $script:updNext)) {
      $script:updNext = (Get-Date).AddHours(1); $script:updKind = 'check'
      $script:updJob = Start-Job -ArgumentList $updFile, $updateBase, $PSScriptRoot -ScriptBlock { param($f, $u, $d) . $f; Get-MissingIcon $u $d; Get-LatestVersion $u }
    }
    return
  }
  if ($script:updJob.State -eq 'Running') { return }
  $out = @(Receive-Job $script:updJob -ErrorAction SilentlyContinue)
  $ok = $script:updJob.State -eq 'Completed'
  $why = "$($script:updJob.ChildJobs[0].JobStateInfo.Reason.Message)"
  Remove-Job $script:updJob -Force; $script:updJob = $null
  $last = "$($out | Select-Object -Last 1)"
  if ($script:updKind -eq 'check') {
    if ($script:updAsked) {
      $script:updAsked = $false; $ui.CheckNow.IsEnabled = $true
      $ui.UpdState.Text = if (-not $last) { 'Could not reach GitHub. Try again later.' } elseif (Test-NewerVersion $script:Version $last) { "Version $last is out, see the box at the top." } else { "You have the newest version ($($script:Version))." }
    }
    if ($last -and (Test-NewerVersion $script:Version $last) -and $last -ne $script:updSkip) {
      $script:updLatest = $last
      $ui.UpdText.Text = "A new version of Exile Compass is out: $last (you have $($script:Version))."
      $ui.UpdNow.IsEnabled = $true; $ui.UpdBar.Visibility = 'Visible'
    }
  } elseif ($ok -and $last -eq 'ok') {
    Write-Log "updated to $($script:updLatest)"
    # conhost --headless: Windows Terminal otherwise shows a console window even with -WindowStyle Hidden
    Start-Process conhost.exe -ArgumentList '--headless', 'powershell.exe', '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`""
    $win.Close()
  } else {
    $ui.UpdText.Text = "The update did not work and nothing was changed. $why"
    $ui.UpdNow.IsEnabled = $true
  }
}
$ui.UpdNow.Add_Click({
  $ui.UpdNow.IsEnabled = $false; $ui.UpdText.Text = 'Downloading the update...'
  if (-not $script:updJob) {
    $script:updKind = 'install'
    $script:updJob = Start-Job -ArgumentList $updFile, $updateBase, $PSScriptRoot -ScriptBlock { param($f, $u, $d) . $f; Install-Update $u $d }
  }
})
# asked for by hand: also shows a version you said "Later" to; an ongoing job is finished first
$ui.CheckNow.Add_Click({ $script:updSkip = ''; $script:updAsked = $true; $ui.CheckNow.IsEnabled = $false; $ui.UpdState.Text = 'Checking...' })
$ui.UpdLater.Add_Click({ $script:updSkip = $script:updLatest; $ui.UpdBar.Visibility = 'Collapsed' })
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({
  $clip = $null
  $seq = [Gv.Clip]::GetClipboardSequenceNumber()
  if ($seq -ne $script:seq) { try { $clip = [Windows.Clipboard]::GetText() } catch {} }   # the clipboard may be busy
  $new = $false
  if ($null -ne $clip) {
    $script:seq = $seq
    if ($clip -match '^\s*(Item Class|Rarity):') { $script:item = $clip; $new = $true; $script:shownAt = Get-Date }
  }
  if ($ui.Hide.IsChecked -and $script:item -and $script:view -eq 'item') {
    if ($win.IsMouseOver) { $script:shownAt = Get-Date }
    elseif (((Get-Date) - $script:shownAt).TotalSeconds -ge 90) { $script:item = ''; Show-Home }
  }
  Invoke-AutoSync
  try { Update-Jobs } catch {}
  try { Update-Live } catch {}
  try { Update-Downloads } catch { Write-Log "downloads: $($_.Exception.Message)" }
  Update-View
  # a copied item is worked out on the engine's thread (Compare, then the price search), so the window keeps answering
  if ($new) { $script:cmpJob = [Lua]::Begin('Compare', $script:item, $script:gen) }
  $j = $script:cmpJob
  if ($j -and $j.Done) {
    $script:cmpJob = $null
    if ($j.Arg -eq $script:item) {
      # an answer for an older character is not kept; then Show-Result works it out again
      if (-not $j.Error -and $j.Gen -eq $script:gen) { $script:cache["$($j.Fn)`n$($j.Arg)"] = $j.Result }
      if ($j.Fn -eq 'Compare' -and -not $j.Error) { $script:cmpJob = [Lua]::Begin('PriceQuery', $j.Arg, $script:gen) }
      else {
        try { if ($j.Error -and $j.Fn -eq 'Compare') { throw $j.Error }; $answer = (Invoke-Engine 'Compare' $script:item); Show-Result $answer; if ($ui.Toast.IsChecked) { Show-Toast $answer }; if ($ui.SoundOn.IsChecked -and (Get-Quick $answer).loud) { [System.Media.SystemSounds]::Exclamation.Play() }; Write-Log "showing item: $(($script:item -split "`n")[2].Trim())" } catch { Write-Log "error: $($_.Exception.Message)"; Show-Message "Something went wrong:`n$($_.Exception.Message)" }
      }
    }
  }
})
$win.Add_Loaded({ $timer.Start() })
# GV_PERF=1: writes slow engine calls and every time the window stopped answering to gearvag.log
if ($env:GV_PERF) {
  $script:beat = [Diagnostics.Stopwatch]::StartNew()
  $perf = New-Object Windows.Threading.DispatcherTimer
  $perf.Interval = [TimeSpan]::FromMilliseconds(100)
  $perf.Add_Tick({
    $gap = $script:beat.ElapsedMilliseconds; $script:beat.Restart()
    if ($gap -ge 400) { Write-Log "perf: window did not answer for $gap ms" }
    $m = $null; while ([Lua]::Slow.TryDequeue([ref]$m)) { Write-Log "perf: $m" }
  })
  $perf.Start()
}
[void]$win.ShowDialog()
$timer.Stop()
