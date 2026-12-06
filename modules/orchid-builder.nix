# Builds run on orchid, not on the importing host (tempest, hydra).
#
# Every derivation this host's daemon would build locally is shipped to orchid
# over ssh instead, so `apply`, `nh os switch`, `nh home switch` and a plain
# `nix build` all offload without any flag. Substitution is unaffected: this
# host still pulls from its own caches first, and only what no cache has gets
# built.
#
# Reuses the ssh access both hosts already have: irene's key (the shared
# `irene@orchid` one, authorized in hosts/orchid/users/irene.nix) and irene's
# trusted-user status on orchid (modules/nix.nix). The daemon runs as root and
# reads the key from irene's home; it is never copied anywhere.
#
# If orchid is off or unreachable, the build falls back to running here, so a
# rebuild never fails just because the desktop is asleep. While orchid's slots
# are busy, builds queue for it rather than spilling onto this host.
#
# ponytail: tempest away from home still goes over Tailscale, and copying a
# large closure back can take longer than building it locally would. Pass
# `-- --option builders ""` to `nh os switch` for a one-off local build.
{
  nix = {
    distributedBuilds = true;
    buildMachines = [
      {
        # Short name, as irene's own ssh config resolves it (MagicDNS search
        # domain); the knownHosts entry below must use the same name.
        hostName = "orchid";
        sshUser = "irene";
        sshKey = "/home/irene/.ssh/id_ed25519";
        protocol = "ssh-ng";
        system = "x86_64-linux";
        # Ryzen 7 7800X3D, 16 threads. Each job then gets orchid's own `cores`
        # (all of them), so this caps parallel derivations, not threads.
        maxJobs = 8;
        speedFactor = 4;
        supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
      }
    ];
    # orchid fetches build inputs from its own substituters instead of this
    # host uploading them, which matters over Tailscale.
    settings.builders-use-substitutes = true;
  };

  # The daemon connects as root, whose known_hosts is empty (on tempest's tmpfs
  # root, every boot); without this the first build stalls on a host-key check
  # and falls back local.
  programs.ssh.knownHosts.orchid = {
    hostNames = ["orchid" "orchid.boreal-city.ts.net"];
    # Only the hybrid host key (docs/ssh-keys.md): pinning ssh-ed25519 too would
    # let an attacker who can forge Ed25519 offer just that one.
    publicKey = "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVATGe8s84gOMsa2EcYo4ue0g139FExtmzBhOX4ynPqZCNR0hv340FgwOPBsYuDQhs5jYPiSeE19g9rJg7UnVgfCsb8jODv1m7EOKwElc0chPZtAggHPx+GWcYqUfJ4fSINvs+Pi2jPisGeMx25YMV8Qu/9dFvP8wosPzEbmNfLhQU0CUacahyCq7n1OCWvXUIV6mUABb21E5l4Jo6xl7nEM1ALNNYKvwwNockXBD0U2F+P0DbHvpHqqZ9HzD6VkiI4nuCAN0vWmJ7VUyn6Mz2tA4wQ5PPT0X9jVtwx0JDPbC9+Ycfz3v3mvxyRJi+YUkLbhJlK+btdAAEiY57Imev0JW+8/0H6MhE2UHnnArXfscUc68eiWp4NQlpTM5dgbJhkKSrCF3bybJoPKKcUOv4GdkzlMcz7jDjpk1Ez03MJvsATq5OXKz2nX0zTw3Gs1T+2KbAzAL62LFHY0Ff1KQL7XRcyHJ8YSXyqKFQRBJNP8DvZUDPPmwiGfiPsJxvJjaBodeyoysx/6IC2YEr5Swx/KKSreoCI+pHl1KRontyJSrCWcqpXowZ3KoMIi2WTlzWOfqprCM1aXn8s8YTJfnMtZS166RhDiYwfZc8x9IA3g5mMY3jqnUmarBmY1F5iFBhwvX/cfDIOLBPg4lnD9Jpd4FbGJsEySkL3k/Oh+9IcqRakJVcleo3ySLXrO6hg28IlLoN5R3u9bZF8s94J6uE1oBVXyoVuEPgC4PcqEOfWNtJoVakUf+PSOpT0M2B2rgG3k15a0cATP62UreLDPe5q/ZjAKYxvwjy1+SCfSRMX39WpuG4h1/vS+9cONNeVX2tjSFkF6MiS9YbmBd9/p3kJXhVonPXq7AXR/TJd5w5I+rG09hGyamfkLRD+7Up6IYxnBrMvB5UAWIQWBNs2UzrFU9B+K+W71RW1hFoq2Jqf/e1fvrx4WotDSWMj9VqYA3eO5OS4+JKgPAHVT/PjZoGlbX+J3l+e1UegzOQAM6C5WhjYLEDZo32FAEM2jHfjfeVQdkayV8FEq7ixefFQv9m9XL3eRpQ7QnXK2mhTiutlxbwMvMkLcT6/A1L99BUHz2V0VIuTdGg37rstGA6nOTBLKYY53LVkoGfcTD8tH7wQ9DYMQqIAH9v52MpmbqHL32u5zK9f4VtkwHT5eixzBL7up4Scky4MQSGM6xFHzRoUulz2L1u/4bUYVB8YLe1LQy0yjFKpdB7BX0tR6yC8od0umJrbCFsOwb9g88eu1zXb14H1SzW9YCsy+lfI4hrRodu4dXYgyue0jrlSo/b8StYlp2Fz5uOv2/770fmpsc4OKZH8EbkQnG9nnhWcey9kdT4lM14t/QbUZkpxTnlbQRcb5KZPO+JgyblMEiXwkrAL4a5o+WrWGg6xCIR8jvSJWIYBoMUD3NHo6TCvurohVy1RqRQHEC+f2quVY/ac8gVKfqHaAYnKMwNBsS9Rk4kGqVSv+YjcfgyCW50qleI5Bqdri4XDPRPlsRa4jNqd/A22kghgdeAyrnICUcq3iYLNENjHt2iIJwafb4wZNtK9Tu0INvMXtyv2e1GHGsnr2XhODWc3VNDmflQUI1NHRgdjEh7s/X42saKNSMV4gS+oTzxCTv61fvX1DwNxRkG8p2IjGRkcTVhkiJjTW+4eF/+FJ8G04Z+YckiLMRG4BvWONUDlybhvpiuMROswcWt9EucHilw8AroCrFZ/XCnEmIMZGV1X+NNp6bZ0ax6Xq0EePfHx2D0bQOBL7Az7mF+LdiRaqHpUrjsM49fc5HQsk/Jk4uJI";
  };
}
