# Partition map — Galaxy S10 SM-G973F (beyond1lte)

Data measured from TWRP root (`docs/device-facts.md`).

## Partitions that can be written to (with this kit)

| Name | Block | Size | Content | Written by |
|-----|------|--------|---------|-----------|
| `boot` | `/dev/block/sda14` | 57,671,680 bytes (55 MiB) | `boot.img`: BootShim + UEFI FD + DTB + XNU trailer | `flash-images.sh` |
| `system` | `/dev/block/sda25` | 7,340,032,000 bytes | Journaled HFS+: native cache `b2l-cache.bin` + 16 MiB journal tail | `flash-images.sh` |
| `userdata` | `/dev/block/sda34` | 499,641,200,640 bytes (~465 GiB) | iOS HFS+ root (32 GiB image) | `flash-images.sh` |

### 128 GB S10

The sizes above are from the author's **512 GB** phone. On the 128 GB S10 `boot` and `system` are expected to be the same, but `userdata` is smaller (roughly 110 GB). Read the real size in TWRP and put it in `config/local/env`:

```bash
adb shell blockdev --getsize64 /dev/block/by-name/userdata
```

```bash
B2L_USERDATA_BYTES=<that number>
```

`check-device.sh`, `backup-partitions.sh` and `flash-images.sh` use it, and `check-device.sh` prints the value to set when it does not match. The iOS root image (32 GiB) fits. The experimental macOS dual boot places its 64 GiB root at 64..128 GiB of USERDATA (`b2l_root_off_gib=64 b2l_root_gib=64`), which does **not** fit on a 128 GB phone; the kernel rejects a slice that runs past the partition. A lower offset that clears the 32 GiB iOS root (for example `b2l_root_off_gib=33`) would be needed, and it is untested.

## Partitions to NEVER write

`bota*`, `efs`, `sec_efs`, `cpefs`, `radio`, `keystorage`, `keydata`, `keyrefuge`, `param`, `up_param`, `uh`, `uhcfg`, `steady`, `persistent`, `misc`, `recovery`, `dtb`, `dtbo`, `vbmeta`, the GPT.

## Existing backups

`~/Developer/s10-port/device-s10/backup-20261103/` already contains: efs, sec_efs, cpefs, boot, recovery, dtb, dtbo, vbmeta, uh, uhcfg, param, up_param, keystorage, steady, persistent, misc (all SHA-256 verified).

Android SYSTEM was not backed up (owner's choice). Android userdata is gone. Returning to Android requires Odin with the stock `G973F` firmware.
