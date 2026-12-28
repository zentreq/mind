# Hardware classification sources

Priority: exact manufacturer model datasheet, explicit user confirmation, corroborated model-specific secondary source. Keep conflicting facts unresolved. A user-selected role is independent of evidence for the hardware technology.

- [WD CMR/SMR models (NASCompares)](https://nascompares.com/answer/list-of-wd-cmr-and-smr-hard-drives-hdd/): secondary model reference; not definitive for enclosure hardware.
- [Known SMR drives (TrueNAS community)](https://www.truenas.com/community/resources/list-of-known-smr-drives.141/): secondary cross-vendor reference. Do not apply blanket model-family or capacity assumptions.
- [smartmontools drive database](https://github.com/smartmontools/smartmontools/blob/main/drivedb/drivedb.h): model identification and SMART presets; not a comprehensive recording-technology database. Future integration should use the existing program under its own license.
- [WD_BLACK SN770 product brief](https://documents.sandisk.com/content/dam/asset-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-ssd/product-brief-wd-black-sn770-nvme-ssd.pdf): internal ratings, not external throughput.
- [WD_BLACK HDD product brief](https://documents.westerndigital.com/content/dam/doc-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-hdd/product-brief-western-digital-wd-black-pc-hdd.pdf): exact recording technology by SKU.
- [WD community model family report](https://community.wd.com/t/5tb-portable-2-5-comparison-specs/281051/4): WD50NDZW report, not a manufacturer confirmation.

No private serial numbers, user paths, or scan inventories are shipped in source. No remote lookup is implemented in this version. Optional future queries should send model IDs only with user permission.
- [Toshiba MQ04 product overview](https://toshiba.semicon-storage.com/content/dam/toshiba-ss-v3/master/en/storage/product/internal-specialty/cHDD-MQ04AB_product-overview_r2s.pdf): MQ04ABF100 is drive-managed SMR, 5400 RPM.
- [Seagate CMR and SMR reference](https://www.seagate.com/products/cmr-smr-list/): useful manufacturer reference; do not infer an older SKU from a current family/capacity table.


## Expanded disk ratings

- [Seagate Enterprise Capacity 10 TB support](https://www.seagate.com/support/internal-hard-drives/enterprise-hard-drives/3-5-hdd-10tb/) lists ST10000NM0046 and 249 MB/s maximum sustained outer-diameter transfer. [Model-specific SATA manual](https://www.seagate.com/files/www-content/product-content/enterprise-hdd-fam/enterprise-capacity-3-5-hdd/enterprise-capacity-3-5-hdd/en-us/docs/100791104e.pdf) identifies the 512e SED model and 7200 RPM; [manufacturer launch announcement](https://investors.seagate.com/news/news-details/2016/Seagate-Unveils-10TB-Helium-Enterprise-Drive-To-Address-Storage-Demands-Of-Cloud-Based-Data-Centers/default.aspx) explicitly identifies this 10 TB helium generation as CMR. The data sheet does not publish separate read/write maxima.
- [WD Red Plus WD80EFZZ](https://www.westerndigital.com/de-de/products/internal-drives/wd-red-plus-sata-3-5-hdd?sku=WD80EFZZ): 8 TB, CMR, 5640 RPM, up to 185 MB/s per disk (not the NAS pool).
- [WD_BLACK SN750 2 TB](https://documents.sandisk.com/content/dam/asset-library/en_us/assets/public/western-digital/product/internal-drives/wd-black-ssd/data-sheet-wd-black-sn-750-nvme-ssd-idk.pdf): up to 3400/2900 MB/s internal PCIe read/write.
- [Samsung T5](https://www.samsung.com/ch/memory-storage/portable-ssd/portable-ssd-t5-1tb-black-mu-pa1t0b-eu/): up to 540 MB/s combined transfer rating; distinct from T5 EVO.
- [Samsung T7 4 TB](https://www.samsung.com/uk/memory-storage/portable-ssd/portable-ssd-t7-4tb-black-mu-pc4t0t-ww/): up to 1050/1000 MB/s sequential read/write.
- [Kingston XS1000](https://www.kingston.com/datasheets/SXS1000_de.pdf): up to 1050/1000 MB/s read/write.

Expected throughput ranges are explicitly heuristic, not validated benchmarks. The USB profiler can report a path ceiling associated with a physical BSD device; take the lowest reported ancestor/leaf rate, not a purported measured payload. If no rate is reported the inspector states its assumptions, including the conditional external-PCIe/Thunderbolt planning cap. Unidentified drives remain unknown; NAS throughput depends on RAID, server and negotiated network path. No video files are benchmarked or modified.

## SMART

The initial diskutil SMART result describes what macOS exposes, not what the hardware supports. For an optional read-only supplementary query, [smartmontools](https://www.smartmontools.org/) can be installed from its official distribution or Homebrew:

```sh
brew install smartmontools
```

MIND looks in standard Apple Silicon and Intel installation paths. It rechecks the local external disk's mapping, executes smartctl with JSON output and reads its health assessment, temperature, hours and available ATA/NVMe data. A nonzero exit bitmask may indicate an actual health warning or incomplete data; a passing assessment is not a guarantee. USB passthrough depends on the macOS driver, permissions and enclosure; MIND does not request admin privileges, install drivers, enable SMART, unmount disks or start tests. Some drives readable by other apps will still not be readable by this tool. No SMART files/serial numbers are uploaded or saved in the repo.

## NAS pool configuration

Choose **Configure NAS**, enter the model/name, pool, disk model, identical disk count and size per disk. Enter RAID and negotiated network link only if confirmed; zero means unknown link. Select the local mounts sharing that pool. MIND saves this user-confirmed profile locally, labels raw disk capacity (before RAID), preserves the existing per-share inspector and does not sum duplicated capacity. Re-check the mapping after mount path or topology changes. Only one pool profile is supported here; no live NAS API is used.
