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
