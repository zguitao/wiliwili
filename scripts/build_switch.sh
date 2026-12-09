#!/bin/bash
set -e

BUILD_DIR=cmake-build-switch

# cd to wiliwili
cd "$(dirname $0)/.."
git config --global --add safe.directory `pwd`

BASE_URL="https://github.com/xfangfang/wiliwili/releases/download/v0.1.0/"

# Ensure fakeroot/patch and ffmpeg build dependencies are present
apt-get update && apt-get install -y --no-install-recommends fakeroot patch
dkp-pacman -Sy --needed --noconfirm \
    switch-zlib switch-bzip2 switch-libass switch-libfribidi \
    switch-freetype switch-harfbuzz switch-mbedtls switch-dav1d \
    switch-pkg-config dkp-toolchain-vars

# Build patched switch-ffmpeg from source (with nvtegra_uaf_fix.patch)
FFMPEG_BUILD_DIR="/tmp/switch-ffmpeg-build"
rm -rf "${FFMPEG_BUILD_DIR}"
cp -r scripts/switch/ffmpeg "${FFMPEG_BUILD_DIR}"

if [ "$(id -u)" = "0" ]; then
    id -u builder >/dev/null 2>&1 || useradd -m builder
    chown -R builder:builder "${FFMPEG_BUILD_DIR}"
    su - builder -c "cd '${FFMPEG_BUILD_DIR}' && dkp-makepkg -f --noconfirm"
else
    (cd "${FFMPEG_BUILD_DIR}" && dkp-makepkg -f --noconfirm)
fi

dkp-pacman -U --noconfirm "${FFMPEG_BUILD_DIR}"/switch-ffmpeg-*.pkg.tar.*

PKGS=(
    "switch-libmpv-0.36.0-3-any.pkg.tar.zst"
    "switch-nspmini-48d4fc2-1-any.pkg.tar.xz"
    "hacBrewPack-3.05-1-any.pkg.tar.zst"
)
for PKG in "${PKGS[@]}"; do
    [ -f "${PKG}" ] || curl -LO ${BASE_URL}${PKG}
    dkp-pacman -U --noconfirm ${PKG}
done

cmake -B ${BUILD_DIR} -DCMAKE_BUILD_TYPE=Release -DBUILTIN_NSP=ON -DPLATFORM_SWITCH=ON -DBRLS_UNITY_BUILD=ON -DCMAKE_UNITY_BUILD_BATCH_SIZE=16
make -C ${BUILD_DIR} wiliwili.nro -j$(nproc)
