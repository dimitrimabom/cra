using System.IO;
using System.Windows;
using System.Windows.Input;
using Microsoft.Web.WebView2.Core;

namespace CraWindows;

/// The first Cra window on Windows: an address bar over a WebView2 (the Chromium that Microsoft Edge uses).
/// Nothing from CraCore is wired in yet; this only proves the shell and the engine run.
public partial class MainWindow : Window
{
    private const string StartPage = "https://example.com/";

    public MainWindow()
    {
        InitializeComponent();
        Loaded += async (_, _) => await StartAsync();
    }

    private async Task StartAsync()
    {
        try
        {
            // Keep the browser's data in its own folder instead of next to the program.
            var data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CraWindows", "WebView2");
            var environment = await CoreWebView2Environment.CreateAsync(null, data);
            await Web.EnsureCoreWebView2Async(environment);

            Web.CoreWebView2.SourceChanged += (_, _) => AddressBox.Text = Web.Source?.ToString() ?? "";
            Web.CoreWebView2.NavigationCompleted += (_, _) => UpdateButtons();
            Web.CoreWebView2.DocumentTitleChanged += (_, _) => Title = $"{Web.CoreWebView2.DocumentTitle} - Cra (Windows)";

            Web.Source = new Uri(StartPage);
        }
        catch (Exception error)
        {
            MessageBox.Show(
                "The web engine (WebView2) could not start:\n\n" + error.Message,
                "Cra (Windows)", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private void UpdateButtons()
    {
        BackButton.IsEnabled = Web.CanGoBack;
        ForwardButton.IsEnabled = Web.CanGoForward;
    }

    private void OnBack(object sender, RoutedEventArgs e) { if (Web.CanGoBack) Web.GoBack(); }
    private void OnForward(object sender, RoutedEventArgs e) { if (Web.CanGoForward) Web.GoForward(); }
    private void OnReload(object sender, RoutedEventArgs e) => Web.Reload();

    private void OnAddressKeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Enter) return;
        var text = AddressBox.Text.Trim();
        if (text.Length == 0 || Web.CoreWebView2 is null) return;
        Web.Source = Resolve(text);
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
