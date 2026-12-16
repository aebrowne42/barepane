<#
 The barepane menu in a window. Open it from Start, or with "barepane ui".
 It only shows the menu: the work is done by barepane.ps1, the same as typing the command.
   Ui.ps1 -Preview    look at it on any PC; nothing can be changed
#>
param([switch]$Preview)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

if (-not $Preview) {
    if (-not (Test-Admin)) {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
        return
    }
    try { Assert-BarepaneInstall $root } catch { [void][Windows.MessageBox]::Show("$_", 'barepane'); return }
    if (-not (Test-Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\barepane.lnk")) { Add-BarepaneShortcut $root }
}
. "$PSScriptRoot\Menu.ps1"    # $items
$packs = Read-PackList "$root\config\packs.txt" $items.Name

$w = [Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="barepane" Width="1060" Height="760" MinWidth="720" MinHeight="480" WindowStartupLocation="CenterScreen"
        Background="#000000" Foreground="#F3F3F3" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
      <Rectangle Stroke="#F3F3F3" StrokeThickness="1" Margin="-2" RadiusX="5" RadiusY="5"/>
    </ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#F3F3F3"/><Setter Property="Background" Value="#1F1F1F"/>
      <Setter Property="Padding" Value="12,6"/><Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="#3A3A3A" BorderThickness="1" CornerRadius="4" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#8A8A8A"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#F3F3F3"/><Setter Property="Width" Value="305"/><Setter Property="Margin" Value="0,0,12,2"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <Border x:Name="row" Background="Transparent" CornerRadius="4" Padding="6,5"><DockPanel>
          <Border x:Name="box" Width="18" Height="18" CornerRadius="3" BorderBrush="#9A9A9A" BorderThickness="1" VerticalAlignment="Top" Margin="0,1,10,0">
            <Path x:Name="tick" Data="M3,8 L7,12 L13,4" Stroke="White" StrokeThickness="2" Visibility="Collapsed"/></Border>
          <ContentPresenter/></DockPanel></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="#0078D4"/>
            <Setter TargetName="box" Property="BorderBrush" Value="#0078D4"/><Setter TargetName="tick" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="row" Property="Background" Value="#1A1A1A"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Page" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="12"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Track x:Name="PART_Track" IsDirectionReversed="True">
          <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource Page}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
          <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource Page}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
          <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#6A6A6A" CornerRadius="3" Margin="3,0"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
        </Track></ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="20,16,20,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,12">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <TextBlock Text="Search" VerticalAlignment="Center" Foreground="#B0B0B0" Margin="0,0,8,0"/>
        <TextBox x:Name="Find" Width="220" Padding="6,5" Background="#141414" Foreground="#F3F3F3" CaretBrush="#F3F3F3" BorderBrush="#5A5A5A" AutomationProperties.Name="Search the menu"/>
      </StackPanel>
      <TextBlock Text="Tick what you want, then Apply" FontSize="20" VerticalAlignment="Center"/>
    </DockPanel>
    <WrapPanel x:Name="Packs" Grid.Row="1"/>
    <ScrollViewer Grid.Row="2" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Menu"/></ScrollViewer>
    <TextBox x:Name="Log" Grid.Row="3" Height="130" Margin="0,10,0,10" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
             Background="#0C0C0C" Foreground="#CCCCCC" BorderBrush="#3A3A3A" Padding="8" FontFamily="Consolas" FontSize="12.5" AutomationProperties.Name="Output"/>
    <DockPanel Grid.Row="4">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="Reset" Content="Undo changes"/>
        <Button x:Name="Apply" Content="Apply" Background="#0067B8" MinWidth="150" Margin="0,0,0,8"/>
      </StackPanel>
      <WrapPanel>
        <Button x:Name="Check" Content="Check" ToolTip="Report on apps, settings and telemetry"/>
        <Button x:Name="Cleanup" Content="Clean up" ToolTip="Remove apps that came back and reapply the barepane settings"/>
        <Button x:Name="Trim" Content="Trim updates" ToolTip="Delete replaced Windows Update files"/>
        <Button x:Name="Taskbar" Content="Taskbar settings" ToolTip="Windows Settings: position, size and icons"/>
        <Button x:Name="Start" Content="Start settings" ToolTip="Windows Settings: which sections Start shows"/>
      </WrapPanel>
    </DockPanel>
  </Grid>
</Window>
'@)
$ui = @{}
foreach ($n in 'Find', 'Packs', 'Menu', 'Log', 'Reset', 'Apply', 'Check', 'Cleanup', 'Trim', 'Taskbar', 'Start') { $ui[$n] = $w.FindName($n) }

# Dark title bar
Add-Type -Namespace WB -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);'
$w.Add_SourceInitialized({ $yes = 1; [void][WB.Dwm]::DwmSetWindowAttribute((New-Object Windows.Interop.WindowInteropHelper $w).Handle, 20, [ref]$yes, 4) })

$boxes = [ordered]@{}        # item name -> checkbox
$on = @()                    # items that are on right now
$groups = @()
$queue = New-Object Collections.Queue
$job = $null                 # the barepane.ps1 that is running now

foreach ($g in $items | Group-Object Group) {
    $head = New-Object Windows.Controls.TextBlock -Property @{ Text = $g.Name; FontSize = 15; FontWeight = 'SemiBold'; Margin = '0,12,0,4' }
    $wrap = New-Object Windows.Controls.WrapPanel
    foreach ($i in $g.Group) {
        $text = New-Object Windows.Controls.StackPanel
        [void]$text.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $i.Name }))
        [void]$text.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $i.What; TextWrapping = 'Wrap'; FontSize = 12; Foreground = '#B0B0B0' }))
        $c = New-Object Windows.Controls.CheckBox -Property @{ Content = $text; Tag = "$($i.Name) $($i.What)" }
        [Windows.Automation.AutomationProperties]::SetName($c, "$($i.Name): $($i.What)")
        $c.Add_Click({ Update-Buttons })
        $boxes[$i.Name] = $c
        [void]$wrap.Children.Add($c)
    }
    [void]$ui.Menu.Children.Add($head); [void]$ui.Menu.Children.Add($wrap)
    $groups += @{ Head = $head; Wrap = $wrap }
}
[void]$ui.Packs.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = 'Packs'; Foreground = '#B0B0B0'; Margin = '0,7,10,0' }))
foreach ($p in $packs.Keys) {
    $b = New-Object Windows.Controls.Button -Property @{ Content = $p; Tag = $p; ToolTip = "Ticks $($packs[$p] -join ', ')" }
    $b.Add_Click({ foreach ($n in $packs[[string]$this.Tag]) { $boxes[$n].IsChecked = $true }; Update-Buttons })
    [void]$ui.Packs.Children.Add($b)
}

function Get-Changes {
    @{  enable  = @($boxes.Keys | Where-Object { $boxes[$_].IsChecked -and $script:on -notcontains $_ })
        disable = @($boxes.Keys | Where-Object { -not $boxes[$_].IsChecked -and $script:on -contains $_ }) }
}
function Update-Buttons {
    $busy = [bool]$script:job -or $queue.Count -gt 0
    $ch = Get-Changes
    $say = @(); if ($ch.enable) { $say += "turn on $($ch.enable.Count)" }; if ($ch.disable) { $say += "turn off $($ch.disable.Count)" }
    $ui.Apply.Content = if ($busy) { 'Working...' } elseif ($say) { "Apply: $($say -join ', ')" } else { 'Apply' }
    $ui.Apply.IsEnabled = -not $busy -and -not $Preview -and $say.Count -gt 0
    $ui.Reset.IsEnabled = -not $busy -and $say.Count -gt 0
    foreach ($n in 'Check', 'Cleanup', 'Trim') { $ui[$n].IsEnabled = -not $busy -and -not $Preview }
    $ui.Menu.IsEnabled = $ui.Packs.IsEnabled = -not $busy
}
function Write-Log([string]$Text) { $ui.Log.AppendText("$Text`r`n"); $ui.Log.ScrollToEnd() }

# Work runs in a hidden barepane.ps1, one at a time, with its output copied into the window.
function Add-Work([string]$Arguments, [string]$Say) { $queue.Enqueue(@{ Arguments = $Arguments; Say = $Say }); Update-Buttons }
function Start-NextWork {
    $next = $queue.Dequeue()
    $out = [IO.Path]::GetTempFileName(); $err = [IO.Path]::GetTempFileName()
    $p = Start-Process powershell.exe -PassThru -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\barepane.ps1`" $($next.Arguments)"
    $null = $p.Handle    # without this, ExitCode stays empty
    $script:job = @{ Process = $p; Out = $out; Err = $err; Read = 0; Rest = ''; State = $next.Arguments -eq 'state'; On = @(); Complete = $false }
    if ($next.Say) { Write-Log $next.Say }
}
function Read-Work([bool]$Last) {
    $j = $script:job
    $f = [IO.File]::Open($j.Out, 'Open', 'Read', 'ReadWrite')
    try { [void]$f.Seek($j.Read, 'Begin'); $text = (New-Object IO.StreamReader $f).ReadToEnd(); $j.Read = $f.Length } finally { $f.Close() }
    $lines = ($j.Rest + $text) -split "\r\n|\r|\n"
    $j.Rest = if ($Last) { '' } else { $lines[-1] }
    if (-not $Last) { $lines = @($lines | Select-Object -SkipLast 1) }
    foreach ($l in $lines) {
        if ($j.State) { if ($l -match '^on (\S+)$') { $j.On += $Matches[1] } elseif ($l -eq 'state done') { $j.Complete = $true }; continue }
        if ($l -match '[A-Za-z]{2}' -and $l -notmatch '\d\s*[KMG]?B\s*/\s') { Write-Log $l.TrimEnd() }    # skips winget's progress bars
    }
}
function Complete-Work {
    $j = $script:job
    Read-Work $true
    $problem = (Get-Content $j.Err -Raw)
    if ($problem) { Write-Log $problem.Trim() }
    if ($j.State -and $j.Complete) {
        $script:on = @($j.On)
        foreach ($n in $boxes.Keys) { $boxes[$n].IsChecked = $script:on -contains $n }
        Write-Log "Ready. $($script:on.Count) of $($boxes.Count) are on."
    }
    elseif ($j.State) { Write-Log "Couldn't read what is on. Close this window and try 'barepane list'." }
    elseif ($j.Process.ExitCode) { Write-Log 'Finished, but something failed. See above.' }
    Remove-Item $j.Out, $j.Err -ErrorAction SilentlyContinue
    $script:job = $null
}
$timer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(400) }
$timer.Add_Tick({
    try {
        if ($script:job) { if ($script:job.Process.HasExited) { Complete-Work; Update-Buttons } else { Read-Work $false } }
        if (-not $script:job -and $queue.Count) { Start-NextWork; Update-Buttons }
    } catch { Write-Log "Error: $_"; $script:job = $null; $queue.Clear(); Update-Buttons }
})

$ui.Apply.Add_Click({
    $ch = Get-Changes
    if ($ch.disable) { Add-Work "disable $($ch.disable -join ' ')" "Turning off: $($ch.disable -join ', ')" }
    if ($ch.enable) { Add-Work "enable $($ch.enable -join ' ')" "Turning on: $($ch.enable -join ', ')" }
    Add-Work 'state' 'Checking what is on...'
})
$ui.Reset.Add_Click({ foreach ($n in $boxes.Keys) { $boxes[$n].IsChecked = $script:on -contains $n }; Update-Buttons })
$ui.Check.Add_Click({ Add-Work 'check' 'Checking...' })
$ui.Cleanup.Add_Click({ Add-Work 'cleanup' 'Cleaning up...'; Add-Work 'state' 'Checking what is on...' })
$ui.Trim.Add_Click({ Add-Work 'trim' 'Trimming. This can take several minutes...' })
$ui.Taskbar.Add_Click({ Start-Process 'ms-settings:taskbar' })
$ui.Start.Add_Click({ Start-Process 'ms-settings:personalization-start' })
$ui.Find.Add_TextChanged({
    $q = $ui.Find.Text.Trim()
    foreach ($c in $boxes.Values) { $c.Visibility = if ($c.Tag.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { 'Visible' } else { 'Collapsed' } }
    foreach ($g in $groups) {
        $g.Head.Visibility = if (@($g.Wrap.Children | Where-Object { $_.Visibility -eq 'Visible' })) { 'Visible' } else { 'Collapsed' }
    }
})
$w.Add_Closing({
    $left = @($queue | Where-Object { $_.Arguments -ne 'state' })
    if ($left -or ($script:job -and -not $script:job.State)) { $_.Cancel = $true; Write-Log 'Still working. Close this window when it has finished.' }
})

if ($Preview) { Write-Log 'Preview: nothing on this PC can be changed.'; Update-Buttons }
else { Add-Work 'state' 'Checking what is on...'; $timer.Start() }
[void]$w.ShowDialog()
$timer.Stop()
