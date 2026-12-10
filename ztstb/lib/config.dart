/// Two apps from the same code:
///  - Smart ZTR      : MAG / Stalker portal (MAC address)
///  - Smart ZTR M3U  : M3U / Xtream playlist
/// Built with --dart-define=MODE=m3u for the M3U one.
const bool isM3u = String.fromEnvironment('MODE') == 'm3u';

const String appTitle = isM3u ? 'Smart ZTR M3U' : 'Smart ZTR';

/// App id used for remote playlists / portals on the panel.
const String remoteAppId = isM3u ? 'smartztrm3u' : 'smartztr';

/// Subscriptions (trial + activation) are shared by both apps.
const String subscriptionAppId = 'smartztr';
