param(
    [switch]$SelfTestXaml,
    [string]$InitialTarget
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not $SelfTestXaml -and [System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA) {
    $reArgs = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if (-not [string]::IsNullOrWhiteSpace($InitialTarget)) {
        $reArgs += @('-InitialTarget', "`"$InitialTarget`"")
    }
    Start-Process powershell.exe -ArgumentList $reArgs -WindowStyle Normal
    exit 0
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

$PackageDir = $PSScriptRoot
$InstallerPs1 = Join-Path $PackageDir 'Install-A770-Small.ps1'
$ManifestJson = Join-Path $PackageDir 'PACKAGE-MANIFEST.json'
$ChangelogTxt = Join-Path $PackageDir 'docs\CHANGELOG.md'
$OfflineExe   = Join-Path $PackageDir 'preflight\NrOfflineCheck.exe'
$OfflineIn    = Join-Path $PackageDir 'preflight'

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OptiScaler-NR Intel Arc A770 统一管理器 (v0.9.10) | 该项目由安曦和布丁制作完成"
        Width="1200" Height="800" MinWidth="980" MinHeight="680"
        AllowDrop="True"
        WindowStartupLocation="CenterScreen"
        Background="{DynamicResource BgWindow}" Foreground="{DynamicResource TextPrimary}"
        FontFamily="Microsoft YaHei UI, Segoe UI">
    <Window.Resources>
        <!-- Semantic Theme Brushes (Dark Default, switched dynamically) -->
        <SolidColorBrush x:Key="BgWindow" Color="#080B12"/>
        <SolidColorBrush x:Key="BgSidebar" Color="#080B12"/>
        <SolidColorBrush x:Key="BgCanvas" Color="#0C1018"/>
        <SolidColorBrush x:Key="BgCard" Color="#121824"/>
        <SolidColorBrush x:Key="BgInput" Color="#0A0F1A"/>
        <SolidColorBrush x:Key="BgCombo" Color="#121A2A"/>
        <SolidColorBrush x:Key="BgPopup" Color="#111827"/>
        <SolidColorBrush x:Key="BgConsole" Color="#0A0E17"/>
        <SolidColorBrush x:Key="BgNavHover" Color="#111827"/>
        <SolidColorBrush x:Key="BgNavActive" Color="#132338"/>
        <SolidColorBrush x:Key="BorderSubtle" Color="#1A2233"/>
        <SolidColorBrush x:Key="BorderCard" Color="#1E293B"/>
        <SolidColorBrush x:Key="TextPrimary" Color="#F1F5F9"/>
        <SolidColorBrush x:Key="TextSecondary" Color="#94A3B8"/>
        <SolidColorBrush x:Key="TextMuted" Color="#64748B"/>
        <SolidColorBrush x:Key="TextAccent" Color="#38BDF8"/>
        <SolidColorBrush x:Key="TextConsole" Color="#CBD5E1"/>
        <SolidColorBrush x:Key="TextWarn" Color="#FBBF24"/>
        <SolidColorBrush x:Key="TextSuccess" Color="#10B981"/>
        <SolidColorBrush x:Key="BtnBg" Color="#162032"/>
        <SolidColorBrush x:Key="BtnHover" Color="#1E2C43"/>
        <SolidColorBrush x:Key="BtnPressed" Color="#0F172A"/>
        <SolidColorBrush x:Key="AccentBg" Color="#0EA5E9"/>
        <SolidColorBrush x:Key="AccentHover" Color="#38BDF8"/>
        <SolidColorBrush x:Key="AccentPressed" Color="#0284C7"/>
        <SolidColorBrush x:Key="AccentFg" Color="#06121E"/>
        <SolidColorBrush x:Key="BadgeBg" Color="#0C2438"/>
        <SolidColorBrush x:Key="BadgeBorder" Color="#0EA5E9"/>
        <SolidColorBrush x:Key="DangerBg" Color="#3F1D24"/>
        <SolidColorBrush x:Key="DangerBorder" Color="#7F1D1D"/>
        <SolidColorBrush x:Key="DangerFg" Color="#FCA5A5"/>
        <SolidColorBrush x:Key="ScrollThumb" Color="#26354D"/>
        <SolidColorBrush x:Key="TrackOff" Color="#1E293B"/>
        <SolidColorBrush x:Key="TrackBorder" Color="#334155"/>
        <SolidColorBrush x:Key="KnobOff" Color="#94A3B8"/>
        <SolidColorBrush x:Key="ComboItemHoverText" Color="#06121E"/>

        <Style TargetType="TextBlock">
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
        </Style>
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="7"/>
            <Setter Property="MinWidth" Value="7"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="Transparent">
                            <Track Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border Background="{DynamicResource ScrollThumb}" CornerRadius="3.5" Margin="1,2"/>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="Button">
            <Setter Property="Background" Value="{DynamicResource BtnBg}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderCard}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,8"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Name="BtnBd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="BtnBd" Property="Background" Value="{DynamicResource BtnHover}"/>
                                <Setter TargetName="BtnBd" Property="BorderBrush" Value="{DynamicResource AccentBg}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="BtnBd" Property="Background" Value="{DynamicResource BtnPressed}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="AccentBtn" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="{DynamicResource AccentBg}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource AccentHover}"/>
            <Setter Property="Foreground" Value="{DynamicResource AccentFg}"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Name="AccBd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="AccBd" Property="Background" Value="{DynamicResource AccentHover}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="AccBd" Property="Background" Value="{DynamicResource AccentPressed}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DangerBtn" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="{DynamicResource DangerBg}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource DangerBorder}"/>
            <Setter Property="Foreground" Value="{DynamicResource DangerFg}"/>
        </Style>
        <Style TargetType="TextBox">
            <Setter Property="Background" Value="{DynamicResource BgInput}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderCard}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="9,6"/>
            <Setter Property="CaretBrush" Value="{DynamicResource TextAccent}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border Name="TbBd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ScrollViewer Name="PART_ContentHost" Margin="0"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="TbBd" Property="BorderBrush" Value="{DynamicResource AccentBg}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="CompactNumBox" TargetType="TextBox" BasedOn="{StaticResource {x:Type TextBox}}">
            <Setter Property="Padding" Value="4,4"/>
            <Setter Property="HorizontalContentAlignment" Value="Center"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="FontFamily" Value="Consolas"/>
            <Setter Property="FontSize" Value="12"/>
        </Style>
        <Style TargetType="ComboBoxItem">
            <Setter Property="Background" Value="{DynamicResource BgPopup}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="Padding" Value="9,7"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border Name="ItemBd" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="ItemBd" Property="Background" Value="{DynamicResource AccentBg}"/>
                                <Setter Property="Foreground" Value="{DynamicResource ComboItemHoverText}"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="ItemBd" Property="Background" Value="{DynamicResource BgNavActive}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextAccent}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ComboBox">
            <Setter Property="Background" Value="{DynamicResource BgCombo}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="BorderBrush" Value="{DynamicResource BorderCard}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="9,6"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton Name="ToggleBtn" Focusable="False" ClickMode="Press" Foreground="{DynamicResource TextPrimary}"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border Name="CbBd" Background="{DynamicResource BgCombo}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="6" Padding="9,6" TextElement.Foreground="{DynamicResource TextPrimary}">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="18"/>
                                                </Grid.ColumnDefinitions>
                                                <ContentPresenter Grid.Column="0" IsHitTestVisible="False"
                                                                  TextElement.Foreground="{DynamicResource TextPrimary}"
                                                                  Content="{Binding SelectionBoxItem, RelativeSource={RelativeSource AncestorType=ComboBox}}"
                                                                  ContentTemplate="{Binding SelectionBoxItemTemplate, RelativeSource={RelativeSource AncestorType=ComboBox}}"
                                                                  VerticalAlignment="Center" HorizontalAlignment="Left"/>
                                                <TextBlock Grid.Column="1" Text="▾" Foreground="{DynamicResource TextSecondary}" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="11"/>
                                            </Grid>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="CbBd" Property="BorderBrush" Value="{DynamicResource AccentBg}"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <Popup Name="Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Slide">
                                <Border MinWidth="{TemplateBinding ActualWidth}" MaxHeight="260" Background="{DynamicResource BgPopup}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="7" Margin="0,3,0,0">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border Name="Track" Width="34" Height="18" CornerRadius="9" Background="{DynamicResource TrackOff}" BorderBrush="{DynamicResource TrackBorder}" BorderThickness="1" Padding="2" Margin="0,0,8,0">
                                <Ellipse Name="Knob" Width="12" Height="12" Fill="{DynamicResource KnobOff}" HorizontalAlignment="Left"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Track" Property="Background" Value="{DynamicResource AccentBg}"/>
                                <Setter TargetName="Track" Property="BorderBrush" Value="{DynamicResource AccentHover}"/>
                                <Setter TargetName="Knob" Property="Fill" Value="#FFFFFF"/>
                                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ListBoxItem">
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="Padding" Value="10,8"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ListBoxItem">
                        <Border Name="LbBd" Background="Transparent" CornerRadius="6" Padding="{TemplateBinding Padding}" Margin="2">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="LbBd" Property="Background" Value="{DynamicResource BgNavHover}"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="LbBd" Property="Background" Value="{DynamicResource BgNavActive}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextAccent}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="TabControl">
            <Setter Property="Background" Value="{DynamicResource BgCanvas}"/>
            <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="TabStripPlacement" Value="Left"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabControl">
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="86"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <Border Grid.Column="0" Background="{DynamicResource BgSidebar}" BorderBrush="{DynamicResource BorderSubtle}" BorderThickness="0,0,1,0" Padding="8,14">
                                <TabPanel IsItemsHost="True"/>
                            </Border>
                            <Border Grid.Column="1" Background="{DynamicResource BgCanvas}">
                                <ContentPresenter ContentSource="SelectedContent"/>
                            </Border>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="TabItem">
            <Setter Property="Foreground" Value="{DynamicResource TextSecondary}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Padding" Value="4,10"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TabItem">
                        <Border Name="Bd" Background="{TemplateBinding Background}" CornerRadius="10" Margin="0,0,0,8" Padding="{TemplateBinding Padding}">
                            <Grid>
                                <Border Name="ActivePill" Width="3" Height="22" HorizontalAlignment="Left" Margin="-4,0,0,0" CornerRadius="1.5" Background="Transparent"/>
                                <ContentPresenter ContentSource="Header" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgNavHover}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{DynamicResource BgNavActive}"/>
                                <Setter TargetName="ActivePill" Property="Background" Value="{DynamicResource AccentBg}"/>
                                <Setter Property="Foreground" Value="{DynamicResource TextAccent}"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Top Cockpit Header Strip -->
        <Border Grid.Row="0" Background="{DynamicResource BgSidebar}" BorderBrush="{DynamicResource BorderSubtle}" BorderThickness="0,0,0,1" Padding="18,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" Margin="0,0,12,0">
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock Text="OptiScaler-NR Intel Arc A770" FontSize="17.5" FontWeight="Bold" Foreground="{DynamicResource TextPrimary}"/>
                        <Border Background="{DynamicResource BadgeBg}" BorderBrush="{DynamicResource BadgeBorder}" BorderThickness="1" CornerRadius="5" Padding="7,2" Margin="10,0,0,0" VerticalAlignment="Center">
                            <TextBlock Text="v0.9.10" FontSize="11" FontWeight="SemiBold" Foreground="{DynamicResource TextAccent}" FontFamily="Consolas"/>
                        </Border>
                    </StackPanel>
                    <StackPanel Margin="0,4,0,0">
                        <TextBlock Text="该项目由安曦和布丁制作完成" FontSize="11" FontWeight="SemiBold" Foreground="{DynamicResource TextAccent}"/>
                        <TextBlock Text="制作：@布丁/安曦  ·  全程指导：@安曦  ·  资料提供：@灰葉白鸠、@安曦、@CC" FontSize="10.5" Foreground="{DynamicResource TextWarn}" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Border Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="6" Padding="9,5" Margin="0,0,6,0">
                        <TextBlock x:Name="TxtGpuInfo" Text="正在检测显卡与驱动..." FontSize="11" Foreground="{DynamicResource TextSuccess}" FontFamily="Consolas, Microsoft YaHei UI"/>
                    </Border>
                    <Border Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="6" Padding="9,5" Margin="0,0,6,0">
                        <TextBlock x:Name="TxtPkgInfo" Text="包状态: 检测中..." FontSize="11" Foreground="{DynamicResource TextSecondary}" FontFamily="Consolas, Microsoft YaHei UI"/>
                    </Border>
                    <Button x:Name="BtnThemeToggle" Content="☀ 浅色主题" Padding="10,5" FontSize="11.5" ToolTip="切换深色 / 浅色界面主题"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- Main Tabs -->
        <TabControl x:Name="MainTabs" Grid.Row="1">
            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
                        <Path Data="M12,2L4.5,20.29L5.21,21L12,18L18.79,21L19.5,20.29L12,2Z" Stretch="Uniform" Width="19" Height="19" Margin="0,0,0,5" Fill="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                        <TextBlock Text="部署" HorizontalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                    </StackPanel>
                </TabItem.Header>
                <Grid Margin="18">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>

                    <!-- Target Game Card -->
                    <Border Grid.Row="0" Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,12">
                        <StackPanel>
                            <TextBlock Text="1. 选择单机离线 DX12 游戏实际渲染 EXE（不要选启动器；切勿用于带反作弊的网游）" FontSize="13" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,8"/>
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="TxtGamePath" Grid.Column="0" VerticalContentAlignment="Center" FontSize="12.5" ToolTip="支持直接粘贴游戏 EXE 或目录路径"/>
                                <Button x:Name="BtnPickExe" Grid.Column="1" Content="浏览选择 EXE..." Style="{StaticResource AccentBtn}" Margin="8,0,0,0"/>
                                <Button x:Name="BtnRefreshStatus" Grid.Column="2" Content="检测状态" Margin="8,0,0,0"/>
                            </Grid>
                            <TextBlock x:Name="TxtInstallState" Text="当前状态：尚未选择目标游戏目录" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,7,0,0"/>
                        </StackPanel>
                    </Border>

                    <!-- Options Card -->
                    <Border Grid.Row="1" Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,12">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Grid.Row="0" Grid.Column="0" Margin="0,0,10,8">
                                <TextBlock Text="OptiScaler 入口代理 DLL" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,0,0,4"/>
                                <ComboBox x:Name="CmbProxy" SelectedIndex="0">
                                    <ComboBoxItem Content="auto (推荐，按游戏自动选)"/>
                                    <ComboBoxItem Content="dxgi.dll"/>
                                    <ComboBoxItem Content="winmm.dll (燕云/黑神话推荐)"/>
                                    <ComboBoxItem Content="d3d12.dll"/>
                                    <ComboBoxItem Content="version.dll"/>
                                    <ComboBoxItem Content="winhttp.dll"/>
                                    <ComboBoxItem Content="dbghelp.dll"/>
                                    <ComboBoxItem Content="wininet.dll"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Row="0" Grid.Column="1" Margin="0,0,10,8">
                                <TextBlock Text="默认推理分辨率 (IntelInputHeight)" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,0,0,4"/>
                                <ComboBox x:Name="CmbHeight" SelectedIndex="2">
                                    <ComboBoxItem Content="360p (极速/双层)"/>
                                    <ComboBoxItem Content="480p (均衡)"/>
                                    <ComboBoxItem Content="540p (A770 畅玩推荐)"/>
                                    <ComboBoxItem Content="720p (高清晰)"/>
                                    <ComboBoxItem Content="0 (原生渲染分辨率)"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Row="0" Grid.Column="2" Margin="0,0,0,8">
                                <TextBlock Text="伪装挂载模式 (AttachMode)" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,0,0,4"/>
                                <ComboBox x:Name="CmbAttach" SelectedIndex="0">
                                    <ComboBoxItem Content="Enhanced (含 AmdSpoofing.asi)"/>
                                    <ComboBoxItem Content="Builtin (仅内置伪装·黑神话推荐)"/>
                                </ComboBox>
                            </StackPanel>
                            <StackPanel Grid.Row="1" Grid.Column="0" Margin="0,0,10,0">
                                <TextBlock Text="菜单呼出热键 (ShortcutKey)" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,0,0,4"/>
                                <ComboBox x:Name="CmbMenuKey" SelectedIndex="0">
                                    <ComboBoxItem Content="Home (默认)"/>
                                    <ComboBoxItem Content="Insert (老版习惯)"/>
                                </ComboBox>
                            </StackPanel>
                            <CheckBox x:Name="ChkForceRegSpoof" Grid.Row="1" Grid.Column="1" Content="强力 N 卡伪装 (无 DLSS 选项时勾选)" VerticalAlignment="Bottom" Margin="0,0,10,6"/>
                            <CheckBox x:Name="ChkSkipPreflight" Grid.Row="1" Grid.Column="2" Content="跳过安装前预检" VerticalAlignment="Bottom" Margin="0,0,0,6"/>
                        </Grid>
                    </Border>

                    <!-- Action Buttons -->
                    <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,0,0,12">
                        <Button x:Name="BtnInstall" Content="一键安装 / 升级" Style="{StaticResource AccentBtn}" Margin="0,0,8,0"/>
                        <Button x:Name="BtnUninstall" Content="卸载并完整还原" Style="{StaticResource DangerBtn}" Margin="0,0,8,0"/>
                        <Button x:Name="BtnOpenGameDir" Content="打开游戏目录" Margin="0,0,8,0"/>
                        <Button x:Name="BtnCollectLogs" Content="导出诊断日志" Margin="0,0,8,0"/>
                        <Button x:Name="BtnOpenPkgDir" Content="打开本部署包目录"/>
                    </StackPanel>

                    <!-- Log Console -->
                    <TextBox x:Name="TxtLog" Grid.Row="3" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                             Background="{DynamicResource BgConsole}" Foreground="{DynamicResource TextConsole}" BorderBrush="{DynamicResource BorderCard}" FontFamily="Consolas, Microsoft YaHei UI" FontSize="12"/>
                </Grid>
            </TabItem>

            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
                        <Path Data="M4,8H8V4H4M10,20H14V16H10M4,20H8V16H4M4,14H8V10H4M10,14H14V10H10M16,4V8H20V4M10,8H14V4H10M16,14H20V10H16M16,20H20V16H16V20Z" Stretch="Uniform" Width="19" Height="19" Margin="0,0,0,5" Fill="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                        <TextBlock Text="管理" HorizontalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                    </StackPanel>
                </TabItem.Header>
                <Grid Margin="18">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,12">
                        <StackPanel>
                            <TextBlock Text="集中管理通过本管理器部署过的游戏（支持一键定位、切换 Home/Insert 呼出热键、导出日志或完整卸载）：" FontSize="13" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,10"/>
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnRegRefresh" Content="刷新列表" Style="{StaticResource AccentBtn}" Margin="0,0,8,0"/>
                                <Button x:Name="BtnRegLocate" Content="定位到部署页" Margin="0,0,8,0"/>
                                <Button x:Name="BtnRegToggleKey" Content="一键切换热键 (Home↔Insert)" Margin="0,0,8,0"/>
                                <Button x:Name="BtnRegLogs" Content="导出诊断日志" Margin="0,0,8,0"/>
                                <Button x:Name="BtnRegUninstall" Content="卸载选中游戏" Style="{StaticResource DangerBtn}"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>
                    <ListBox x:Name="LstInstalledGames" Grid.Row="1" Background="{DynamicResource BgConsole}" Foreground="{DynamicResource TextPrimary}" BorderBrush="{DynamicResource BorderCard}" FontFamily="Consolas, Microsoft YaHei UI" FontSize="12.5" Padding="6"/>
                    <TextBlock x:Name="TxtRegHint" Grid.Row="2" Text="提示：首次安装或卸载成功后会自动同步到此列表；也可拖放任意游戏 EXE 到窗口任意位置快速部署。" FontSize="12" Foreground="{DynamicResource TextSecondary}" Margin="0,8,0,0"/>
                </Grid>
            </TabItem>

            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
                        <Path Data="M12,1L3,5V11C3,16.55 6.84,21.74 12,23C17.16,21.74 21,16.55 21,11V5L12,1M10,17L6,13L7.41,11.59L10,14.17L16.59,7.58L18,9L10,17Z" Stretch="Uniform" Width="19" Height="19" Margin="0,0,0,5" Fill="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                        <TextBlock Text="自检" HorizontalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                    </StackPanel>
                </TabItem.Header>
                <Grid Margin="18">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,12">
                        <StackPanel>
                            <TextBlock Text="在不修改任何游戏目录的情况下，直接在本机 Intel Arc A770 上实跑 7 帧全链路验证与 SHA-256 校验：" FontSize="13" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,10"/>
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnTestSmall" Content="自检 精简 Small (31块)" Style="{StaticResource AccentBtn}" Margin="0,0,8,0"/>
                                <Button x:Name="BtnTestFull" Content="自检 完整 Full (71块)" Style="{StaticResource AccentBtn}" Margin="0,0,8,0"/>
                                <Button x:Name="BtnVerifyManifest" Content="校验 PACKAGE-MANIFEST SHA-256"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>
                    <TextBox x:Name="TxtDiagLog" Grid.Row="1" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                             Background="{DynamicResource BgConsole}" Foreground="{DynamicResource TextConsole}" BorderBrush="{DynamicResource BorderCard}" FontFamily="Consolas, Microsoft YaHei UI" FontSize="12"/>
                </Grid>
            </TabItem>

            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
                        <Path Data="M21,3H3C1.89,3 1,3.89 1,5V17A2,2 0 0,0 3,19H8V21H16V19H21A2,2 0 0,0 23,17V5C23,3.89 22.1,3 21,3M21,17H3V5H21V17M10,7V15L16,11L10,7Z" Stretch="Uniform" Width="19" Height="19" Margin="0,0,0,5" Fill="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                        <TextBlock Text="捕获" HorizontalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                    </StackPanel>
                </TabItem.Header>
                <Grid Margin="18">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <Border Grid.Row="0" Background="{DynamicResource BgCard}" BorderBrush="{DynamicResource BorderCard}" BorderThickness="1" CornerRadius="10" Padding="14" Margin="0,0,0,12">
                        <StackPanel>
                            <TextBlock Text="外部 WGC 捕获与看视频增强模式（免注入 DLL · 支持网游 / 播放器 / 浏览器）" FontWeight="SemiBold" FontSize="13.5" Foreground="{DynamicResource TextAccent}" Margin="0,0,0,10"/>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="210"/>
                                    <ColumnDefinition Width="12"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="预设模式：" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="{DynamicResource TextSecondary}"/>
                                <ComboBox Grid.Column="1" x:Name="CmbCapPreset" SelectedIndex="0">
                                    <ComboBoxItem Content="3D 动漫 / 手办质感 (AgX·防黑脸)" Tag="3d_anime"/>
                                    <ComboBoxItem Content="2D 日式动漫 (通透赛璐璐·Filmic)" Tag="2d_anime"/>
                                    <ComboBoxItem Content="真实电影 (ACES胶片影院)" Tag="cinema"/>
                                    <ComboBoxItem Content="游戏窗口捕获 (免注入低延迟)" Tag="game"/>
                                </ComboBox>
                                <TextBlock Grid.Column="3" Text="目标窗口：" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="{DynamicResource TextSecondary}"/>
                                <ComboBox Grid.Column="4" x:Name="CmbCapWindows"/>
                                <Button Grid.Column="6" x:Name="BtnCapRefreshWin" Content="刷新窗口"/>
                            </Grid>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="170"/>
                                    <ColumnDefinition Width="12"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="120"/>
                                    <ColumnDefinition Width="12"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="68"/>
                                    <ColumnDefinition Width="12"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="68"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="网络模型：" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="{DynamicResource TextSecondary}"/>
                                <ComboBox Grid.Column="1" x:Name="CmbCapModel" SelectedIndex="1">
                                    <ComboBoxItem Content="Balanced (Small·高帧)" Tag="0"/>
                                    <ComboBoxItem Content="Quality (Full · 71块)" Tag="1"/>
                                </ComboBox>
                                <TextBlock Grid.Column="3" Text="分辨率：" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="{DynamicResource TextSecondary}"/>
                                <ComboBox Grid.Column="4" x:Name="CmbCapHeight" SelectedIndex="1">
                                    <ComboBoxItem Content="720p" Tag="720"/>
                                    <ComboBoxItem Content="540p (推荐)" Tag="540"/>
                                    <ComboBoxItem Content="480p" Tag="480"/>
                                    <ComboBoxItem Content="360p" Tag="360"/>
                                    <ComboBoxItem Content="原生 (0)" Tag="0"/>
                                </ComboBox>
                                <TextBlock Grid.Column="6" Text="负肤质：" VerticalAlignment="Center" Margin="0,0,4,0"/>
                                <TextBox Grid.Column="7" x:Name="TxtCapSkin" Text="-0.45" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="9" Text="肤色提亮：" VerticalAlignment="Center" Margin="0,0,4,0"/>
                                <TextBox Grid.Column="10" x:Name="TxtCapSkinLift" Text="0.35" Style="{StaticResource CompactNumBox}"/>
                            </Grid>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="68"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="曝光EV" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="1" x:Name="TxtCapExposure" Text="0.00" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="3" Text="对比" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="4" x:Name="TxtCapContrast" Text="0.06" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="6" Text="饱和" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="7" x:Name="TxtCapSat" Text="1.08" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="9" Text="鲜艳" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="10" x:Name="TxtCapVib" Text="0.14" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="12" Text="色温K" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="13" x:Name="TxtCapTemp" Text="6500" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="15" Text="阴影" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="16" x:Name="TxtCapShadows" Text="0.00" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="18" Text="高光" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="19" x:Name="TxtCapHighlights" Text="0.00" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="21" Text="锐化" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="22" x:Name="TxtCapSharp" Text="0.20" Style="{StaticResource CompactNumBox}"/>
                            </Grid>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="105"/><ColumnDefinition Width="10"/>
                                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="64"/><ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="MicroAO" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="1" x:Name="TxtCapAo" Text="0.45" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="3" Text="Clarity" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="4" x:Name="TxtCapClarity" Text="0.45" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="6" Text="Bloom" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="7" x:Name="TxtCapBloom" Text="0.28" Style="{StaticResource CompactNumBox}"/>
                                <TextBlock Grid.Column="9" Text="色调曲线" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <ComboBox Grid.Column="10" x:Name="CmbCapToneCurve" SelectedIndex="3">
                                    <ComboBoxItem Content="关闭" Tag="0"/>
                                    <ComboBoxItem Content="ACES" Tag="1"/>
                                    <ComboBoxItem Content="Filmic" Tag="2"/>
                                    <ComboBoxItem Content="AgX" Tag="3"/>
                                </ComboBox>
                                <TextBlock Grid.Column="12" Text="曲线强度" VerticalAlignment="Center" Margin="0,0,5,0"/>
                                <TextBox Grid.Column="13" x:Name="TxtCapCurveStr" Text="0.55" Style="{StaticResource CompactNumBox}"/>
                            </Grid>
                            <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                                <CheckBox x:Name="ChkCapMonitor" Content="整块主显示器捕获" IsChecked="False" Margin="0,0,14,0"/>
                                <CheckBox x:Name="ChkCapReuse" Content="隔帧 NR 提帧" IsChecked="True" Margin="0,0,14,0"/>
                                <CheckBox x:Name="ChkCapFigurine" Content="手办质感套件" IsChecked="True" Margin="0,0,14,0"/>
                                <CheckBox x:Name="ChkCapOverlay" Content="原屏穿透覆盖 (F10)" IsChecked="False"/>
                            </StackPanel>
                            <Grid Margin="0,0,0,8">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="8"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBlock Grid.Column="0" Text="分享码：" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="{DynamicResource TextSecondary}"/>
                                <TextBox Grid.Column="1" x:Name="TxtCapShareCode" VerticalContentAlignment="Center"/>
                                <Button Grid.Column="3" x:Name="BtnCapCopyShare" Content="生成并复制分享码"/>
                                <Button Grid.Column="5" x:Name="BtnCapImportShare" Content="从剪贴板导入"/>
                            </Grid>
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnCapLaunch" Content="启动捕获 / 视频增强" Style="{StaticResource AccentBtn}" Margin="0,0,10,0"/>
                                <Button x:Name="BtnCapApplyLive" Content="实时应用到运行中的窗口" Margin="0,0,12,0"/>
                                <TextBlock Text="快捷键：F7切换4套预设 | F8开关NR | F9对比分屏 | F10叠加 | ESC退出" VerticalAlignment="Center" Foreground="{DynamicResource TextSecondary}" FontSize="11.5"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>
                    <TextBox x:Name="TxtCapHint" Grid.Row="1" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                             Background="{DynamicResource BgConsole}" Foreground="{DynamicResource TextConsole}" BorderBrush="{DynamicResource BorderCard}" FontFamily="Consolas, Microsoft YaHei UI" FontSize="12"
                             Text="说明：&#x0a;1. 看视频模式：先打开 PotPlayer / mpv / Chrome / Edge / B站 窗口，点「刷新窗口」选中后点击「启动捕获 / 视频增强」。&#x0a;2. 游戏捕获模式：适合强反作弊网游或老 DX9/OpenGL/模拟器（无需注入 DLL，请先将游戏设为无边框窗口化）。&#x0a;3. 整块显示器模式：选择「整块主显示器捕获」即可直接对全屏桌面/视频流做增强，建议配合原屏穿透或双屏使用。"/>
                </Grid>
            </TabItem>

            <TabItem>
                <TabItem.Header>
                    <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
                        <Path Data="M14,2H6A2,2 0 0,0 4,4V20A2,2 0 0,0 6,22H18A2,2 0 0,0 20,20V8L14,2M16,18H8V16H16V18M16,14H8V12H16V14M13,9V3.5L18.5,9H13Z" Stretch="Uniform" Width="19" Height="19" Margin="0,0,0,5" Fill="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                        <TextBlock Text="日志" HorizontalAlignment="Center" Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=TabItem}}"/>
                    </StackPanel>
                </TabItem.Header>
                <Grid Margin="18">
                    <TextBox x:Name="TxtChangelog" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                             Background="{DynamicResource BgConsole}" Foreground="{DynamicResource TextConsole}" BorderBrush="{DynamicResource BorderCard}" FontFamily="Microsoft YaHei UI, Consolas" FontSize="12.5"/>
                </Grid>
            </TabItem>
        </TabControl>

        <!-- Bottom Status Bar -->
        <Border Grid.Row="2" Background="{DynamicResource BgSidebar}" BorderBrush="{DynamicResource BorderSubtle}" BorderThickness="0,1,0,0" Padding="20,8">
            <StackPanel>
                <TextBlock Text="提示：进游戏按 Home 或 Insert 键呼出面板；「捕获与视频模式」支持真 AI 神经网络 + 4 套预设调色 | 仅限单机离线 DX12 游戏注入"
                           FontSize="11.5" Foreground="{DynamicResource TextMuted}"/>
                <TextBlock Text="该项目由安曦和布丁制作完成 | 制作：@布丁/安曦 · 全程指导：@安曦 · 资料提供：@灰葉白鸠、@安曦、@CC"
                           FontSize="10.5" Foreground="{DynamicResource TextWarn}" Margin="0,3,0,0"/>
            </StackPanel>
        </Border>
    </Grid>
</Window>
'@

$reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
$win = [Windows.Markup.XamlReader]::Load($reader)

$script:IsLightTheme = $false
function Apply-Theme([bool]$light) {
    $script:IsLightTheme = $light
    $palette = if ($light) {
        @{
            BgWindow='#F1F5F9'; BgSidebar='#FFFFFF'; BgCanvas='#F8FAFC'; BgCard='#FFFFFF'
            BgInput='#FFFFFF'; BgCombo='#F8FAFC'; BgPopup='#FFFFFF'; BgConsole='#F8FAFC'
            BgNavHover='#F1F5F9'; BgNavActive='#E0F2FE'; BorderSubtle='#E2E8F0'; BorderCard='#CBD5E1'
            TextPrimary='#0F172A'; TextSecondary='#475569'; TextMuted='#64748B'; TextAccent='#0284C7'
            TextConsole='#1E293B'; TextWarn='#B45309'; TextSuccess='#059669'
            BtnBg='#FFFFFF'; BtnHover='#F1F5F9'; BtnPressed='#E2E8F0'
            AccentBg='#0284C7'; AccentHover='#0EA5E9'; AccentPressed='#0369A1'; AccentFg='#FFFFFF'
            BadgeBg='#E0F2FE'; BadgeBorder='#0284C7'; DangerBg='#FEE2E2'; DangerBorder='#FCA5A5'; DangerFg='#B91C1C'
            ScrollThumb='#CBD5E1'; TrackOff='#CBD5E1'; TrackBorder='#94A3B8'; KnobOff='#FFFFFF'; ComboItemHoverText='#FFFFFF'
        }
    } else {
        @{
            BgWindow='#080B12'; BgSidebar='#080B12'; BgCanvas='#0C1018'; BgCard='#121824'
            BgInput='#0A0F1A'; BgCombo='#121A2A'; BgPopup='#111827'; BgConsole='#0A0E17'
            BgNavHover='#111827'; BgNavActive='#132338'; BorderSubtle='#1A2233'; BorderCard='#1E293B'
            TextPrimary='#F1F5F9'; TextSecondary='#94A3B8'; TextMuted='#64748B'; TextAccent='#38BDF8'
            TextConsole='#CBD5E1'; TextWarn='#FBBF24'; TextSuccess='#10B981'
            BtnBg='#162032'; BtnHover='#1E2C43'; BtnPressed='#0F172A'
            AccentBg='#0EA5E9'; AccentHover='#38BDF8'; AccentPressed='#0284C7'; AccentFg='#06121E'
            BadgeBg='#0C2438'; BadgeBorder='#0EA5E9'; DangerBg='#3F1D24'; DangerBorder='#7F1D1D'; DangerFg='#FCA5A5'
            ScrollThumb='#26354D'; TrackOff='#1E293B'; TrackBorder='#334155'; KnobOff='#94A3B8'; ComboItemHoverText='#06121E'
        }
    }
    foreach ($k in $palette.Keys) {
        $win.Resources[$k] = [System.Windows.Media.SolidColorBrush]::new(
            [System.Windows.Media.ColorConverter]::ConvertFromString($palette[$k]))
    }
    $btn = $win.FindName('BtnThemeToggle')
    if ($btn) { $btn.Content = if ($light) { '☾ 深色主题' } else { '☀ 浅色主题' } }
    if (-not $SelfTestXaml) {
        try {
            if (-not ('DwmDarkHelper' -as [type])) {
                Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class DwmDarkHelper { [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size); }'
            }
            $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
            if ($hwnd -ne [IntPtr]::Zero) {
                $v = if ($light) { 0 } else { 1 }
                [DwmDarkHelper]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4) | Out-Null
            }
        } catch {}
    }
}

if (-not $SelfTestXaml) {
    $win.Add_SourceInitialized({ Apply-Theme $script:IsLightTheme })
}

if ($SelfTestXaml) {
    Apply-Theme $true
    Apply-Theme $false
    Write-Host 'WPF XAML SelfTest PASS'
    $win.Close()
    exit 0
}

$MainTabs        = $win.FindName('MainTabs')
$BtnThemeToggle  = $win.FindName('BtnThemeToggle')
$BtnThemeToggle.Add_Click({ Apply-Theme (-not $script:IsLightTheme) })
$TxtGpuInfo      = $win.FindName('TxtGpuInfo')
$TxtPkgInfo      = $win.FindName('TxtPkgInfo')
$TxtGamePath     = $win.FindName('TxtGamePath')
$BtnPickExe      = $win.FindName('BtnPickExe')
$BtnRefreshStatus= $win.FindName('BtnRefreshStatus')
$TxtInstallState = $win.FindName('TxtInstallState')
$CmbProxy        = $win.FindName('CmbProxy')
$CmbHeight       = $win.FindName('CmbHeight')
$CmbAttach       = $win.FindName('CmbAttach')
$CmbMenuKey      = $win.FindName('CmbMenuKey')
$ChkForceRegSpoof= $win.FindName('ChkForceRegSpoof')
$ChkSkipPreflight= $win.FindName('ChkSkipPreflight')
$BtnInstall      = $win.FindName('BtnInstall')
$BtnUninstall    = $win.FindName('BtnUninstall')
$BtnOpenGameDir  = $win.FindName('BtnOpenGameDir')
$BtnCollectLogs  = $win.FindName('BtnCollectLogs')
$BtnOpenPkgDir   = $win.FindName('BtnOpenPkgDir')
$TxtLog          = $win.FindName('TxtLog')
$LstInstalledGames = $win.FindName('LstInstalledGames')
$BtnRegRefresh   = $win.FindName('BtnRegRefresh')
$BtnRegLocate    = $win.FindName('BtnRegLocate')
$BtnRegToggleKey = $win.FindName('BtnRegToggleKey')
$BtnRegLogs      = $win.FindName('BtnRegLogs')
$BtnRegUninstall = $win.FindName('BtnRegUninstall')
$TxtRegHint      = $win.FindName('TxtRegHint')
$BtnTestSmall    = $win.FindName('BtnTestSmall')
$BtnTestFull     = $win.FindName('BtnTestFull')
$BtnVerifyManifest = $win.FindName('BtnVerifyManifest')
$TxtDiagLog      = $win.FindName('TxtDiagLog')
$TxtChangelog    = $win.FindName('TxtChangelog')
$CmbCapPreset    = $win.FindName('CmbCapPreset')
$CmbCapWindows   = $win.FindName('CmbCapWindows')
$BtnCapRefreshWin= $win.FindName('BtnCapRefreshWin')
$CmbCapModel     = $win.FindName('CmbCapModel')
$CmbCapHeight    = $win.FindName('CmbCapHeight')
$TxtCapSkin      = $win.FindName('TxtCapSkin')
$TxtCapSkinLift  = $win.FindName('TxtCapSkinLift')
$TxtCapExposure  = $win.FindName('TxtCapExposure')
$TxtCapContrast  = $win.FindName('TxtCapContrast')
$TxtCapSat       = $win.FindName('TxtCapSat')
$TxtCapVib       = $win.FindName('TxtCapVib')
$TxtCapTemp      = $win.FindName('TxtCapTemp')
$TxtCapShadows   = $win.FindName('TxtCapShadows')
$TxtCapHighlights= $win.FindName('TxtCapHighlights')
$TxtCapSharp     = $win.FindName('TxtCapSharp')
$TxtCapAo        = $win.FindName('TxtCapAo')
$TxtCapClarity   = $win.FindName('TxtCapClarity')
$TxtCapBloom     = $win.FindName('TxtCapBloom')
$CmbCapToneCurve = $win.FindName('CmbCapToneCurve')
$TxtCapCurveStr  = $win.FindName('TxtCapCurveStr')
$ChkCapMonitor   = $win.FindName('ChkCapMonitor')
$ChkCapReuse     = $win.FindName('ChkCapReuse')
$ChkCapFigurine  = $win.FindName('ChkCapFigurine')
$ChkCapOverlay   = $win.FindName('ChkCapOverlay')
$TxtCapShareCode = $win.FindName('TxtCapShareCode')
$BtnCapCopyShare = $win.FindName('BtnCapCopyShare')
$BtnCapImportShare=$win.FindName('BtnCapImportShare')
$BtnCapLaunch    = $win.FindName('BtnCapLaunch')
$BtnCapApplyLive = $win.FindName('BtnCapApplyLive')
$TxtCapHint      = $win.FindName('TxtCapHint')

function Append-Box([System.Windows.Controls.TextBox]$box, [string]$line) {
    $box.AppendText($line + "`r`n")
    $box.ScrollToEnd()
}

# Populate hardware & package status
try {
    $gpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'Arc|Intel' } | Select-Object -First 1
    if ($gpu) {
        $TxtGpuInfo.Text = "$($gpu.Name) | 驱动 $($gpu.DriverVersion)"
    } else {
        $TxtGpuInfo.Text = '未检测到 Intel Arc 独显'
        $TxtGpuInfo.Foreground = '#EBCB8B'
    }
} catch {
    $TxtGpuInfo.Text = '显卡检测跳过'
}

if (Test-Path -LiteralPath $ManifestJson) {
    try {
        $mf = Get-Content -LiteralPath $ManifestJson -Raw -Encoding UTF8 | ConvertFrom-Json
        $TxtPkgInfo.Text = "版本: $($mf.version) | Payload: $($mf.file_count) 文件"
    } catch {
        $TxtPkgInfo.Text = '清单解析失败'
    }
}

if (Test-Path -LiteralPath $ChangelogTxt) {
    $TxtChangelog.Text = Get-Content -LiteralPath $ChangelogTxt -Raw -Encoding UTF8
}

function Update-TargetStatus {
    param([switch]$LogDetails)
    $ts = Get-Date -Format 'HH:mm:ss'
    $raw = $TxtGamePath.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($raw)) {
        $TxtInstallState.Text = "当前状态：尚未选择目标游戏目录（检测时间 $ts）"
        $TxtInstallState.Foreground = '#9AA5B8'
        if ($LogDetails) { Append-Box $TxtLog "[$ts] 状态检测：请先输入或选择目标游戏 EXE 或目录。" }
        return
    }
    try {
        $full = [IO.Path]::GetFullPath($raw)
        $isLeaf = Test-Path -LiteralPath $full -PathType Leaf
        $isContainer = Test-Path -LiteralPath $full -PathType Container
        if ($isLeaf) {
            $gdir = Split-Path -Parent $full
        } elseif ($isContainer) {
            $gdir = $full
        } elseif ($full -match '\.exe$') {
            $gdir = Split-Path -Parent $full
        } else {
            $gdir = $full
        }

        if (-not (Test-Path -LiteralPath $gdir -PathType Container)) {
            $TxtInstallState.Text = "当前状态：路径不存在 ($gdir) | 检测时间 $ts"
            $TxtInstallState.Foreground = '#BF616A'
            if ($LogDetails) { Append-Box $TxtLog "[$ts] 状态检测：路径不存在 -> $full" }
            return
        }

        $recPath = Join-Path $gdir 'intel-nr-install.json'
        $rec = $null
        $ver = '未知版本'
        $proxy = '未记录'
        if (Test-Path -LiteralPath $recPath) {
            $rec = Get-Content -LiteralPath $recPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $rec -and $rec.PSObject.Properties['version'] -and -not [string]::IsNullOrWhiteSpace([string]$rec.version)) {
                $ver = [string]$rec.version
            }
            if ($null -ne $rec -and $rec.PSObject.Properties['proxy'] -and -not [string]::IsNullOrWhiteSpace([string]$rec.proxy)) {
                $proxy = [string]$rec.proxy
            }
        }

        $proxyCandidates = @('dxgi.dll','winmm.dll','d3d12.dll','version.dll','winhttp.dll','dbghelp.dll','wininet.dll')
        $foundProxies = @($proxyCandidates | Where-Object { Test-Path -LiteralPath (Join-Path $gdir $_) })
        $iniExists = Test-Path -LiteralPath (Join-Path $gdir 'OptiScaler.ini')
        $hasSmall = Test-Path -LiteralPath (Join-Path $gdir 'nr-intel\small\nrvk_bridge.dll')
        $hasFull  = Test-Path -LiteralPath (Join-Path $gdir 'nr-intel\full\nrvk_bridge.dll')

        $bakRoot = Join-Path $gdir 'intel-nr-backups'
        $bakCount = 0
        if (Test-Path -LiteralPath $bakRoot -PathType Container) {
            $bakCount = @(Get-ChildItem -LiteralPath $bakRoot -Directory -ErrorAction SilentlyContinue).Count
        }

        $models = @()
        if ($hasSmall) { $models += 'Small' }
        if ($hasFull)  { $models += 'Full' }
        $modelDesc = if ($models.Count -gt 0) { $models -join '+' } else { '无' }

        if ($null -ne $rec) {
            $TxtInstallState.Text = "当前状态：已安装 [$ver] | 入口代理: $proxy | 模型: $modelDesc | 检测时间 $ts"
            $TxtInstallState.Foreground = '#A3BE8C'
        } elseif ($iniExists -or $foundProxies.Count -gt 0 -or $hasSmall -or $hasFull) {
            $TxtInstallState.Text = "当前状态：未通过本管理器安装（目录已有 OptiScaler/代理文件）| 目标目录: $gdir | 检测时间 $ts"
            $TxtInstallState.Foreground = '#EBCB8B'
        } else {
            $TxtInstallState.Text = "当前状态：未安装 | 目标目录: $gdir | 检测时间 $ts"
            $TxtInstallState.Foreground = '#EBCB8B'
        }

        if ($LogDetails) {
            $recDesc = if ($null -ne $rec) { "已存在 ($ver)" } else { '不存在' }
            $proxyDesc = if ($foundProxies.Count -gt 0) { $foundProxies -join ', ' } else { '未发现' }
            $iniDesc = if ($iniExists) { '已存在' } else { '不存在' }
            $smallDesc = if ($hasSmall) { '已部署' } else { '未部署' }
            $fullDesc = if ($hasFull) { '已部署' } else { '未部署' }
            Append-Box $TxtLog "[$ts] === 状态检测完成 ==="
            Append-Box $TxtLog "  目标目录: $gdir"
            Append-Box $TxtLog "  安装记录: $recDesc"
            Append-Box $TxtLog "  入口代理: $proxyDesc (记录: $proxy)"
            Append-Box $TxtLog "  配置文件: OptiScaler.ini ($iniDesc)"
            Append-Box $TxtLog "  已部署模型: Small($smallDesc), Full($fullDesc)"
            Append-Box $TxtLog "  历史备份: $bakCount 份"
        }
    } catch {
        $TxtInstallState.Text = "路径无效: $($_.Exception.Message)"
        $TxtInstallState.Foreground = '#BF616A'
        if ($LogDetails) { Append-Box $TxtLog "[$ts] 状态检测异常: $($_.Exception.Message)" }
    }
}

function Get-NeteaseStamp([string]$ExePath) {
    try {
        $vf = Join-Path (Split-Path -Parent $ExePath) 'Built.version'
        if (-not (Test-Path -LiteralPath $vf -PathType Leaf)) { return '' }
        $t = ([IO.File]::ReadAllText($vf)).Trim()
        if ($t -match '^(\d{4})-(\d{2})-(\d{2})/r(\d+)$') {
            return ('{0}{1}{2}r{3:D6}' -f $Matches[1], $Matches[2], $Matches[3], [int]$Matches[4])
        }
    } catch {}
    return ''
}

function Resolve-SmartGameExe([string]$PathIn) {
    $raw = $PathIn.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($raw)) { return $raw }
    try {
        $full = [IO.Path]::GetFullPath($raw)
        $dir = if (Test-Path -LiteralPath $full -PathType Leaf) { Split-Path -Parent $full } else { $full }
        $settingIni = Join-Path $dir 'setting.ini'
        if (Test-Path -LiteralPath $settingIni -PathType Leaf) {
            $installPath = $null
            foreach ($enc in @([System.Text.Encoding]::UTF8, [System.Text.Encoding]::GetEncoding(936))) {
                try {
                    foreach ($ln in [IO.File]::ReadAllLines($settingIni, $enc)) {
                        if ($ln -match '^\s*InstallPath\s*=\s*(.+?)\s*$') {
                            $cand = $Matches[1].Trim('"')
                            if ($cand -and (Test-Path -LiteralPath $cand -PathType Container)) { $installPath = $cand; break }
                        }
                    }
                } catch {}
                if ($installPath) { break }
            }
            if ($installPath) {
                $cands = @(Get-ChildItem -LiteralPath $installPath -Filter '*.exe' -File -Recurse -Depth 5 -ErrorAction SilentlyContinue |
                    Where-Object { ($_.FullName -notmatch '\\(Patch|BinPatch)\\') -and ($_.Length -gt 20MB) -and ($_.BaseName -notmatch 'launcher|unins|crash|report') })
                if ($cands.Count -gt 0) {
                    $best = $cands[0]
                    foreach ($c in $cands) {
                        $sa = Get-NeteaseStamp $best.FullName
                        $sb = Get-NeteaseStamp $c.FullName
                        if ($sb -ne $sa) { if ($sb -gt $sa) { $best = $c } }
                        elseif ($c.Length -gt $best.Length) { $best = $c }
                    }
                    Append-Box $TxtLog "[智能挖掘] 检测到网易启动器 setting.ini，已自动定位真实渲染程序（Built.version 较新）：$($best.FullName)"
                    return $best.FullName
                }
            }
        }
        $leaf = [IO.Path]::GetFileName($full).ToLowerInvariant()
        if ($leaf -eq 'yysls.exe' -or $leaf -eq 'wwm.exe') {
            $parentDir = Split-Path -Parent $dir
            $sib = Join-Path $parentDir (if ((Split-Path -Leaf $dir) -ieq 'Win64r') { "Win64rh\$leaf" } else { "Win64r\$leaf" })
            if (Test-Path -LiteralPath $sib -PathType Leaf) {
                $sCur = Get-NeteaseStamp $full
                $sSib = Get-NeteaseStamp $sib
                if ($sSib -gt $sCur) {
                    Append-Box $TxtLog "[智能纠偏] 同级目录存在更新版本的 $sib (Built.version: $sSib > $sCur)，已自动切换！"
                    return $sib
                }
            }
        }
        return $full
    } catch {
        return $raw
    }
}

function Apply-SelectedGame([string]$SelectedPath) {
    $resolved = Resolve-SmartGameExe $SelectedPath
    $TxtGamePath.Text = $resolved
    $leaf = [IO.Path]::GetFileName($resolved).ToLowerInvariant()
    if ($leaf -eq 'b1-win64-shipping.exe') {
        $CmbAttach.SelectedIndex = 1
        Append-Box $TxtLog '[智能适配] 已识别《黑神话：悟空》渲染程序，自动切换为 Builtin 模式，auto 代理将使用 winmm.dll（请关闭小飞机/RTSS 覆盖层并确保走 DX12）。'
    } elseif ($leaf -in @('yysls.exe','wwm.exe')) {
        Append-Box $TxtLog '[智能适配] 已识别《燕云十六声》，auto 代理将使用 winmm.dll 且自动设 Dxgi=false（请确认游戏内已开启 DX12）。'
    } elseif ($leaf -eq 'htgame.exe') {
        Append-Box $TxtLog '[智能适配] 已识别《异环 (HTGame)》，auto 代理将直接使用 winmm.dll 避开 ACE 对 dxgi.dll 的拦截。'
    } elseif ($leaf -in @('b1.exe','wuthering waves.exe') -or $leaf -match 'launcher') {
        Append-Box $TxtLog "[注意] 你选中的 ($leaf) 可能是启动器而非实际 DX12 渲染程序，请确认选择 Binaries\Win64\*Win64-Shipping.exe 或 Win64rh\yysls.exe。"
    }
    Update-TargetStatus -LogDetails
}

$BtnPickExe.Add_Click({
    $picker = New-Object System.Windows.Forms.OpenFileDialog
    $picker.Title = '选择单机离线 DX12 游戏的实际渲染 EXE（不要选启动器）'
    $picker.Filter = '游戏程序 (*.exe)|*.exe'
    if ($picker.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
        Apply-SelectedGame $picker.FileName
    }
    $picker.Dispose()
})

$onDragOver = {
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $e.Effects = [System.Windows.DragDropEffects]::Copy
    } else {
        $e.Effects = [System.Windows.DragDropEffects]::None
    }
    $e.Handled = $true
}
$onDrop = {
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $files = @($e.Data.GetData([System.Windows.DataFormats]::FileDrop))
        if ($files.Count -gt 0) {
            $MainTabs.SelectedIndex = 0
            Apply-SelectedGame $files[0]
        }
    }
}
$win.Add_PreviewDragOver($onDragOver)
$win.Add_Drop($onDrop)
$TxtGamePath.Add_PreviewDragOver($onDragOver)
$TxtGamePath.Add_Drop($onDrop)

$BtnRefreshStatus.Add_Click({ Update-TargetStatus -LogDetails })

$TxtGamePath.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Return) {
        Update-TargetStatus -LogDetails
    }
})

$BtnOpenPkgDir.Add_Click({ Start-Process explorer.exe $PackageDir })

$BtnOpenGameDir.Add_Click({
    $raw = $TxtGamePath.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $full = [IO.Path]::GetFullPath($raw)
    $gdir = if (Test-Path -LiteralPath $full -PathType Leaf) { Split-Path -Parent $full } else { $full }
    if (Test-Path -LiteralPath $gdir) { Start-Process explorer.exe $gdir }
})

function Run-ScriptCaptured([string[]]$argList, [System.Windows.Controls.TextBox]$box) {
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    try {
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = (@('-NoProfile', '-NonInteractive', '-InputFormat', 'None', '-ExecutionPolicy', 'Bypass', '-File', "`"$InstallerPs1`"") + $argList) -join ' '
        $psi.UseShellExecute = $false
        $psi.EnvironmentVariables['A770_GUI_UTF8'] = '1'
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = $utf8NoBom
        $psi.StandardErrorEncoding = $utf8NoBom
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.StandardInput.Close()
        $errTask = $p.StandardError.ReadToEndAsync()
        $out = $p.StandardOutput.ReadToEnd()
        $err = $errTask.GetAwaiter().GetResult()
        $p.WaitForExit()
        if ($out) { Append-Box $box $out.TrimEnd() }
        if ($err) { Append-Box $box ("[STDERR] " + $err.TrimEnd()) }
        Append-Box $box ("==> 完成，退出码: $($p.ExitCode)")
        return $p.ExitCode
    } finally {
        $win.Cursor = [System.Windows.Input.Cursors]::Arrow
    }
}

$BtnInstall.Add_Click({
    $target = $TxtGamePath.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($target)) {
        [System.Windows.MessageBox]::Show($win, '请先选择目标游戏 EXE 或目录。', '提示', 'OK', 'Information') | Out-Null
        return
    }
    $proxyList = @('auto','dxgi.dll','winmm.dll','d3d12.dll','version.dll','winhttp.dll','dbghelp.dll','wininet.dll')
    $hList = @(360, 480, 540, 720, 0)
    $aList = @('Enhanced', 'Builtin')
    $kList = @('Home', 'Insert')
    $proxy = $proxyList[$CmbProxy.SelectedIndex]
    $height = $hList[$CmbHeight.SelectedIndex]
    $attach = $aList[$CmbAttach.SelectedIndex]
    $menuKey = $kList[$CmbMenuKey.SelectedIndex]
    $forceReg = [bool]$ChkForceRegSpoof.IsChecked
    $skip = [bool]$ChkSkipPreflight.IsChecked

    $msg = "即将安装到：`n$target`n`n代理 DLL：$proxy`n默认分辨率：${height}`n挂载模式：$attach`n呼出热键：$menuKey`n强力伪装：$forceReg`n`n注意：仅限无反作弊的单机离线 DX12 游戏，安装会自动备份已有同名文件。确认继续？"
    if ([System.Windows.MessageBox]::Show($win, $msg, '确认安装', 'YesNo', 'Question') -ne 'Yes') { return }

    Append-Box $TxtLog "=== 开始安装到 $target ==="
    $argsList = @('-GameDir', "`"$target`"", '-ProxyDll', $proxy, '-InputHeight', "$height", '-AttachMode', $attach, '-MenuKey', $menuKey)
    if ($forceReg) { $argsList += '-ForceRegistrySpoof' }
    if ($skip) { $argsList += '-SkipPreflight' }
    Run-ScriptCaptured $argsList $TxtLog | Out-Null
    Update-TargetStatus -LogDetails
    Refresh-InstalledGames
})

$BtnUninstall.Add_Click({
    $target = $TxtGamePath.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($target)) {
        [System.Windows.MessageBox]::Show($win, '请先选择要卸载的游戏 EXE 或目录。', '提示', 'OK', 'Information') | Out-Null
        return
    }
    if ([System.Windows.MessageBox]::Show($win, "确认从 $target 卸载并按备份还原原有文件？", '确认卸载', 'YesNo', 'Warning') -ne 'Yes') { return }
    Append-Box $TxtLog "=== 开始卸载 $target ==="
    Run-ScriptCaptured @('-GameDir', "`"$target`"", '-Uninstall') $TxtLog | Out-Null
    Update-TargetStatus
    Refresh-InstalledGames
})

$BtnCollectLogs.Add_Click({
    $target = $TxtGamePath.Text.Trim().Trim('"')
    if ([string]::IsNullOrWhiteSpace($target)) { return }
    Append-Box $TxtLog "=== 导出诊断日志 ==="
    Run-ScriptCaptured @('-GameDir', "`"$target`"", '-CollectLogs') $TxtLog | Out-Null
})

function Run-OfflineModelCheck([string]$modelName) {
    if (-not (Test-Path -LiteralPath $OfflineExe)) {
        Append-Box $TxtDiagLog "未找到离线自检程序: $OfflineExe"
        return
    }
    $dll = Join-Path $PackageDir "payload\nr-intel\$modelName\nrvk_bridge.dll"
    $mf  = Join-Path $PackageDir "payload\nr-intel\$modelName\manifest"
    $outDir = Join-Path $PackageDir "offline_test_out\gui_$modelName"
    # NrOfflineCheck.exe 只创建 FRESH_OUT 这一级目录，父目录不存在会抛异常并 abort(0xC0000409)，此处先补建父目录
    $outParent = Split-Path -Parent $outDir
    if (-not (Test-Path -LiteralPath $outParent)) { New-Item -ItemType Directory -Force -Path $outParent | Out-Null }
    if (Test-Path -LiteralPath $outDir) { Remove-Item -Recurse -Force $outDir }
    Append-Box $TxtDiagLog "=== 运行本地 A770 7 帧自检 [$modelName] ==="
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    try {
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $OfflineExe
        $psi.Arguments = "`"$dll`" `"$mf`" `"$OfflineIn`" `"$outDir`" 320 320 640 640 0"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.StandardOutputEncoding = $utf8NoBom
        $psi.StandardErrorEncoding = $utf8NoBom
        $p = [System.Diagnostics.Process]::Start($psi)
        $p.StandardInput.Close()
        $errTask = $p.StandardError.ReadToEndAsync()
        $out = $p.StandardOutput.ReadToEnd()
        $err = $errTask.GetAwaiter().GetResult()
        $p.WaitForExit()
        $retires = ([regex]::Matches($out + $err, 'consumer_retire seq=')).Count
        $normal  = ($out + $err) -match 'NORMAL_CLOSE'
        Append-Box $TxtDiagLog ("结果: ExitCode=$($p.ExitCode) | 退休帧=$retires/7 | NORMAL_CLOSE=$normal")
        if ($p.ExitCode -ne 0) { Append-Box $TxtDiagLog ($out + "`r`n" + $err) }
    } finally {
        $win.Cursor = [System.Windows.Input.Cursors]::Arrow
    }
}

$BtnTestSmall.Add_Click({ Run-OfflineModelCheck 'small' })
$BtnTestFull.Add_Click({ Run-OfflineModelCheck 'full' })

$BtnVerifyManifest.Add_Click({
    Append-Box $TxtDiagLog "=== 校验 PACKAGE-MANIFEST.json 全量 SHA-256 ==="
    $mf = Get-Content -LiteralPath $ManifestJson -Raw -Encoding UTF8 | ConvertFrom-Json
    $miss = 0; $bad = 0
    foreach ($f in $mf.files) {
        $relPath = $f.path.Replace('\', '/').TrimStart('/')
        if (-not $relPath.StartsWith('payload/', [StringComparison]::OrdinalIgnoreCase)) {
            $relPath = 'payload/' + $relPath
        }
        $fp = Join-Path $PackageDir ($relPath.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $fp)) { $miss++; continue }
        $h = (Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash
        if ($h -ne $f.sha256) { $bad++ }
    }
    Append-Box $TxtDiagLog "校验完成：总计 $($mf.files.Count) 文件 | 缺失=$miss | 哈希不匹配=$bad"
})

$RegFile = Join-Path $env:LOCALAPPDATA 'IntelNR-A770\installed-games.json'
$script:RegEntries = @()
function Refresh-InstalledGames {
    $LstInstalledGames.Items.Clear()
    $script:RegEntries = @()
    if (-not (Test-Path -LiteralPath $RegFile)) {
        $TxtRegHint.Text = '暂无已部署游戏记录（首次安装成功后会自动记录在此）。'
        return
    }
    try {
        $raw = Get-Content -LiteralPath $RegFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $valid = @()
        foreach ($it in @($raw)) {
            if ($null -ne $it -and $it.gameDir -and (Test-Path -LiteralPath (Join-Path $it.gameDir 'intel-nr-install.json'))) {
                $valid += $it
                $mk = if ($it.PSObject.Properties['menuKey']) { $it.menuKey } else { 'Home' }
                $LstInstalledGames.Items.Add("$($it.exe)  |  $($it.version)  |  代理:$($it.proxy)  |  热键:$mk  |  $($it.gameDir)") | Out-Null
            }
        }
        $script:RegEntries = $valid
        $TxtRegHint.Text = "共 $($valid.Count) 条有效部署记录。"
    } catch {
        $TxtRegHint.Text = "读取安装记录失败: $($_.Exception.Message)"
    }
}
function Get-SelectedRegEntry {
    $idx = $LstInstalledGames.SelectedIndex
    if ($idx -lt 0 -or $idx -ge $script:RegEntries.Count) {
        [System.Windows.MessageBox]::Show($win, '请先在列表中选中一个游戏。', '提示', 'OK', 'Information') | Out-Null
        return $null
    }
    return $script:RegEntries[$idx]
}
$BtnRegRefresh.Add_Click({ Refresh-InstalledGames })
$BtnRegLocate.Add_Click({
    $e = Get-SelectedRegEntry; if (-not $e) { return }
    $TxtGamePath.Text = Join-Path $e.gameDir $e.exe
    $MainTabs.SelectedIndex = 0
    Update-TargetStatus -LogDetails
})
$BtnRegToggleKey.Add_Click({
    $e = Get-SelectedRegEntry; if (-not $e) { return }
    $iniPath = Join-Path $e.gameDir 'OptiScaler.ini'
    if (-not (Test-Path -LiteralPath $iniPath)) { return }
    $txt = [IO.File]::ReadAllText($iniPath)
    $newKey = if ($txt -match '(?im)^\s*ShortcutKey\s*=\s*0x2D') { 'Home' } else { 'Insert' }
    $code = if ($newKey -eq 'Insert') { '0x2D' } else { '0x24' }
    $txt = [regex]::Replace($txt, '(?im)^\s*ShortcutKey\s*=.*$', "ShortcutKey=$code")
    [IO.File]::WriteAllText($iniPath, $txt, [System.Text.UTF8Encoding]::new($false))
    try {
        foreach ($it in $script:RegEntries) {
            if ($it.gameDir -ieq $e.gameDir) {
                if ($it.PSObject.Properties['menuKey']) { $it.menuKey = $newKey }
                else { $it | Add-Member -NotePropertyName menuKey -NotePropertyValue $newKey }
            }
        }
        [IO.File]::WriteAllText($RegFile, (ConvertTo-Json -InputObject $script:RegEntries -Depth 5), [System.Text.UTF8Encoding]::new($false))
    } catch {}
    Refresh-InstalledGames
    $TxtRegHint.Text = "已将 $($e.exe) 的面板热键切换为 $newKey ($code)。"
})
$BtnRegLogs.Add_Click({
    $e = Get-SelectedRegEntry; if (-not $e) { return }
    $MainTabs.SelectedIndex = 0
    Append-Box $TxtLog "=== 导出 $($e.exe) 诊断日志 ==="
    Run-ScriptCaptured @('-GameDir', "`"$($e.gameDir)`"", '-CollectLogs') $TxtLog | Out-Null
})
$BtnRegUninstall.Add_Click({
    $e = Get-SelectedRegEntry; if (-not $e) { return }
    if ([System.Windows.MessageBox]::Show($win, "确认从 $($e.gameDir) 卸载并还原备份？", '确认卸载', 'YesNo', 'Warning') -ne 'Yes') { return }
    $MainTabs.SelectedIndex = 0
    Append-Box $TxtLog "=== 开始卸载 $($e.gameDir) ==="
    Run-ScriptCaptured @('-GameDir', "`"$($e.gameDir)`"", '-Uninstall') $TxtLog | Out-Null
    Refresh-InstalledGames
    Update-TargetStatus
})

function Refresh-CaptureWindows {
    $CmbCapWindows.Items.Clear()
    $procs = Get-Process | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and -not [string]::IsNullOrWhiteSpace($_.MainWindowTitle) } | Sort-Object ProcessName, MainWindowTitle
    foreach ($p in $procs) {
        if ($p.ProcessName -match 'A770-Small-Manager|OptiScaler-NR') { continue }
        $isVid = $p.ProcessName -match 'PotPlayer|mpv|vlc|mpc-hc|chrome|msedge|firefox|bilibili'
        $tag = if ($isVid) { '[视频/网页] ' } else { '' }
        $item = [System.Windows.Controls.ComboBoxItem]::new()
        $item.Content = "$tag$($p.ProcessName) - $($p.MainWindowTitle)"
        $item.Tag = ('0x' + $p.MainWindowHandle.ToInt64().ToString('X'))
        [void]$CmbCapWindows.Items.Add($item)
    }
    if ($CmbCapWindows.Items.Count -gt 0) { $CmbCapWindows.SelectedIndex = 0 }
}
$BtnCapRefreshWin.Add_Click({ Refresh-CaptureWindows })
function Parse-CapDouble([string]$text, [double]$fallback) {
    $v = 0.0
    if ([double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return $fallback
}
function Get-Crc16Ccitt([string]$data) {
    $crc = 0xFFFF
    foreach ($b in [Text.Encoding]::ASCII.GetBytes($data)) {
        $crc = $crc -bxor ($b -shl 8)
        for ($i = 0; $i -lt 8; $i++) {
            if (($crc -band 0x8000) -ne 0) { $crc = (($crc -shl 1) -bxor 0x1021) -band 0xFFFF }
            else { $crc = ($crc -shl 1) -band 0xFFFF }
        }
    }
    return $crc.ToString('X4')
}
function Build-CapShareCode {
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $mtag = if ($CmbCapModel.SelectedItem) { $CmbCapModel.SelectedItem.Tag } else { '1' }
    $tcurve = if ($CmbCapToneCurve.SelectedItem) { $CmbCapToneCurve.SelectedItem.Tag } else { '3' }
    $fe = if ($ChkCapFigurine.IsChecked) { '1' } else { '0' }
    $fr = if ($ChkCapReuse.IsChecked) { '1' } else { '0' }
    $parts = @(
        "tn=$mtag",
        "sk=$((Parse-CapDouble $TxtCapSkin.Text -0.45).ToString('0.00',$inv))",
        "sl=$((Parse-CapDouble $TxtCapSkinLift.Text 0.35).ToString('0.00',$inv))",
        "ev=$((Parse-CapDouble $TxtCapExposure.Text 0.0).ToString('0.00',$inv))",
        "ct=$((Parse-CapDouble $TxtCapContrast.Text 0.06).ToString('0.00',$inv))",
        "sa=$((Parse-CapDouble $TxtCapSat.Text 1.08).ToString('0.00',$inv))",
        "vb=$((Parse-CapDouble $TxtCapVib.Text 0.14).ToString('0.00',$inv))",
        "tk=$((Parse-CapDouble $TxtCapTemp.Text 6500).ToString('0',$inv))",
        "sw=$((Parse-CapDouble $TxtCapShadows.Text 0.0).ToString('0.00',$inv))",
        "hl=$((Parse-CapDouble $TxtCapHighlights.Text 0.0).ToString('0.00',$inv))",
        "sp=$((Parse-CapDouble $TxtCapSharp.Text 0.20).ToString('0.00',$inv))",
        "fr=$fr", "fe=$fe",
        "fao=$((Parse-CapDouble $TxtCapAo.Text 0.45).ToString('0.00',$inv))",
        "fcl=$((Parse-CapDouble $TxtCapClarity.Text 0.45).ToString('0.00',$inv))",
        "fbl=$((Parse-CapDouble $TxtCapBloom.Text 0.28).ToString('0.00',$inv))",
        "ftc=$tcurve",
        "fcs=$((Parse-CapDouble $TxtCapCurveStr.Text 0.55).ToString('0.00',$inv))"
    )
    $body = $parts -join ';'
    return "A770NR1:$body#$(Get-Crc16Ccitt $body)"
}
$CmbCapPreset.Add_SelectionChanged({
    if (-not $CmbCapPreset.SelectedItem) { return }
    $ptag = $CmbCapPreset.SelectedItem.Tag
    if ($ptag -eq '3d_anime') {
        $CmbCapModel.SelectedIndex = 1; $ChkCapFigurine.IsChecked = $true; $ChkCapReuse.IsChecked = $true
        $TxtCapSkin.Text='-0.45'; $TxtCapSkinLift.Text='0.35'; $TxtCapExposure.Text='0.00'; $TxtCapContrast.Text='0.06'
        $TxtCapSat.Text='1.08'; $TxtCapVib.Text='0.14'; $TxtCapTemp.Text='6500'; $TxtCapShadows.Text='0.00'
        $TxtCapHighlights.Text='0.00'; $TxtCapSharp.Text='0.20'; $TxtCapAo.Text='0.45'; $TxtCapClarity.Text='0.45'
        $TxtCapBloom.Text='0.28'; $CmbCapToneCurve.SelectedIndex=3; $TxtCapCurveStr.Text='0.55'
    } elseif ($ptag -eq '2d_anime') {
        $CmbCapModel.SelectedIndex = 1; $ChkCapFigurine.IsChecked = $true; $ChkCapReuse.IsChecked = $true
        $TxtCapSkin.Text='-0.25'; $TxtCapSkinLift.Text='0.25'; $TxtCapExposure.Text='0.05'; $TxtCapContrast.Text='0.04'
        $TxtCapSat.Text='1.12'; $TxtCapVib.Text='0.18'; $TxtCapTemp.Text='6500'; $TxtCapShadows.Text='0.00'
        $TxtCapHighlights.Text='0.05'; $TxtCapSharp.Text='0.25'; $TxtCapAo.Text='0.25'; $TxtCapClarity.Text='0.35'
        $TxtCapBloom.Text='0.32'; $CmbCapToneCurve.SelectedIndex=2; $TxtCapCurveStr.Text='0.40'
    } elseif ($ptag -eq 'cinema') {
        $CmbCapModel.SelectedIndex = 0; $ChkCapFigurine.IsChecked = $true; $ChkCapReuse.IsChecked = $true
        $TxtCapSkin.Text='0.15'; $TxtCapSkinLift.Text='0.12'; $TxtCapExposure.Text='0.00'; $TxtCapContrast.Text='0.10'
        $TxtCapSat.Text='0.96'; $TxtCapVib.Text='0.08'; $TxtCapTemp.Text='6500'; $TxtCapShadows.Text='-0.04'
        $TxtCapHighlights.Text='-0.06'; $TxtCapSharp.Text='0.15'; $TxtCapAo.Text='0.35'; $TxtCapClarity.Text='0.30'
        $TxtCapBloom.Text='0.15'; $CmbCapToneCurve.SelectedIndex=1; $TxtCapCurveStr.Text='0.65'
    } elseif ($ptag -eq 'game') {
        $CmbCapModel.SelectedIndex = 1; $ChkCapFigurine.IsChecked = $false; $ChkCapReuse.IsChecked = $true
        $TxtCapSkin.Text='-0.20'; $TxtCapSkinLift.Text='0.20'; $TxtCapExposure.Text='0.00'; $TxtCapContrast.Text='0.00'
        $TxtCapSat.Text='1.00'; $TxtCapVib.Text='0.00'; $TxtCapTemp.Text='6500'; $TxtCapShadows.Text='0.00'
        $TxtCapHighlights.Text='0.00'; $TxtCapSharp.Text='0.15'; $TxtCapAo.Text='0.00'; $TxtCapClarity.Text='0.00'
        $TxtCapBloom.Text='0.00'; $CmbCapToneCurve.SelectedIndex=0; $TxtCapCurveStr.Text='0.00'
    }
})
$BtnCapCopyShare.Add_Click({
    $sc = Build-CapShareCode
    $TxtCapShareCode.Text = $sc
    [System.Windows.Clipboard]::SetText($sc)
    Append-Box $TxtCapHint "已生成并复制分享码：$sc"
})
$BtnCapImportShare.Add_Click({
    $raw = $TxtCapShareCode.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        try { $raw = ([System.Windows.Clipboard]::GetText()).Trim() } catch {}
    }
    if ($raw -notmatch '^A770NR1:(.+)#([0-9A-Fa-f]{4})$') {
        [System.Windows.MessageBox]::Show($win, '未检测到有效的 A770NR1:...#XXXX 分享码', '提示', 'OK', 'Warning') | Out-Null
        return
    }
    $body = $Matches[1]; $crc = $Matches[2].ToUpperInvariant()
    if ((Get-Crc16Ccitt $body) -ne $crc) {
        [System.Windows.MessageBox]::Show($win, '分享码 CRC 校验失败，请检查是否复制完整', '错误', 'OK', 'Error') | Out-Null
        return
    }
    $TxtCapShareCode.Text = $raw
    foreach ($kv in ($body -split ';')) {
        $p = $kv -split '=', 2; if ($p.Count -ne 2) { continue }
        switch ($p[0]) {
            'tn'  { $CmbCapModel.SelectedIndex = if ($p[1] -eq '0') { 0 } else { 1 } }
            'sk'  { $TxtCapSkin.Text = $p[1] }
            'sl'  { $TxtCapSkinLift.Text = $p[1] }
            'ev'  { $TxtCapExposure.Text = $p[1] }
            'ct'  { $TxtCapContrast.Text = $p[1] }
            'sa'  { $TxtCapSat.Text = $p[1] }
            'vb'  { $TxtCapVib.Text = $p[1] }
            'tk'  { $TxtCapTemp.Text = $p[1] }
            'sw'  { $TxtCapShadows.Text = $p[1] }
            'hl'  { $TxtCapHighlights.Text = $p[1] }
            'sp'  { $TxtCapSharp.Text = $p[1] }
            'fr'  { $ChkCapReuse.IsChecked = ($p[1] -eq '1') }
            'fe'  { $ChkCapFigurine.IsChecked = ($p[1] -eq '1') }
            'fao' { $TxtCapAo.Text = $p[1] }
            'fcl' { $TxtCapClarity.Text = $p[1] }
            'fbl' { $TxtCapBloom.Text = $p[1] }
            'ftc' { $CmbCapToneCurve.SelectedIndex = [Math]::Max(0,[Math]::Min(3,[int]$p[1])) }
            'fcs' { $TxtCapCurveStr.Text = $p[1] }
        }
    }
    Append-Box $TxtCapHint "已导入分享码参数：$raw"
})
function Write-CapLiveIni {
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $ptag = if ($CmbCapPreset.SelectedItem) { $CmbCapPreset.SelectedItem.Tag } else { '3d_anime' }
    $mtag = if ($CmbCapModel.SelectedItem) { $CmbCapModel.SelectedItem.Tag } else { '1' }
    $htag = if ($CmbCapHeight.SelectedItem) { $CmbCapHeight.SelectedItem.Tag } else { '540' }
    $tcurve = if ($CmbCapToneCurve.SelectedItem) { $CmbCapToneCurve.SelectedItem.Tag } else { '3' }
    $lines = @(
        "Preset=$ptag",
        "NetworkModel=$mtag",
        "InputHeight=$htag",
        "FrameReuse=$(if ($ChkCapReuse.IsChecked) {'1'} else {'0'})",
        "SkinStructure=$((Parse-CapDouble $TxtCapSkin.Text -0.45).ToString('0.00',$inv))",
        "SkinLift=$((Parse-CapDouble $TxtCapSkinLift.Text 0.35).ToString('0.00',$inv))",
        "ExposureEv=$((Parse-CapDouble $TxtCapExposure.Text 0.0).ToString('0.00',$inv))",
        "Contrast=$((Parse-CapDouble $TxtCapContrast.Text 0.06).ToString('0.00',$inv))",
        "Saturation=$((Parse-CapDouble $TxtCapSat.Text 1.08).ToString('0.00',$inv))",
        "Vibrance=$((Parse-CapDouble $TxtCapVib.Text 0.14).ToString('0.00',$inv))",
        "TemperatureK=$((Parse-CapDouble $TxtCapTemp.Text 6500).ToString('0',$inv))",
        "Shadows=$((Parse-CapDouble $TxtCapShadows.Text 0.0).ToString('0.00',$inv))",
        "Highlights=$((Parse-CapDouble $TxtCapHighlights.Text 0.0).ToString('0.00',$inv))",
        "Sharpness=$((Parse-CapDouble $TxtCapSharp.Text 0.20).ToString('0.00',$inv))",
        "FigurineEnabled=$(if ($ChkCapFigurine.IsChecked) {'1'} else {'0'})",
        "FigurineAo=$((Parse-CapDouble $TxtCapAo.Text 0.45).ToString('0.00',$inv))",
        "FigurineClarity=$((Parse-CapDouble $TxtCapClarity.Text 0.45).ToString('0.00',$inv))",
        "FigurineBloom=$((Parse-CapDouble $TxtCapBloom.Text 0.28).ToString('0.00',$inv))",
        "FigurineToneCurve=$tcurve",
        "FigurineCurveStrength=$((Parse-CapDouble $TxtCapCurveStr.Text 0.55).ToString('0.00',$inv))",
        "Overlay=$(if ($ChkCapOverlay.IsChecked) {'1'} else {'0'})"
    )
    $iniPath = Join-Path $PackageDir 'capture_live.ini'
    [IO.File]::WriteAllText($iniPath, ($lines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))
    return $iniPath
}
$BtnCapApplyLive.Add_Click({
    $iniPath = Write-CapLiveIni
    Append-Box $TxtCapHint "已实时写入热更新配置：$iniPath (运行中的捕获窗口将在 250ms 内生效)"
})
$BtnCapLaunch.Add_Click({
    $capExe = Join-Path $PackageDir 'OptiScaler-NR-Capture.exe'
    if (-not (Test-Path -LiteralPath $capExe)) {
        [System.Windows.MessageBox]::Show($win, '未找到 OptiScaler-NR-Capture.exe', '错误', 'OK', 'Error') | Out-Null
        return
    }
    Write-CapLiveIni | Out-Null
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $ptag = $CmbCapPreset.SelectedItem.Tag
    $mtag = $CmbCapModel.SelectedItem.Tag
    $htag = $CmbCapHeight.SelectedItem.Tag
    $tcurve = $CmbCapToneCurve.SelectedItem.Tag
    $args = @('--preset', $ptag, '--model', $mtag, '--height', $htag,
              '--reuse', $(if ($ChkCapReuse.IsChecked) {'1'} else {'0'}),
              '--figurine', $(if ($ChkCapFigurine.IsChecked) {'1'} else {'0'}),
              '--skin', (Parse-CapDouble $TxtCapSkin.Text -0.45).ToString('0.00', $inv),
              '--skin-lift', (Parse-CapDouble $TxtCapSkinLift.Text 0.35).ToString('0.00', $inv),
              '--exposure', (Parse-CapDouble $TxtCapExposure.Text 0.0).ToString('0.00', $inv),
              '--contrast', (Parse-CapDouble $TxtCapContrast.Text 0.06).ToString('0.00', $inv),
              '--saturation', (Parse-CapDouble $TxtCapSat.Text 1.08).ToString('0.00', $inv),
              '--vibrance', (Parse-CapDouble $TxtCapVib.Text 0.14).ToString('0.00', $inv),
              '--temp', (Parse-CapDouble $TxtCapTemp.Text 6500).ToString('0', $inv),
              '--sharpness', (Parse-CapDouble $TxtCapSharp.Text 0.20).ToString('0.00', $inv),
              '--tone-curve', $tcurve,
              '--overlay', $(if ($ChkCapOverlay.IsChecked) {'1'} else {'0'}))
    if ($ChkCapMonitor.IsChecked) {
        $args += '--monitor'
    } elseif ($CmbCapWindows.SelectedItem -and $CmbCapWindows.SelectedItem.Tag) {
        $args += @('--hwnd', $CmbCapWindows.SelectedItem.Tag)
    } else {
        $args += '--monitor'
    }
    Start-Process -FilePath $capExe -ArgumentList $args -WorkingDirectory $PackageDir
    Append-Box $TxtCapHint ("已启动捕获/视频增强进程：" + ($args -join ' '))
})
Refresh-CaptureWindows

Refresh-InstalledGames
Append-Box $TxtLog 'OptiScaler-NR Intel Arc A770 管理器已就绪（v0.9.10）。支持直接拖放游戏 EXE 进来！'
if (-not [string]::IsNullOrWhiteSpace($InitialTarget)) {
    Apply-SelectedGame $InitialTarget
}
$win.ShowDialog() | Out-Null
