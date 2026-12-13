/// Curated Cloudflare CDN domain presets for Aether's `--masque-sni` parameter.
class MasqueSniPresets {
  // ── Aether Built-in SNI Pool (from Aether aether/src/sni.rs & consts.rs) ────
  static const List<String> aetherPool = [
    'www.cloudflare.com',
    'cdnjs.cloudflare.com',
    'imagedelivery.net',
    'static.cloudflareinsights.com',
    'developers.cloudflare.com',
    'blog.cloudflare.com',
    'speed.cloudflare.com',
    'dash.cloudflare.com',
    'cloudflareaccess.com',
    'consumer-masque.cloudflareclient.com',
  ];

  // ── Popular Domains Behind Cloudflare CDN ──────────────────────────────────
  static const List<String> popularCloudflareDomains = [
    // Cloudflare infrastructure & properties
    'www.cloudflare.com',
    'cdnjs.cloudflare.com',
    'imagedelivery.net',
    'static.cloudflareinsights.com',
    'developers.cloudflare.com',
    'blog.cloudflare.com',
    'speed.cloudflare.com',
    'dash.cloudflare.com',
    'cloudflare.com',
    'community.cloudflare.com',
    'support.cloudflare.com',
    'cloudflare-dns.com',
    'one.one.one.one',
    'workers.dev',
    'pages.dev',

    // Major web services & CDNs behind Cloudflare
    'chatgpt.com',
    'discord.com',
    'unpkg.com',
    'hcaptcha.com',
    'www.hcaptcha.com',
    'npmjs.com',
    'registry.npmjs.org',
    'cdnjs.com',
    'medium.com',
    'codepen.io',
    'canva.com',
    'notion.so',
    'udemy.com',
    'coursera.org',
    'shopify.com',
    'gitlab.com',
    'digitalocean.com',
    'namecheap.com',
    'archive.org',
    'patreon.com',
    'substack.com',
    'dribbble.com',
    'figma.com',
    'supabase.com',
    'sentry.io',
    'hashicorp.com',
    'grafana.com',
    'goodreads.com',
    'yelp.com',
    'glassdoor.com',
    'crunchbase.com',
    'producthunt.com',
    'chess.com',
    'sciencedirect.com',
    'www.speedtest.net',
    'jsdelivr.com',
    'nodejs.org',
    'creativecommons.org',
    'phpbb.com',
    'coingecko.com',
    'coinmarketcap.com',
    'tradingview.com',
    'okx.com',
    'kucoin.com',
    'kraken.com',
    'upwork.com',
    'fiverr.com',
    'quizlet.com',
    'khanacademy.org',
    'stackoverflow.com',
    'stackexchange.com',
  ];

  // ── Text Presets ────────────────────────────────────────────────────────────

  /// Aether's built-in SNI pool (fast check)
  static String get aetherPoolPresetText {
    final buffer = StringBuffer();
    buffer.writeln('# Aether Default MASQUE SNI Pool');
    for (final domain in aetherPool) {
      buffer.writeln(domain);
    }
    return buffer.toString();
  }

  /// Popular Cloudflare-proxied domains
  static String get popularPresetText {
    final buffer = StringBuffer();
    buffer.writeln('# Popular Cloudflare CDN Domains');
    for (final domain in popularCloudflareDomains) {
      buffer.writeln(domain);
    }
    return buffer.toString();
  }

  /// Combined deduplicated preset list
  static String get allPresetsText {
    final seen = <String>{};
    final buffer = StringBuffer();
    buffer.writeln('# Aether Default SNI Pool');
    for (final domain in aetherPool) {
      if (seen.add(domain)) {
        buffer.writeln(domain);
      }
    }
    buffer.writeln('');
    buffer.writeln('# Popular Cloudflare CDN Domains');
    for (final domain in popularCloudflareDomains) {
      if (seen.add(domain)) {
        buffer.writeln(domain);
      }
    }
    return buffer.toString();
  }
}
