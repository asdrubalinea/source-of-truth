# SSH keys

## Policy

- **Algorithms.** Between our own hosts: user and host keys are
  `mldsa44-ed25519` (hybrid: holds while *either* ML-DSA or Ed25519 holds),
  key exchange is `mlkem768x25519-sha256` (OpenSSH's default, nothing to set).
  Services that only take classical keys (GitHub, GitLab, the Hetzner storage
  box) get a plain `ed25519` key.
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
5. **Apply everywhere** (orchid, tempest, hydra, zephyr) and test each path:
   `ssh -i ~/.ssh/id_mldsa44_ed25519 -o IdentitiesOnly=yes <host>`,
   `sudo nix store ping --store ssh-ng://orchid` (tempest, hydra),
   one mirror run and one borg run. Then `ssh-keygen -R <host>` for each own
   host and reconnect, so known_hosts learns the hybrid key.
6. **Retire the old key:** drop it from `pubkeys/irene.nix` and
   `vaultwarden-export.nix`, remove it from the storage box's
   `.ssh/authorized_keys`, GitHub and GitLab; delete every copy
   (`~/.ssh/id_ed25519` on all three hosts, both mirror key files); on each
   device run `ssh-keygen -t ed25519 -C "irene@$(hostname)-git"` for GitHub/GitLab.

Left on Ed25519 for now: the Termius key and the two BSD VM keys, until those
clients support ML-DSA.
