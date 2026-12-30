{
  config,
  lib,
  pkgs,
  ...
}: let
  # Local development stack: every name below is served by the reverse proxy
  # running on this machine, so the `*.dscovr.test` domain works offline.
  devDomain = "dscovr.test";

  # Product surfaces.
  devServices = [
    "admin"
    "api"
    "app"
    "experiment"
    "tak"
    "teams"
  ];

  # Per-tenant workspaces exercised against the local stack.
  devWorkspaces = [
    "acea"
    "alotofpeoplenrt"
    "alotofpeopletcb"
    "bofrost"
    "complexcasenrt"
    "sole24ore"
    "workspace-turco-meccanico-dominio"
    "workspace0tcb"
    "workspace1basenrt"
    "workspace1tcb"
    "workspace2nrt"
    "workspace2tcb"
    "workspace3tcb"
    "workspace4tcb"
    "workspace5nrt"
    "workspace5tcb"
    "workspace6nrt"
    "workspace7communicationnrt"
    "workspace8nrt"
    "workspace9nrt"
  ];

  devHosts =
    [devDomain]
    ++ map (sub: "${sub}.${devDomain}") (devServices ++ devWorkspaces);
in {
  # Regdomain for the hotspot's 5 GHz AP (see the hotspot profile below).
  # Ch 36 is non-DFS across the EU, so IT stays valid on the road there.
  hardware.wirelessRegulatoryDatabase = true;
  boot.extraModprobeConfig = ''
    options cfg80211 ieee80211_regdom="IT"
  '';

  # LocalSend — AirDrop-style LAN file sharing. openFirewall handles TCP+UDP 53317.
  programs.localsend = {
    enable = true;
    openFirewall = true;
  };

  # Resolve `*.local` (e.g. the installer ISO at nixos.local). Lookup only:
  # publishing stays off, so tempest doesn't announce itself on public wifi.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };

  networking = {
    hostName = "tempest";
    hostId = "856ff057";

    networkmanager.enable = true;

    # The network's own DNS as a second resolver, only behind a captive portal.
    # modules/dns.nix routes every lookup to Cloudflare over strict DoT, which
    # a portal blocks, and the portal's own hostname often exists only on its
    # DNS. resolved has no "fallback" between resolvers: a link either gets
    # every lookup (`~.`) or none, so the link gets `~.` only while
    # NetworkManager reports a portal, and loses it once the check passes.
    #
    # Three parts:
    # - the link's DNS speaks plaintext. It inherited strict DoT, which no DHCP
    #   server answers, so it never resolved anything, DHCP search domains
    #   included. The global Cloudflare servers stay strict.
    # - a connectivity check, off by default in nixpkgs. NetworkManager
    #   resolves it through the link's DNS, so it sees the portal's redirect.
    #   Cloudflare's endpoint, since they already see the DNS.
    # - the dispatcher script below. It runs on dns-change too, because
    #   NetworkManager rewrites the link's domains on every DNS update (a late
    #   IPv6 RA, a DHCP renew) and would drop the `~.` mid-portal.
    #
    # After logging in, both resolvers answer in parallel until the next check
    # (at most `interval`, 300 s by default) notices and drops the `~.`.
    networkmanager.connectionConfig."connection.dns-over-tls" = 0;
    networkmanager.settings.connectivity = {
      uri = "http://cp.cloudflare.com/generate_204";
      response = ""; # empty: expect a 204 or an empty body
    };
    networkmanager.dispatcherScripts = [
      {
        source = pkgs.writeShellScript "captive-dns" ''
          PATH=${lib.makeBinPath [pkgs.networkmanager config.systemd.package]}
          case "$2" in
            connectivity-change | dns-change) ;;
            *) exit 0 ;;
          esac
          state=$(nmcli networking connectivity)
          nmcli -t -f DEVICE,TYPE,STATE device | while IFS=: read -r dev type link; do
            case "$type:$link" in
              wifi:connected | ethernet:connected) ;;
              *) continue ;;
            esac
            # "Link 3 (wlp192s0): lan ~." -> the link's domains without `~.`,
            # which goes back on only while the portal is up.
            doms=$(resolvectl domain "$dev")
            set --
            for d in ''${doms#*:}; do
              [ "$d" = "~." ] || set -- "$@" "$d"
            done
            [ "$state" != portal ] || set -- "$@" "~."
            [ $# -gt 0 ] || set -- "" # resolvectl needs "" to clear the list
            resolvectl domain "$dev" "$@"
          done
        '';
      }
    ];

    # The home router (MOVISTAR-WIFI6-9030) advertises an IPv6 default route
    # but no prefix, so v6 left with tailscale's fd7a:: source and was dropped:
    # the same bug orchid fixes with dhcpcd `noipv6rs`. Here the fix is on that
    # one saved profile, not global, so v6 still works on other networks:
    #   nmcli con modify MOVISTAR-WIFI6-9030 ipv6.method link-local
    # Not declarative: the profile holds the PSK and lives in the persisted
    # system-connections. Set 2026-11-08; revert to `auto` if the ISP ever
    # hands out a real v6 prefix.

    # Share the wifi uplink over ethernet: `nmcli con up condividi` and the
    # other end just needs plain DHCP (gets 10.42.0.x, NAT'd out via wifi).
    # No interface-name, so it fits whatever USB/dock NIC is plugged in.
    # autoconnect stays off: on a cable into a real LAN it would hand out
    # DHCP leases to everyone there.
    networkmanager.ensureProfiles.profiles.condividi = {
      connection = {
        id = "condividi";
        type = "ethernet";
        autoconnect = false;
      };
      ipv4.method = "shared";
      ipv6.method = "ignore";
    };
    # condividi matches every ethernet NIC, which stops NM generating its usual
    # in-memory "Wired connection 1" for one, so a NIC plugged in once
    # condividi is loaded (a dock replugged after boot) got no DHCP at all.
    # This is that default, made explicit.
    networkmanager.ensureProfiles.profiles.wired = {
      connection = {
        id = "wired";
        type = "ethernet";
      };
      ipv4.method = "auto";
      ipv6.method = "auto";
    };
    # The other direction: share the ethernet uplink as a wifi hotspot,
    # `nmcli con up hotspot`. WPA2 with the PSK kept out of this public repo
    # (a hashed PSK is the key itself) in /persist/secrets/hotspot.env, root
    # 0600, as HOTSPOT_PSK='...'. 5 GHz ch 36: on 2.4 GHz the MT7925 AP
    # crawled (5.5 Mbit/s up, thousands of retries, iPhone dropping it as
    # "no internet"); on 36 it does ~73 Mbit/s up with 0 failures. Needs a
    # real regdomain (boot.extraModprobeConfig at the top) since "00/world"
    # marks all of 5 GHz no-IR, i.e. no AP. autoconnect off: it takes the
    # wifi card away from client mode.
    networkmanager.ensureProfiles.environmentFiles = ["/persist/secrets/hotspot.env"];
    networkmanager.ensureProfiles.profiles.hotspot = {
      connection = {
        id = "hotspot";
        type = "wifi";
        interface-name = "wlp192s0";
        autoconnect = false;
      };
      wifi = {
        mode = "ap";
        ssid = "Bluey";
        band = "a";
        channel = 36;
      };
      wifi-security = {
        key-mgmt = "wpa-psk";
        proto = "rsn";
        pairwise = "ccmp";
        group = "ccmp";
        psk = "$HOTSPOT_PSK";
      };
      ipv4.method = "shared";
      ipv6.method = "ignore";
    };

    firewall.allowedTCPPorts = [];
    firewall.allowedUDPPorts = [];
    # The shared profiles' dnsmasq (DHCP + DNS) must be reachable on the
    # client side: `en+` for condividi, `wl+` for hotspot.
    firewall.interfaces = lib.genAttrs ["en+" "wl+"] (_: {
      allowedUDPPorts = [53 67];
      allowedTCPPorts = [53];
    }) // {
      # mosh (environment.nix), tailnet only.
      tailscale0.allowedUDPPortRanges = [
        {
          from = 60000;
          to = 61000;
        }
      ];
    };

    extraHosts = lib.concatMapStringsSep "\n" (host: "127.0.0.1 ${host}") devHosts;
  };
}
