# SSH keys

## Policy

- **Algorithms.** Between our own hosts: user and host keys are
  `mldsa44-ed25519` (hybrid: holds while *either* ML-DSA or Ed25519 holds),
  key exchange is `mlkem768x25519-sha256` (OpenSSH's default, nothing to set).
  Where the hybrid isn't available, the classical fallback is ECDSA P-384, not
  a 256-bit curve (the 2026-12 doubts are about P-256 and Curve25519): the
  iPhone (Termius has no `mldsa44-ed25519`; its pure `ssh-mldsa-87` isn't
  supported by OpenSSH 10.6), and GitHub/GitLab. The Hetzner storage box gets
  plain `ed25519` (borg's data is encrypted by borg itself anyway).
- **Agent:** gnome-keyring's gcr-ssh-agent (it wraps OpenSSH's ssh-agent, so
  it holds ML-DSA keys). gpg-agent's ssh support is off: it can't hold ML-DSA
  keys and re-wraps every added key behind its own passphrase.
- **One key per device you type at** (orchid, tempest, the phone), with a
  passphrase, held in the agent. Its public half goes in `pubkeys/irene.nix`,
  which every host imports. A private key is never copied to another machine.
- **New hosts / VMs get no key.** They only need to *accept* keys, and they do
  as soon as they import `pubkeys/irene.nix`. Only a machine that must itself
  connect out unattended gets a key, generated on that machine, without a
  passphrase, for that one job, and restricted on the receiving side
  (`restrict,command="..."`).
- Our own hosts' known_hosts entries pin the hybrid host key only, so an
  attacker cannot downgrade to Ed25519 by offering just that.

## Migration from the shared `irene@orchid` key (2026-12)

**Status, paused 2026-12-06:** steps 1 and 2 done on orchid and tempest;
orchid, tempest and hydra applied with the device keys and the hybrid host
keys (orchid's known_hosts has hydra's hybrid key; tempest's still needs
`ssh-keygen -R hydra`). The iPhone moved to `irene@iphone-ecdsa` (P-384) and
its old Termius key is gone. **Left:** step 3 (unattended keys; nothing
generated yet), steps 4–6, and a decision on the Vaultwarden export: it has
been commented out in `hosts/orchid/default.nix` since 2026-11-25, so both
mirrors fail every run; either re-enable it with the new mirror keys or drop
the mirrors. Also fix `modules/orchid-builder.nix`'s header, which still says
the key "is never copied anywhere".

That key has no passphrase and is the same file on orchid, tempest (also as
`/persist/secrets/vaultwarden-backup/id_ed25519`) and hydra (builder, mirror).

1. **Persist the hybrid host key** that sshd already generates (orchid and
   tempest, *before* the next apply; `modules/impermanence-root.nix` now
   persists it):
   `sudo cp -a /etc/ssh/ssh_host_mldsa44_ed25519_key{,.pub} /persist/etc/ssh/`
2. **Device keys**, on orchid and on tempest, with a passphrase:
   `ssh-keygen -t mldsa44-ed25519 -C "irene@$(hostname)"`
   then check the agent takes it: `ssh-add ~/.ssh/id_mldsa44_ed25519 && ssh-add -l`.
3. **Unattended keys**, no passphrase, each on its own host:
   - builder (tempest, hydra): `sudo mkdir -p /persist/secrets/orchid-builder && sudo ssh-keygen -t mldsa44-ed25519 -N '' -C "builder@$(hostname)" -f /persist/secrets/orchid-builder/key`
   - vaultwarden mirror, tempest: `sudo ssh-keygen -t mldsa44-ed25519 -N '' -C vwmirror@tempest -f /persist/secrets/vaultwarden-backup/id_mldsa44_ed25519`
   - vaultwarden mirror, hydra: `sudo ssh-keygen -t mldsa44-ed25519 -N '' -C vwmirror@hydra -f /var/lib/vaultwarden-mirror/ssh/id_mldsa44_ed25519`
   - borg (tempest, as irene): `ssh-keygen -t ed25519 -N '' -C borg@tempest -f ~/.ssh/id_ed25519_borg`,
     then `ssh -p23 u518612@u518612.your-storagebox.de install-ssh-key < ~/.ssh/id_ed25519_borg.pub`
4. **Repo:** add the device keys to `pubkeys/irene.nix`, authorize the builder
   keys on orchid with `restrict,command="nix-daemon --stdio"`, point
   `modules/orchid-builder.nix`, the mirrors and borg at their new keys,
   authorize the mirror keys in `hosts/orchid/system/vaultwarden-export.nix`,
   and pin orchid's hybrid host key in `programs.ssh.knownHosts.orchid`.
5. **Apply everywhere** (orchid, tempest, hydra) and test each path:
   `ssh -i ~/.ssh/id_mldsa44_ed25519 -o IdentitiesOnly=yes <host>`,
   `sudo nix store ping --store ssh-ng://orchid` (tempest, hydra),
   one mirror run and one borg run. Then `ssh-keygen -R <host>` for each own
   host and reconnect, so known_hosts learns the hybrid key.
6. **Retire the old key:** drop it from `pubkeys/irene.nix` and
   `vaultwarden-export.nix`, remove it from the storage box's
   `.ssh/authorized_keys`, GitHub and GitLab; delete every copy
   (`~/.ssh/id_ed25519` on all three hosts, both mirror key files); on each
   device run `ssh-keygen -t ecdsa -b 384 -C "irene@$(hostname)-git" -f ~/.ssh/id_ecdsa_git`
   for GitHub/GitLab and set it as `IdentityFile` for both in `desktop/ssh.nix`.
   Drop tempest's `~/.ssh/id` (`git@irene.foo`) too if it's unused.

Left on Ed25519 for now: the two BSD VM keys (orchid only), until those
clients support ML-DSA.
