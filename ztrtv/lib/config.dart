/// ZTR TV: M3U / Xtream player. Separate app from Smart ZTR (own folder,
/// package, MAC and updates), so a change here never reaches Smart ZTR.
const bool isM3u = true;

const String appTitle = 'ZTR TV';

/// Panel ids. The panel only knows the Smart ZTR ids; ZTR TV devices are told
/// apart by their MAC, which always starts with 02:5A:54.
const String remoteAppId = 'smartztrm3u';
const String subscriptionAppId = 'smartztr';
