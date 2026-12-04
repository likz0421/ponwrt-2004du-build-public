#!/bin/bash
# Stage 2: pin feeds, patch toolchain, bake user-visible defaults.
# Runs after ./scripts/feeds update -a, before ./scripts/feeds install -a.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT/openwrt"

FTTR_COMMIT="${FTTR_COMMIT:-a87def476d8322787bb5db5f9d7199269c6382f7}"
VANTAGE_COMMIT="${VANTAGE_COMMIT:-f1f4d2c80d17e62ebc3a1a20e319f3c3594a01c3}"
LAN_IP="${LAN_IP:-10.1.1.1}"

echo "==> pin third-party feeds"
for spec in "fttr:$FTTR_COMMIT" "vantage:$VANTAGE_COMMIT"; do
  feed="${spec%%:*}"
  sha="${spec#*:}"
  [ -d "feeds/$feed" ] || { echo "ERROR: feed $feed was not fetched"; exit 1; }
  git -C "feeds/$feed" fetch --depth 1 origin "$sha" \
    || { echo "ERROR: pinned commit for $feed is not fetchable"; exit 1; }
  git -C "feeds/$feed" checkout --detach "$sha"
  echo "$feed $(git -C "feeds/$feed" rev-parse --short HEAD)"
done

echo "==> remove recursive Kconfig dependency in openwrt-fttr feed"
FTTR_MK=feeds/fttr/fttr/Makefile
[ -f "$FTTR_MK" ] || { echo "ERROR: $FTTR_MK missing"; exit 1; }
sed -i '/^[[:space:]]*depends on PACKAGE_openwrt-fttr$/d' "$FTTR_MK"
if grep -q '^[[:space:]]*depends on PACKAGE_openwrt-fttr$' "$FTTR_MK"; then
  echo "ERROR: FTTR Kconfig recursion still present"; exit 1
fi

echo "==> remove feed dae package (our pinned binary package owns this name)"
rm -rf feeds/packages/net/dae
[ ! -d feeds/packages/net/dae ] || { echo "ERROR: duplicate dae feed package still present"; exit 1; }

echo "==> fix ImmortalWrt rust host build (ci-llvm 404)"
RUST_MK=feeds/packages/lang/rust/Makefile
[ -f "$RUST_MK" ] || { echo "ERROR: $RUST_MK missing"; exit 1; }
sed -i \
  -e 's/^PKG_VERSION:=1\.96\.0$/PKG_VERSION:=1.96.1/' \
  -e 's|^PKG_HASH:=.*|PKG_HASH:=77a6ff3003a4ad0cb00697b043c879e3e1a15d945b1a1f63818903bfc3fa8b98|' \
  -e 's|--set=llvm.download-ci-llvm=true|--set=llvm.download-ci-llvm=false|' \
  -e '/^[[:space:]]*--ci false[[:space:]]*\\$/d' "$RUST_MK"
grep -q 'llvm.download-ci-llvm=false' "$RUST_MK" \
  || { echo "ERROR: rust download-ci-llvm still enabled"; exit 1; }

echo "==> set LAN IP to $LAN_IP"
sed -i "s/192\.168\.[0-9]*\.[0-9]*/$LAN_IP/g" package/base-files/files/bin/config_generate
FLASH_JS=$(find feeds/luci/modules/luci-mod-system -type f -name flash.js 2>/dev/null | head -n 1)
if [ -n "$FLASH_JS" ]; then
  sed -i "s/192\.168\.[0-9]*\.[0-9]*/$LAN_IP/g" "$FLASH_JS"
fi
grep -q "$LAN_IP" package/base-files/files/bin/config_generate \
  || { echo "ERROR: LAN IP was not baked into config_generate"; exit 1; }

echo "==> bake default LuCI theme and language"
LUCI_CFG=feeds/luci/modules/luci-base/root/etc/config/luci
[ -f "$LUCI_CFG" ] || { echo "ERROR: $LUCI_CFG missing"; exit 1; }
sed -i "s#^\(\s*option mediaurlbase\s*\).*#\1'/luci-static/vantage'#" "$LUCI_CFG"
sed -i "s#^\(\s*option lang\s*\).*#\1'zh_cn'#" "$LUCI_CFG"
grep -q "mediaurlbase '/luci-static/vantage'" "$LUCI_CFG" \
  || { echo "ERROR: failed to bake Vantage as default theme"; exit 1; }

UD=package/base-files/files/etc/uci-defaults
mkdir -p "$UD"

cat > "$UD/99-set-default-theme" <<'EOF'
#!/bin/sh
uci -q set luci.themes.Vantage='/luci-static/vantage'
uci -q set luci.main.mediaurlbase='/luci-static/vantage'
uci -q set luci.main.lang='zh_cn'
uci -q commit luci
exit 0
EOF
chmod 0755 "$UD/99-set-default-theme"

cat > "$UD/99-set-wifi-defaults" <<'EOF'
#!/bin/sh
[ -f /etc/config/wireless ] || exit 0
for s in $(uci -q show wireless | sed -n 's/^\(wireless\.[^.]*\)=wifi-iface$/\1/p'); do
	[ "$(uci -q get "$s.mode")" = "ap" ] || continue
	uci -q set "$s.ssid=hanzi"
	uci -q set "$s.encryption=psk2"
	uci -q set "$s.key=hanziwawa"
done
uci -q commit wireless
wifi reload >/dev/null 2>&1 || true
exit 0
EOF
chmod 0755 "$UD/99-set-wifi-defaults"

cat > "$UD/99-set-dhcp-defaults" <<'EOF'
#!/bin/sh
# Sequential allocation from the lowest usable address (.2).
uci -q set dhcp.@dnsmasq[0].sequential_ip='1'
uci -q set dhcp.lan.start='2'
uci -q set dhcp.lan.limit='253'
uci -q commit dhcp
exit 0
EOF
chmod 0755 "$UD/99-set-dhcp-defaults"

echo "==> verify source tree defaults"
grep -q 'ssid=hanzi' "$UD/99-set-wifi-defaults"
grep -q 'key=hanziwawa' "$UD/99-set-wifi-defaults"
grep -q "sequential_ip='1'" "$UD/99-set-dhcp-defaults"
grep -q "start='2'" "$UD/99-set-dhcp-defaults"
grep -q "mediaurlbase='/luci-static/vantage'" "$UD/99-set-default-theme"
[ -f package/luci-app-run/Makefile ] || { echo "ERROR: luci-app-run missing"; exit 1; }
[ -f package/dae/files/usr/bin/dae ] || { echo "ERROR: dae payload missing"; exit 1; }
[ -f package/daed-next/files/usr/bin/daed-next ] || { echo "ERROR: DaeStudio payload missing"; exit 1; }
[ -x package/daed-next/files/usr/libexec/rpcd/luci.daedctl ] || { echo "ERROR: DaeStudio switch RPC missing"; exit 1; }
[ -f package/daed-next/files/www/luci-static/resources/view/daestudio/overview.js ] || { echo "ERROR: DaeStudio LuCI view missing"; exit 1; }
grep -q 'luci.daedctl' package/daed-next/files/www/luci-static/resources/view/daestudio/overview.js \
  || { echo "ERROR: DaeStudio view does not call the switch RPC"; exit 1; }
grep -q '"path": "daestudio/overview"' package/daed-next/files/usr/share/luci/menu.d/luci-app-daestudio.json \
  || { echo "ERROR: DaeStudio menu path invalid"; exit 1; }
[ -x package/daed-next/files/etc/uci-defaults/99-daed-next-off ] || { echo "ERROR: DaeStudio default-off script missing"; exit 1; }
[ -x package/daed-next/files/etc/uci-defaults/98-daed-geodata ] || { echo "ERROR: DaeStudio geodata link missing"; exit 1; }
[ -x package/daed-next/files/etc/init.d/daed-next ] || { echo "ERROR: DaeStudio init script missing"; exit 1; }
grep -q 'daed_state_guard' package/daed-next/files/etc/init.d/daed-next \
  || { echo "ERROR: DaeStudio init lost the state.json guard"; exit 1; }
grep -q 'jsonfilter -i' package/daed-next/files/etc/init.d/daed-next \
  || { echo "ERROR: DaeStudio state guard does not check the version field"; exit 1; }
grep -q '^  DEPENDS:=+dae +jsonfilter' package/daed-next/Makefile \
  || { echo "ERROR: daed-next no longer depends on jsonfilter"; exit 1; }
grep -q 'reload-uci' package/daed-next/files/etc/init.d/daed-next \
  || { echo "ERROR: DaeStudio init lost the uci reload entry"; exit 1; }
grep -q 'res\.ok === false' package/daed-next/files/www/luci-static/resources/view/daestudio/overview.js \
  || { echo "ERROR: DaeStudio view ignores failed service actions"; exit 1; }
[ ! -e package/daed-next/files/www/luci-static/resources/view/daed-next/main-2004du-v3.js ] \
  || { echo "ERROR: legacy DaeStudio iframe view still present"; exit 1; }
[ -f package/luci-app-airoha-npu/Makefile ] || { echo "ERROR: Airoha NPU manager missing"; exit 1; }
grep -q '"title": "达发芯片状态"' package/luci-app-airoha-npu/root/usr/share/luci/menu.d/luci-app-airoha-npu.json \
  || { echo "ERROR: NPU sidebar title not localized"; exit 1; }
[ -d feeds/fttr/fttr ] || { echo "ERROR: fttr feed layout unexpected"; exit 1; }
[ -d feeds/vantage/luci-theme-vantage ] || { echo "ERROR: vantage feed layout unexpected"; exit 1; }

echo "==> done: IP=$LAN_IP theme=vantage wifi=hanzi dhcp=2 sequential=on"
