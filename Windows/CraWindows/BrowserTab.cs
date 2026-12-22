using System.ComponentModel;
using System.Windows.Media;
using Microsoft.Web.WebView2.Wpf;

namespace CraWindows;

/// One tab: its own WebView2 plus what the sidebar row shows (title, site icon).
/// Cra's real tab model lives in CraCore (Swift); this is the stand-in until the two are connected.
public sealed class BrowserTab : INotifyPropertyChanged
{
    private string _title = "New Tab";
    private ImageSource? _icon;

    public WebView2 View { get; } = new();

    public string Url { get; set; } = "";

    public string Title
    {
        get => _title;
        set { if (_title != value) { _title = value; Raise(nameof(Title)); } }
    }

    public ImageSource? Icon
    {
        get => _icon;
        set { if (!ReferenceEquals(_icon, value)) { _icon = value; Raise(nameof(Icon)); } }
    }

    public event PropertyChangedEventHandler? PropertyChanged;

    private void Raise(string name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}
