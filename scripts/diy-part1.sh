#!/bin/bash
# Stage 1: third-party feeds and prebuilt/pinned payloads.
# Runs after cloning PonWrt, before ./scripts/feeds update -a.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT/openwrt"

VANTAGE_COMMIT="${VANTAGE_COMMIT:-f1f4d2c80d17e62ebc3a1a20e319f3c3594a01c3}"
DAESTUDIO_COMMIT="${DAESTUDIO_COMMIT:-17123dc7df225a73b59773edf498ae79d80f692b}"
APP_RUN_COMMIT="${APP_RUN_COMMIT:-a114f683c19bcac4b8c378048e94408bed183b2f}"
LUCI_FTTR_COMMIT="${LUCI_FTTR_COMMIT:-d4d547f0b556b4ef2847ae90aac194df7e73f9c5}"
AIROHA_NPU_COMMIT="${AIROHA_NPU_COMMIT:-56febd36be0789b8f2f1fcb46041a3e82cd88ec3}"
DAE_SHA256="${DAE_SHA256:-6580029b78c7c07a9b3cff5f893701a3a3e46b99a7df68306a93b47a5c976e74}"
DAE_VERSION="${DAE_VERSION:-2.1.3}"

echo "==> drop unused video feed"
sed -i '/^src-git.* video /d' feeds.conf.default

echo "==> register third-party feeds"
grep -q '^src-git fttr ' feeds.conf.default || echo 'src-git fttr https://github.com/LazuliKao/openwrt-fttr.git' >> feeds.conf.default
grep -q '^src-git vantage ' feeds.conf.default || echo 'src-git vantage https://github.com/anothaDev/luci-theme-vantage.git' >> feeds.conf.default
cat feeds.conf.default

echo "==> luci-app-run (pinned)"
rm -rf /tmp/luci-app-run-src package/luci-app-run
git clone --depth 1 https://github.com/wukongdaily/luci-app-run.git /tmp/luci-app-run-src
git -C /tmp/luci-app-run-src fetch --depth 1 origin "$APP_RUN_COMMIT" \
  || { echo "ERROR: pinned luci-app-run commit is not fetchable"; exit 1; }
git -C /tmp/luci-app-run-src checkout --detach "$APP_RUN_COMMIT"
if [ -f /tmp/luci-app-run-src/Makefile ]; then
  cp -a /tmp/luci-app-run-src package/luci-app-run
elif [ -f /tmp/luci-app-run-src/luci-app-run/Makefile ]; then
  cp -a /tmp/luci-app-run-src/luci-app-run package/luci-app-run
else
  echo "ERROR: luci-app-run has no package Makefile"; exit 1
fi
grep -q 'BuildPackage' package/luci-app-run/Makefile

echo "==> luci-app-fttr (pinned package branch, copied directly)"
rm -rf /tmp/luci-app-fttr-src package/luci-app-fttr
git clone --depth 1 --branch package https://github.com/LazuliKao/luci-app-fttr.git /tmp/luci-app-fttr-src
git -C /tmp/luci-app-fttr-src fetch --depth 1 origin "$LUCI_FTTR_COMMIT" \
  || { echo "ERROR: pinned luci-app-fttr commit is not fetchable"; exit 1; }
git -C /tmp/luci-app-fttr-src checkout --detach "$LUCI_FTTR_COMMIT"
cp -a /tmp/luci-app-fttr-src package/luci-app-fttr
rm -rf package/luci-app-fttr/.git
grep -q 'BuildPackage' package/luci-app-fttr/Makefile

echo "==> DaeStudio panel (source-built, pinned)"
rm -rf /tmp/DaeStudio package/daed-next
git clone --depth 1 https://github.com/skylink9119/DaeStudio.git /tmp/DaeStudio
git -C /tmp/DaeStudio fetch --depth 1 origin "$DAESTUDIO_COMMIT" \
  || { echo "ERROR: pinned DaeStudio commit is not fetchable"; exit 1; }
git -C /tmp/DaeStudio checkout --detach "$DAESTUDIO_COMMIT"
(
  cd /tmp/DaeStudio
  CGO_ENABLED=0 GOOS=linux GOARCH=arm64 make build
  file dist/daed-next | grep -q 'aarch64' \
    || { echo "ERROR: daed-next is not an arm64 binary"; exit 1; }
)

P="$ROOT/openwrt/package/daed-next"
mkdir -p "$P/files/usr/bin" "$P/files/etc/init.d" "$P/files/etc/config" \
  "$P/files/etc/uci-defaults" "$P/files/usr/libexec/rpcd" \
  "$P/files/usr/share/luci/menu.d" "$P/files/usr/share/rpcd/acl.d" \
  "$P/files/www/luci-static/resources/view/daed-next" \
  "$P/files/www/luci-static/resources/daestudio"
cp "$ROOT/packages/daed-next/Makefile" "$P/Makefile"
cp /tmp/DaeStudio/dist/daed-next "$P/files/usr/bin/daed-next"
cp /tmp/DaeStudio/deploy/openwrt/daed-next.init "$P/files/etc/init.d/daed-next"
cp /tmp/DaeStudio/deploy/openwrt/daestudio.config "$P/files/etc/config/daestudio"
cp /tmp/DaeStudio/deploy/openwrt/luci.daestudio "$P/files/usr/libexec/rpcd/luci.daestudio"
# Custom menu points at our cache-busted view file and requires the switch ACL.
cp "$ROOT/packages/daed-next/files/usr/share/luci/menu.d/luci-app-daestudio.json" "$P/files/usr/share/luci/menu.d/luci-app-daestudio.json"
cp /tmp/DaeStudio/deploy/openwrt/luci/acl.json "$P/files/usr/share/rpcd/acl.d/luci-app-daed-next.json"
# Use our custom view with an on/off switch instead of upstream's bare iframe.
cp "$ROOT/packages/daed-next/files/www/luci-static/resources/view/daed-next/main-2004du-v3.js" "$P/files/www/luci-static/resources/view/daed-next/main-2004du-v3.js"
cp -a /tmp/DaeStudio/htdocs/luci-static/resources/daestudio/. "$P/files/www/luci-static/resources/daestudio/"
cp "$ROOT/packages/daed-next/files/usr/libexec/rpcd/luci.daedctl" "$P/files/usr/libexec/rpcd/luci.daedctl"
cp "$ROOT/packages/daed-next/files/usr/share/rpcd/acl.d/luci-app-daedctl.json" "$P/files/usr/share/rpcd/acl.d/luci-app-daedctl.json"
cp "$ROOT/packages/daed-next/files/etc/uci-defaults/99-daed-next-off" "$P/files/etc/uci-defaults/99-daed-next-off"
cp "$ROOT/packages/daed-next/files/etc/uci-defaults/98-daed-geodata" "$P/files/etc/uci-defaults/98-daed-geodata"
chmod 0755 "$P/files/usr/bin/daed-next" "$P/files/etc/init.d/daed-next" \
  "$P/files/usr/libexec/rpcd/luci.daestudio" "$P/files/usr/libexec/rpcd/luci.daedctl" \
  "$P/files/etc/uci-defaults/99-daed-next-off" "$P/files/etc/uci-defaults/98-daed-geodata"
[ -s "$P/files/usr/bin/daed-next" ] || { echo "ERROR: daed-next binary missing"; exit 1; }

echo "==> Airoha NPU/CPU manager (Chinese improved fork, pinned)"
rm -rf /tmp/airoha-npu-src package/luci-app-airoha-npu
git clone --depth 1 https://github.com/luanmuc/luci-app-airoha-npu.git /tmp/airoha-npu-src
git -C /tmp/airoha-npu-src fetch --depth 1 origin "$AIROHA_NPU_COMMIT" \
  || { echo "ERROR: pinned Airoha NPU commit is not fetchable"; exit 1; }
git -C /tmp/airoha-npu-src checkout --detach "$AIROHA_NPU_COMMIT"
cp -a /tmp/airoha-npu-src package/luci-app-airoha-npu
rm -rf package/luci-app-airoha-npu/.git
grep -q 'BuildPackage' package/luci-app-airoha-npu/Makefile
grep -q 'LUCI_NAME:=luci-app-airoha-npu' package/luci-app-airoha-npu/Makefile \
  || { echo "ERROR: Airoha NPU package name mismatch"; exit 1; }

# menu.d titles are NOT translated via .po, so the upstream hardcoded English
# "SoC Status" shows in the sidebar even with the zh_cn language pack.
# Localize it directly; keep the menu path/deps untouched.
NPU_MENU=package/luci-app-airoha-npu/root/usr/share/luci/menu.d/luci-app-airoha-npu.json
[ -f "$NPU_MENU" ] || { echo "ERROR: NPU menu.json missing"; exit 1; }
sed -i 's/"title": "SoC Status"/"title": "达发芯片状态"/' "$NPU_MENU"
grep -q '"title": "达发芯片状态"' "$NPU_MENU" \
  || { echo "ERROR: failed to localize NPU sidebar title"; exit 1; }

echo "==> dae core (official static arm64, SHA256 pinned)"
DAE_URL="https://github.com/daeuniverse/dae/releases/download/v${DAE_VERSION}/dae-linux-arm64.tar.xz"
rm -rf /tmp/dae-release /tmp/dae-extract package/dae
mkdir -p /tmp/dae-extract
curl -fL --retry 3 "$DAE_URL" -o /tmp/dae-release.tar.xz
echo "$DAE_SHA256  /tmp/dae-release.tar.xz" | sha256sum -c -
tar -xJf /tmp/dae-release.tar.xz -C /tmp/dae-extract
DAE_BIN=$(find /tmp/dae-extract -type f -name dae -print -quit)
[ -n "$DAE_BIN" ] || { echo "ERROR: dae binary not found in release archive"; exit 1; }

P="$ROOT/openwrt/package/dae"
mkdir -p "$P/files/usr/bin" "$P/files/etc/init.d" "$P/files/etc/config" "$P/files/etc/uci-defaults"
cp "$ROOT/packages/dae/Makefile" "$P/Makefile"
cp -a "$ROOT/packages/dae/files/." "$P/files/"
cp "$DAE_BIN" "$P/files/usr/bin/dae"
chmod 0755 "$P/files/usr/bin/dae" "$P/files/etc/init.d/dae" \
  "$P/files/etc/uci-defaults/99-dae-off"
file "$P/files/usr/bin/dae" | grep -q 'aarch64' \
  || { echo "ERROR: dae binary is not arm64"; exit 1; }
[ -s "$P/files/usr/bin/dae" ] || { echo "ERROR: dae binary missing"; exit 1; }

echo "==> pinned source summary"
git -C /tmp/DaeStudio rev-parse --short HEAD
git -C /tmp/luci-app-run-src rev-parse --short HEAD
git -C /tmp/luci-app-fttr-src rev-parse --short HEAD
git -C /tmp/airoha-npu-src rev-parse --short HEAD
sha256sum /tmp/dae-release.tar.xz
