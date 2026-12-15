# Encrypted DNS through systemd-resolved: Cloudflare's unfiltered resolver
# over DNS-over-TLS, shared by both hosts and the firejail'd LibreWolf.
#
# Domains = "~." makes the global servers the route for every lookup, so the
# DHCP-pushed servers (NetworkManager on tempest, dhcpcd on orchid) only ever
# answer for their own search domains. The resolved module points
# NetworkManager at resolved itself.
#
# DNSOverTLS is strict: a network that blocks 853 gets no DNS rather than a
# silent plaintext downgrade. The exception is a captive portal: on tempest a
# NetworkManager dispatcher script (hosts/tempest/system/networking.nix) hands
# the link its own DNS back while the portal is up. The same by hand, for
# orchid or a portal NetworkManager fails to detect:
#   resolvectl dnsovertls wlan0 no && resolvectl domain wlan0 '~.'
#   resolvectl revert wlan0
{
  networking.nameservers = [
    "1.1.1.1#cloudflare-dns.com"
    "1.0.0.1#cloudflare-dns.com"
    "2606:4700:4700::1111#cloudflare-dns.com"
    "2606:4700:4700::1001#cloudflare-dns.com"
  ];

  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNSOverTLS = true;
      Domains = ["~."];
      FallbackDNS = [];
      # Cloudflare validates upstream; resolved's own validator is
      # what breaks on odd networks, so it stays off.
      DNSSEC = false;
      # avahi owns mDNS (nssmdns4 in each host's networking.nix), and LLMNR
      # only announces the hostname to whoever shares the wifi.
      MulticastDNS = false;
      LLMNR = false;
    };
  };
}
