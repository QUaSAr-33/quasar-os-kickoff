FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    mkosi \
    systemd-ukify \
    systemd-boot \
    systemd-repart \
    dosfstools \
    mtools \
    e2fsprogs \
    debootstrap \
    qemu-system-x86 \
    qemu-utils \
    ovmf \
    ca-certificates \
    curl \
    gnupg \
    tar \
    zstd \
    bubblewrap \
    python3 \
    util-linux \
    fdisk \
    file \
    kmod \
    cpio \
    xz-utils \
    udev \
    p7zip-full \
    && rm -rf /var/lib/apt/lists/*

# Patch mkosi 20.2 initrd template to remove obsolete pre-t64 libtss2 package names on Ubuntu 24.04+/26.04
RUN sed -i 's/^[[:space:]]*\^libtss2-/# &/' /usr/lib/python3/dist-packages/mkosi/resources/mkosi-initrd/mkosi.conf.d/10-debian-ubuntu.conf && \
    sed -i 's/^[[:space:]]*libtss2-/# &/' /usr/lib/python3/dist-packages/mkosi/resources/mkosi-initrd/mkosi.conf.d/10-debian-ubuntu.conf

WORKDIR /workspace
