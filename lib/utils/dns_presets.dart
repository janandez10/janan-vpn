class DnsPreset {
  const DnsPreset(this.key, this.label, this.ip, this.dohUrl, this.dotHost, {this.note = ''});

  final String key;
  final String label;
  final String ip;
  final String dohUrl;
  final String dotHost;
  final String note;
}

const dnsPresets = [
  DnsPreset('cloudflare', 'Cloudflare', '1.1.1.1', 'https://1.1.1.1/dns-query', 'cloudflare-dns.com'),
  DnsPreset('google', 'Google', '8.8.8.8', 'https://dns.google/dns-query', 'dns.google'),
  DnsPreset('quad9', 'Quad9', '9.9.9.9', 'https://dns.quad9.net/dns-query', 'dns.quad9.net'),
  DnsPreset('adguard', 'AdGuard', '94.140.14.14', 'https://dns.adguard-dns.com/dns-query', 'dns.adguard-dns.com',
      note: 'Also blocks ads at the server'),
  DnsPreset('opendns', 'OpenDNS', '208.67.222.222', 'https://doh.opendns.com/dns-query', 'dns.opendns.com'),
  DnsPreset('custom', 'Custom', '', '', ''),
];

DnsPreset dnsPresetFor(String key) => dnsPresets.firstWhere((p) => p.key == key, orElse: () => dnsPresets.first);

/// A starting set of common ad/tracker domains for the DNS-level blocker.
/// Not exhaustive; covers widely used mobile ad SDKs and web trackers.
const adBlockDomains = [
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com', 'google-analytics.com',
  'googletagmanager.com', 'googletagservices.com', 'adservice.google.com', 'admob.com',
  'ads.yahoo.com', 'adnxs.com', 'adsrvr.org', 'taboola.com', 'outbrain.com',
  'scorecardresearch.com', 'moatads.com', 'criteo.com', 'criteo.net', 'pubmatic.com',
  'rubiconproject.com', 'applovin.com', 'unityads.unity3d.com', 'chartboost.com', 'mopub.com',
  'vungle.com', 'ironsrc.com', 'amazon-adsystem.com', 'bidswitch.net', 'casalemedia.com',
  'openx.net', 'smartadserver.com', 'media.net', 'adsafeprotected.com', 'quantserve.com',
  'mmstat.com', 'umeng.com', 'umengcloud.com', 'growingio.com', 'talkingdata.com',
];
