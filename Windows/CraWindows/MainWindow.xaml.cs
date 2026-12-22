using System.Collections.ObjectModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace CraWindows;

/// Cra on Windows, second step: a sidebar with the tabs (one WebView2 each) beside the page.
/// The tab list is a plain in-memory list; CraCore's model is not connected yet.
public partial class MainWindow : Window
{
    private const string StartPage = "https://duckduckgo.com/";

    private readonly ObservableCollection<BrowserTab> _tabs = new();
    private CoreWebView2Environment? _environment;
    private BrowserTab? _current;
    private bool _selecting;

    public MainWindow()
    {
        InitializeComponent();
        TabList.ItemsSource = _tabs;
        Loaded += async (_, _) => await StartAsync();
    }

    private async Task StartAsync()
    {
        try
        {
            // Keep the browser's data in its own folder instead of next to the program.
            var data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CraWindows", "WebView2");
            _environment = await CoreWebView2Environment.CreateAsync(null, data);
            await AddTabAsync(StartPage);
        }
        catch (Exception error)
        {
            MessageBox.Show(
                "The web engine (WebView2) could not start:\n\n" + error.Message,
                "Cra (Windows)", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    // MARK: Tabs

    private async Task AddTabAsync(string? url)
    {
        if (_environment is null) return;

        var tab = new BrowserTab();
        tab.View.Visibility = Visibility.Collapsed;
        ContentHost.Children.Add(tab.View);
        _tabs.Add(tab);
        Select(tab);

        await tab.View.EnsureCoreWebView2Async(_environment);
        var core = tab.View.CoreWebView2;

        core.SourceChanged += (_, _) =>
        {
            tab.Url = core.Source;
            if (tab == _current) ShowAddress(tab);
        };
        core.DocumentTitleChanged += (_, _) =>
        {
            var title = core.DocumentTitle;
            tab.Title = string.IsNullOrWhiteSpace(title) || title == "about:blank" ? "New Tab" : title;
            if (tab == _current) UpdateWindowTitle(tab);
        };
        core.FaviconChanged += (_, _) => LoadIcon(tab);
        core.NavigationCompleted += (_, _) => { if (tab == _current) UpdateButtons(); };
        // A link that wants a new window (target="_blank") becomes a new tab.
        core.NewWindowRequested += (_, e) =>
        {
            e.Handled = true;
            _ = AddTabAsync(e.Uri);
        };

        if (url is null)
        {
            core.Navigate("about:blank");
            AddressBox.Focus();
            AddressBox.SelectAll();
        }
        else
        {
            core.Navigate(url);
        }
    }

    private void Select(BrowserTab tab)
    {
        _current = tab;
        foreach (var t in _tabs)
            t.View.Visibility = t == tab ? Visibility.Visible : Visibility.Collapsed;

        _selecting = true;
        TabList.SelectedItem = tab;
        _selecting = false;

        ShowAddress(tab);
        UpdateWindowTitle(tab);
        UpdateButtons();
    }

    private void Close(BrowserTab tab)
    {
        var index = _tabs.IndexOf(tab);
        if (index < 0) return;

        var wasCurrent = tab == _current;
        if (wasCurrent) _current = null;
        _tabs.Remove(tab);
        ContentHost.Children.Remove(tab.View);
        tab.View.Dispose();

        if (_tabs.Count == 0)
            _ = AddTabAsync(null);
        else if (wasCurrent)
            Select(_tabs[Math.Min(index, _tabs.Count - 1)]);
    }

    private static async void LoadIcon(BrowserTab tab)
    {
        try
        {
            using var stream = await tab.View.CoreWebView2.GetFaviconAsync(CoreWebView2FaviconImageFormat.Png);
            if (stream is null) { tab.Icon = null; return; }
            var image = new BitmapImage();
            image.BeginInit();
            image.CacheOption = BitmapCacheOption.OnLoad;
            image.StreamSource = stream;
            image.EndInit();
            image.Freeze();
            tab.Icon = image;
        }
        catch
        {
            // The tab may have been closed while the icon was loading; nothing to show then.
        }
    }

    // MARK: Chrome

    private void ShowAddress(BrowserTab tab)
    {
        if (AddressBox.IsKeyboardFocused) return;
        AddressBox.Text = tab.Url == "about:blank" ? "" : tab.Url;
    }

    private void UpdateWindowTitle(BrowserTab tab) => Title = $"{tab.Title} - Cra (Windows)";

    private void UpdateButtons()
    {
        var view = _current?.View;
        BackButton.IsEnabled = view?.CoreWebView2 is not null && view.CanGoBack;
        ForwardButton.IsEnabled = view?.CoreWebView2 is not null && view.CanGoForward;
    }

    // MARK: Events

    private void OnTabSelected(object sender, SelectionChangedEventArgs e)
    {
        if (_selecting) return;
        if (TabList.SelectedItem is BrowserTab tab && tab != _current) Select(tab);
    }

    private void OnNewTab(object sender, RoutedEventArgs e) => _ = AddTabAsync(null);

    private void OnCloseTab(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is BrowserTab tab) Close(tab);
        e.Handled = true;
    }

    private void OnBack(object sender, RoutedEventArgs e) { if (_current?.View.CanGoBack == true) _current.View.GoBack(); }
    private void OnForward(object sender, RoutedEventArgs e) { if (_current?.View.CanGoForward == true) _current.View.GoForward(); }
    private void OnReload(object sender, RoutedEventArgs e) => _current?.View.Reload();

    private void OnAddressKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter || _current?.View.CoreWebView2 is null) return;
        var text = AddressBox.Text.Trim();
        if (text.Length == 0) return;
        _current.View.Source = Resolve(text);
        _current.View.Focus();
    }

    // Shortcuts work while the sidebar or the address bar has the focus. A page that has the focus keeps its own keys.
    private void OnWindowKeyDown(object sender, KeyEventArgs e)
    {
        if (Keyboard.Modifiers != ModifierKeys.Control) return;
        switch (e.Key)
        {
            case Key.T: _ = AddTabAsync(null); e.Handled = true; break;
            case Key.W: if (_current is not null) Close(_current); e.Handled = true; break;
            case Key.L: AddressBox.Focus(); AddressBox.SelectAll(); e.Handled = true; break;
        }
    }

    /// An address as typed: a full URL is used as is, something that looks like a host gets https://,
    /// anything else becomes a search.
    private static Uri Resolve(string text)
    {
        if (Uri.TryCreate(text, UriKind.Absolute, out var absolute) &&
            (absolute.Scheme == Uri.UriSchemeHttp || absolute.Scheme == Uri.UriSchemeHttps))
            return absolute;

        if (!text.Contains(' ') && text.Contains('.') &&
            Uri.TryCreate("https://" + text, UriKind.Absolute, out var host))
            return host;

        return new Uri("https://duckduckgo.com/?q=" + Uri.EscapeDataString(text));
    }
}
