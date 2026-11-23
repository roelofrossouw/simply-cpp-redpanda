# simply-cpp-redpanda

[Redpanda](https://redpanda.com) (a Kafka-compatible streaming platform, one native binary, no
Java or ZooKeeper): its official Debian packages, pinned and checked, republished **unmodified** in
apt.roelof.co.za. There's nothing of ours in the packages, only in this folder's scripts: servers
install Redpanda from our apt repository like any other package and never point at Redpanda's.

## Install

```bash
curl -fsSL https://apt.roelof.co.za/setup.sh | bash
sudo apt -y install redpanda      # brings redpanda-rpk and redpanda-tuner
rpk version
```

The package names are upstream's (`redpanda`, `redpanda-rpk`, `redpanda-tuner`), not
`simply-cpp-*`: they're Redpanda's own .debs, byte for byte. Each brings its libraries and loader
under `/opt/redpanda`, so the same packages serve noble and resolute.

## What the packages do when installed

- **User and folders:** `redpanda`'s postinst creates the system user and group `redpanda` (home
  `/var/lib/redpanda`, no login), gives it `/var/lib/redpanda` and `/etc/redpanda`, links
  `/var/lib/redpanda/conf` to `/etc/redpanda` and runs `rpk config init` as that user.
- **Configuration (conffiles):** `/etc/redpanda/redpanda.yaml` (a single-node developer setup:
  `developer_mode: true`, every tuner off, Kafka API on 0.0.0.0:9092, RPC 33145, admin/metrics
  9644, Pandaproxy 8082 and Schema Registry 8081 on), `/etc/default/redpanda`
  (`START_ARGS=--check=true`) and `/etc/redpanda.d/cpuset.conf` (empty).
- **Services:** `redpanda.service` (`Type=notify`, user `redpanda`, `rpk redpanda start`,
  `LimitNOFILE=800000`, `LimitMEMLOCK=infinity`, `OOMScoreAdjust=-950`, `CAP_SYS_NICE`,
  `Restart=on-abnormal`, stop timeout 11 s) and `redpanda-tuner.service` (oneshot as root before
  it: `rpk redpanda tune all`). Both are **enabled** on install but not started. Both run in
  `redpanda.slice` (`IOWeight=1000`, `MemoryMin=2048M`).
- **No sysctl files** are installed. The tuner changes the kernel at boot instead, but only the
  tuners `redpanda.yaml` turns on (`rpk redpanda mode production` turns them on:
  `fs.aio-max-nr`, network, disk scheduler/IRQs, CPU governor, clocksource, swappiness, coredumps).
  In an LXD container most of these are the host's: set them on the hypervisor (e.g.
  `fs.aio-max-nr`) and leave the tuner off in the container.
- **Upgrades** try-restart both services.

## Licence

Redpanda's core is under the Business Source License 1.1 with Redpanda's Additional Use Grant
(any use except offering Redpanda as a Streaming or Queuing Service to third parties; each version
becomes Apache-2.0 four years after its release); the enterprise features are under the Redpanda
Community License (they need a paid licence key to use). Both allow redistribution with the licence
attached, which the unmodified packages carry in `/usr/share/doc/redpanda/licenses`. This folder's
scripts are Apache-2.0.

## The version

`VERSION.txt` and `REVISION.txt` are the Redpanda release and its Debian revision (26.2.7, 1:
`26.2.7-1`), `SHA256.txt` the checksums and pool paths of the three .debs, taken from Redpanda's
signed apt index. `redpanda-signing-key.asc` is the key that signs that index (Google Artifact
Registry, fingerprint `35BA A0B3 3E9E B396 F59C A838 C0BA 5CE6 DC63 15A3`).

## Publishing a new version

```bash
scripts/pin.sh                # lists the newest versions in Redpanda's stable channel
scripts/pin.sh 26.2.8-1       # checks the index's signature, writes VERSION/REVISION/SHA256.txt
git commit -am "Redpanda 26.2.8"
scripts/deploy.sh             # publishes to noble and resolute in one go
```

The suite's `scripts/publish.sh` does the same for it, as for every packaging project.
`SC_NO_PUBLISH=1` makes `scripts/publish.sh` stop after downloading and checking (a dry run).
