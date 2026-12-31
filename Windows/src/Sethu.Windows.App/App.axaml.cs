using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;
using Avalonia.Platform;
using Avalonia.Threading;
using Sethu.Windows.Core.Protocol;

namespace Sethu.Windows;

public partial class App : Application
{
    private TrayIcon? _trayIcon;

    public override void Initialize()
    {
        AvaloniaXamlLoader.Load(this);
        ThemeManager.Apply(this, new UserPreferences());
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var window = new MainWindow();
            desktop.MainWindow = window;
            SetupTray(desktop, window);
        }
        base.OnFrameworkInitializationCompleted();
    }

    private void SetupTray(IClassicDesktopStyleApplicationLifetime desktop, MainWindow window)
    {
        try
        {
            var icon = new WindowIcon(AssetLoader.Open(new Uri("avares://Sethu/Assets/sethu.png")));
            var tray = new TrayIcon
            {
                Icon = icon,
                ToolTipText = $"Sethu · {SethuProtocolV1.Identifier}",
                IsVisible = true
            };
            var menu = new NativeMenu();
            var open = new NativeMenuItem("Open Sethu");
            open.Click += (_, _) => Dispatcher.UIThread.Post(() =>
            {
                window.WindowState = WindowState.Normal;
                window.Show();
                window.Activate();
            });
            var scan = new NativeMenuItem("Scan Document with Phone");
            scan.Click += (_, _) => Dispatcher.UIThread.Post(() => window.ScanDocumentFromTray());
            var lockVault = new NativeMenuItem("Lock Private Vault");
            lockVault.Click += (_, _) => Dispatcher.UIThread.Post(() => window.LockPrivateVaultFromTray());
            var quit = new NativeMenuItem("Quit Sethu");
            quit.Click += (_, _) => Dispatcher.UIThread.Post(() => desktop.Shutdown());
            menu.Items.Add(open);
            menu.Items.Add(scan);
            menu.Items.Add(lockVault);
            menu.Items.Add(new NativeMenuItemSeparator());
            menu.Items.Add(quit);
            tray.Menu = menu;
            tray.Clicked += (_, _) => Dispatcher.UIThread.Post(() =>
            {
                window.WindowState = WindowState.Normal;
                window.Show();
                window.Activate();
            });
            _trayIcon = tray;
            TrayIcon.SetIcons(this, new TrayIcons { tray });
        }
        catch
        {
            // Tray icon is optional (e.g., headless/CI or platforms without tray).
        }
    }
}
