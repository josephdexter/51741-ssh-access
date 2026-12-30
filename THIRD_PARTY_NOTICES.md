# Third-Party Notices

The scripts, unit file, and documentation in this repository are licensed under the MIT License (see `LICENSE`).

The optional prebuilt archive `bundle/dropbear_armhf.tar.gz` contains unmodified ARMv7 binaries repackaged from official Alpine Linux v3.21 packages (`https://dl-cdn.alpinelinux.org/alpine/v3.21/main/armv7`):

| Package | Upstream Project | License |
|---|---|---|
| `dropbear` (2024.86-r0) | [Dropbear SSH](https://matt.ucc.asn.au/dropbear/dropbear.html) | MIT |
| `musl` (1.2.5-r12) | [musl libc](https://musl.libc.org/) | MIT |
| `utmps-libs` (0.1.2.3-r2) | [utmps](https://skarnet.org/software/utmps/) | ISC |
| `skalibs-libs` (2.14.3.0-r0) | [skalibs](https://skarnet.org/software/skalibs/) | ISC |
| `zlib` (1.4-r0) | [zlib](https://zlib.net/) | zlib License |

To reproduce the bundle directly from Alpine Linux mirrors, run `./scripts/build_bundle.sh`.
