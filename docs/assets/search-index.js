(function () {
  const isFa = document.documentElement.getAttribute('lang') === 'fa';

  const EN = [
    { title: 'Getting Started & Overview', desc: 'First-time guide, menu map, and which tool to pick.', href: 'index.html', tags: 'home start guide overview menu platform' },
    { title: 'Internet Diagnostics', desc: 'Automated network tests and AI-ready diagnostic report.', href: 'diagnostics.html#internet-diagnostics', tags: 'dns hijacking ipv4 ipv6 tls website cdn social protocol packet loss' },
    { title: 'IP info', desc: 'Public IP, ASN, purity score, split-routing, DNS leak, whois.', href: 'diagnostics.html#ip-info', tags: 'tor proxy datacenter geolocation cloudflare ping rdap' },
    { title: 'Domains', desc: 'Check reachability of popular websites with custom presets.', href: 'domains-dns.html#domains', tags: 'domain checker top domains presets' },
    { title: 'DNS Latency Test', desc: 'Measure latency and availability of DNS providers.', href: 'domains-dns.html#dns', tags: 'dns scanner custom server sort' },
    { title: 'DNS Hunter', desc: 'Find clean Iranian ISP/datacenter DNS resolvers.', href: 'domains-dns.html#hunter', tags: 'unpoisoned twitter youtube secure dns doh dot cidr' },
    { title: 'Edge Scan vs. CDN Scan', desc: 'Key differences: simulated vs. real Xray config tests.', href: 'edge-vs-cdn.html#comparison', tags: 'difference fast accurate concurrency real delay' },
    { title: 'Edge IP Scanner', desc: 'Fast TLS/HTTPS edge IP scanner and its settings.', href: 'edge-vs-cdn.html#edge', tags: 'cloudflare vercel fastly sni port timeout workers download ulimit' },
    { title: 'CDN Config Scan', desc: 'Accurate Xray-core CDN scanner, JSON guide, and settings.', href: 'edge-vs-cdn.html#cdn', tags: 'xray v2rayng fragment mux parallel base port test url android desktop' },
    { title: 'Masque Scout', desc: 'H3/H2 (legacy Aether) and SNI upload scanner (Patterniha 15 MB tip).', href: 'masque-scout.html', tags: 'aether patterniha 15mb 5mb upload speed quic h3 h2 gateway cloudflare trace' },
    { title: 'Akamai Scanner', desc: 'Fast TCP port scanner built for Shir o Khorshid Psiphon client.', href: 'akamai.html', tags: 'psiphon shir o khorshid war tcp port timeout workers' },
    { title: 'SNI Check (SNI Spoof Check)', desc: 'Verify SNI spoofing ports and /cdn-cgi/trace IP match.', href: 'patt.html#sni-check', tags: 'patt spoof ports timeout retries concurrency manual ip' },
    { title: "Patt's Cloudflare Fix", desc: 'Convert VLESS TLS+WS/xHTTP links into optimized Xray JSON.', href: 'patt.html#cloudflare-fix', tags: 'patt cloudflare fragment finalmask fingerprint alpn cipher suites dns' },
    { title: 'Add ECH', desc: 'Add Encrypted Client Hello, FakeDNS, and routing to configs.', href: 'patt.html#add-ech', tags: 'patt ech utls fingerprint alpn domestic dns doh allow insecure' },
    { title: 'VLESS Config Modifier', desc: 'Bulk-replace server IP across VLESS links using ranges/CIDR.', href: 'config-tools.html#vless', tags: 'vless bulk ip range cidr' },
    { title: 'Chain (Multi-Hop)', desc: 'Combine 2+ proxy links or JSONs into a multi-hop Xray config.', href: 'config-tools.html#chain', tags: 'entry exit intermediate hops socks http port' },
    { title: 'Load Balancer', desc: 'Merge proxies into a leastPing / roundRobin / random Xray config.', href: 'config-tools.html#load-balancer', tags: 'observatory probe url interval concurrency remarks socks http' },
    { title: 'Netlify Config Generator', desc: 'Generate VLESS xHTTP links from SNI × IP combinations.', href: 'config-tools.html#netlify', tags: 'netlify uuid path domain xhttp extra' },
    { title: 'SMS Encoder (Android only)', desc: 'Encode English configs into Persian characters for SMS.', href: 'sms-about.html#sms', tags: 'android sms encode decode persian' },
    { title: 'About', desc: 'Version info and project GitHub repository links.', href: 'sms-about.html#about', tags: 'version github license updates' },
  ];

  const FA = [
    { title: 'شروع سریع و معرفی کلی', desc: 'راهنمای کاربران جدید، نقشه منو و انتخاب ابزار مناسب.', href: 'index.html', tags: 'شروع راهنما معرفی منو پلتفرم' },
    { title: 'عیب‌یابی اینترنت (Internet Diagnostics)', desc: 'آزمایش‌های خودکار شبکه و گزارش آماده برای تحلیل با هوش مصنوعی.', href: 'diagnostics.html#internet-diagnostics', tags: 'dns hijacking ipv4 ipv6 tls packet loss گزارش ai' },
    { title: 'اطلاعات IP (IP info)', desc: 'IP عمومی، ASN، امتیاز خلوص، split-routing، نشت DNS و whois.', href: 'diagnostics.html#ip-info', tags: 'tor proxy datacenter موقعیت cloudflare ping rdap' },
    { title: 'بررسی دامنه‌ها (Domains)', desc: 'بررسی در دسترس بودن وب‌سایت‌های محبوب با preset و دامنه دلخواه.', href: 'domains-dns.html#domains', tags: 'دامنه وب‌سایت preset' },
    { title: 'تست تأخیر DNS', desc: 'سنجش سرعت و در دسترس بودن سرویس‌دهندگان DNS.', href: 'domains-dns.html#dns', tags: 'dns سرور سفارشی مرتب‌سازی' },
    { title: 'DNS Hunter', desc: 'پیدا کردن DNSهای تمیز و بدون دستکاری در دیتاسنترهای ایرانی.', href: 'domains-dns.html#hunter', tags: 'dns تمیز توییتر یوتیوب secure dns cidr' },
    { title: 'مقایسه Edge Scan و CDN Scan', desc: 'تفاوت تست شبیه‌سازی‌شده (سریع) و تست واقعی با هسته Xray (دقیق).', href: 'edge-vs-cdn.html#comparison', tags: 'تفاوت مقایسه سریع دقیق real delay' },
    { title: 'اسکنر Edge IP', desc: 'اسکن سریع آی‌پی‌های لبه CDN با TLS/HTTPS و توضیح تنظیمات.', href: 'edge-vs-cdn.html#edge', tags: 'cloudflare vercel fastly sni port timeout workers ulimit' },
    { title: 'اسکنر CDN Config (با Xray)', desc: 'اسکن دقیق با کانفیگ JSON واقعی، راهنمای خروجی v2rayNG و تنظیمات.', href: 'edge-vs-cdn.html#cdn', tags: 'xray v2rayng fragment mux parallel base port test url' },
    { title: 'Masque Scout', desc: 'توضیح H3/H2 (اِتر) و اسکن SNI با تست آپلود (توصیه ۱۵ مگابایت Patterniha).', href: 'masque-scout.html', tags: 'aether اتر patterniha 15mb 5mb آپلود sni h3 h2' },
    { title: 'اسکنر Akamai', desc: 'اسکن سریع پورت TCP ساخته شده برای کلاینت سایفون شیر و خورشید.', href: 'akamai.html', tags: 'akamai سایفون شیر و خورشید psiphon tcp port timeout workers' },
    { title: 'بررسی SNI (SNI Check)', desc: 'تست پورت‌های HTTPS و بررسی تطابق IP خروجی از /cdn-cgi/trace.', href: 'patt.html#sni-check', tags: 'patt sni spoof timeout retries concurrency manual ip' },
    { title: "Patt's Cloudflare Fix", desc: 'تبدیل لینک VLESS TLS+WS/xHTTP به کانفیگ بهینه Xray JSON.', href: 'patt.html#cloudflare-fix', tags: 'patt cloudflare fragment finalmask fingerprint alpn cipher suites' },
    { title: 'افزودن ECH (Add ECH)', desc: 'افزودن Encrypted Client Hello، FakeDNS و قوانین مسیریابی به کانفیگ.', href: 'patt.html#add-ech', tags: 'patt ech utls fingerprint alpn domestic dns allow insecure' },
    { title: 'ویرایشگر VLESS', desc: 'جایگزینی دسته‌جمعی IP در لینک‌های VLESS با لیست یا رنج CIDR.', href: 'config-tools.html#vless', tags: 'vless ip range cidr دسته‌جمعی' },
    { title: 'زنجیره (Chain)', desc: 'ترکیب دو یا چند کانفیگ در یک پروفایل چند-هاپ Xray JSON.', href: 'config-tools.html#chain', tags: 'multi-hop entry exit socks http' },
    { title: 'توزیع بار (Load Balancer)', desc: 'ادغام کانفیگ‌ها با بررسی سلامت و استراتژی leastPing و سایر حالت‌ها.', href: 'config-tools.html#load-balancer', tags: 'observatory probe url interval leastping roundrobin random' },
    { title: 'مولد Netlify', desc: 'تولید دسته‌جمعی لینک‌های VLESS xHTTP از ترکیب SNI و IP.', href: 'config-tools.html#netlify', tags: 'netlify uuid path domain xhttp' },
    { title: 'رمزگذار پیامک (فقط اندروید)', desc: 'تبدیل متن انگلیسی کانفیگ به کاراکترهای فارسی برای ارسال پیامکی.', href: 'sms-about.html#sms', tags: 'اندروید پیامک رمزگذاری رمزگشایی' },
    { title: 'درباره برنامه (About)', desc: 'نسخه برنامه و لینک صفحه GitHub پروژه.', href: 'sms-about.html#about', tags: 'نسخه گیت‌هاب' },
  ];

  window.DOC_SEARCH_INDEX = isFa ? FA : EN;
})();
