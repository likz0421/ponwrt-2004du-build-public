#!/bin/bash
# Stage 2: pin feeds, patch toolchain, bake user-visible defaults.
# Runs after ./scripts/feeds update -a, before ./scripts/feeds install -a.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT/openwrt"

FTTR_COMMIT="${FTTR_COMMIT:-53aac9993bac37be4058202e4990b88855f1c3f9}"
VANTAGE_COMMIT="${VANTAGE_COMMIT:-ad03ef833f2b2c9c449d4aee4c108980fd33bed0}"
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
grep -q 'service_is_running' package/daed-next/files/usr/libexec/rpcd/luci.daedctl \
  || { echo "ERROR: DaeStudio start RPC lost the repair path"; exit 1; }
grep -q '! state_file_ok' package/daed-next/files/usr/libexec/rpcd/luci.daedctl \
  || { echo "ERROR: DaeStudio start RPC cannot recover invalid state"; exit 1; }
[ -f package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js ] || { echo "ERROR: DaeStudio LuCI view missing"; exit 1; }
grep -q 'b.disabled = running && healthy' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  && { echo "ERROR: DaeStudio start button is still disabled from status"; exit 1; }
grep -q 'b.disabled = false' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio header buttons can be stuck disabled"; exit 1; }
grep -q 'function withTimeout' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio lost the RPC timeout wrapper"; exit 1; }
grep -q 'var restore = function' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio service handler cannot re-enable buttons"; exit 1; }
grep -q 'luci.daedctl' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio view does not call the control RPC"; exit 1; }
grep -q 'check_update' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio view lost the update check"; exit 1; }
grep -q 'logs_core' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio view lost the log viewer"; exit 1; }
grep -q 'doctor' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio view lost the system doctor"; exit 1; }
grep -q '"path": "daestudio/studio"' package/daed-next/files/usr/share/luci/menu.d/luci-app-daestudio.json \
  || { echo "ERROR: DaeStudio menu path invalid"; exit 1; }
grep -q '"logs_core"' package/daed-next/files/usr/share/rpcd/acl.d/luci-app-daedctl.json \
  || { echo "ERROR: DaeStudio ACL does not grant log access"; exit 1; }
grep -q '"check_update"' package/daed-next/files/usr/share/rpcd/acl.d/luci-app-daedctl.json \
  || { echo "ERROR: DaeStudio ACL does not grant update check"; exit 1; }
grep -q '"doctor"' package/daed-next/files/usr/share/rpcd/acl.d/luci-app-daedctl.json \
  || { echo "ERROR: DaeStudio ACL does not grant the system doctor"; exit 1; }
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
[ ! -e package/daed-next/files/www/luci-static/resources/view/daestudio/overview.js ] \
  || { echo "ERROR: legacy DaeStudio overview view still present"; exit 1; }
[ ! -e package/daed-next/files/www/luci-static/resources/view/daed-next/main-2004du-v3.js ] \
  || { echo "ERROR: legacy DaeStudio iframe view still present"; exit 1; }
[ -f package/luci-app-airoha-npu/Makefile ] || { echo "ERROR: Airoha NPU manager missing"; exit 1; }
grep -q '"title": "达发芯片状态"' package/luci-app-airoha-npu/root/usr/share/luci/menu.d/luci-app-airoha-npu.json \
  || { echo "ERROR: NPU sidebar title not localized"; exit 1; }
[ -d feeds/fttr/fttr ] || { echo "ERROR: fttr feed layout unexpected"; exit 1; }
[ -d feeds/vantage/luci-theme-vantage ] || { echo "ERROR: vantage feed layout unexpected"; exit 1; }
grep -q '^PKG_VERSION:=1\.3\.1$' feeds/vantage/luci-theme-vantage/Makefile \
  || { echo "ERROR: pinned Vantage feed is not v1.3.1"; exit 1; }
# The build host's chmod is not relied on here: Package/install uses
# INSTALL_BIN, which forces 0755 for both helpers in the image, so only the
# content needs checking at this stage.
[ -s package/pon-onu-backup/files/usr/sbin/pon-onu-backup ] || { echo "ERROR: pon-onu-backup binary missing"; exit 1; }
[ "$(od -An -tx1 -j18 -N2 package/pon-onu-backup/files/usr/sbin/pon-onu-backup | tr -d ' \n')" = "b700" ] \
  || { echo "ERROR: pon-onu-backup binary is not AArch64"; exit 1; }
[ -f package/pon-onu-backup/files/usr/libexec/pon-onu-backup-identity ] || { echo "ERROR: pon-onu-backup identity helper missing"; exit 1; }
head -n 1 package/pon-onu-backup/files/usr/libexec/pon-onu-backup-identity | grep -qx '#!/bin/sh' \
  || { echo "ERROR: pon-onu-backup identity helper has no shell shebang"; exit 1; }
grep -q 'INSTALL_BIN) ./files/usr/sbin/pon-onu-backup' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-onu-backup binary would not be installed executable"; exit 1; }
grep -q 'INSTALL_BIN) ./files/usr/libexec/pon-onu-backup-identity' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-onu-backup identity helper would not be installed executable"; exit 1; }
[ -f package/pon-onu-backup/files/etc/config/pon-onu-backup ] || { echo "ERROR: pon-onu-backup default config missing"; exit 1; }
[ -f package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js ] || { echo "ERROR: pon-onu-backup LuCI view missing"; exit 1; }
[ -f package/luci-app-pon-onu-backup/files/usr/share/luci/menu.d/luci-app-pon-onu-backup.json ] || { echo "ERROR: pon-onu-backup LuCI menu missing"; exit 1; }
[ -f package/luci-app-pon-onu-backup/files/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json ] || { echo "ERROR: pon-onu-backup LuCI ACL missing"; exit 1; }
grep -q '"path": "pon-onu-backup/main"' package/luci-app-pon-onu-backup/files/usr/share/luci/menu.d/luci-app-pon-onu-backup.json \
  || { echo "ERROR: pon-onu-backup menu path invalid"; exit 1; }
grep -q '/usr/sbin/pon-onu-backup' package/luci-app-pon-onu-backup/files/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json \
  || { echo "ERROR: pon-onu-backup ACL does not grant the CLI"; exit 1; }
# The hard timeout lives in execTimeout(), which run() wraps every CLI call in,
# and load() catches each result so a hanging command can never block the page.
grep -qF 'return execTimeout(CLI, args)' package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js \
  || { echo "ERROR: pon-onu-backup CLI calls lost the hard timeout"; exit 1; }
grep -qF "run([ 'status' ]).catch" package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js \
  || { echo "ERROR: pon-onu-backup load() can reject and block the page"; exit 1; }
grep -q 'function execTimeout' package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js \
  || { echo "ERROR: pon-onu-backup main.js lost the exec timeout wrapper"; exit 1; }
grep -q 'execCli(PROVISION_CLI' package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js \
  || { echo "ERROR: pon-onu-backup provisioning bypasses the guarded wrapper"; exit 1; }
grep -q 'fs.stat(UPLOAD_PATH)' package/luci-app-pon-onu-backup/files/www/luci-static/resources/view/pon-onu-backup/main.js \
  || { echo "ERROR: pon-onu-backup upload no longer verifies the file"; exit 1; }
grep -q '/usr/libexec/pon-provision' package/luci-app-pon-onu-backup/files/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json \
  || { echo "ERROR: pon-onu-backup ACL does not grant the guarded wrapper"; exit 1; }

# The provisioning guard and the boot-time network self-heal are what keep a
# bad write to /etc/config/network from taking LAN + DHCP + LuCI down.
[ -x package/pon-onu-backup/files/usr/libexec/pon-provision ] \
  || { echo "ERROR: pon-provision guard missing or not executable"; exit 1; }
[ -x package/pon-onu-backup/files/etc/init.d/pon-network-guard ] \
  || { echo "ERROR: pon-network-guard init script missing or not executable"; exit 1; }
grep -q 'uci -q show network' package/pon-onu-backup/files/usr/libexec/pon-provision \
  || { echo "ERROR: pon-provision does not validate with the real uci"; exit 1; }
grep -q 'config_generate' package/pon-onu-backup/files/etc/init.d/pon-network-guard \
  || { echo "ERROR: pon-network-guard cannot regenerate a broken network config"; exit 1; }
grep -q 'INSTALL_BIN) ./files/usr/libexec/pon-provision' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-provision would not be installed executable"; exit 1; }
grep -q 'INSTALL_BIN) ./files/etc/init.d/pon-network-guard' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-network-guard would not be installed executable"; exit 1; }
grep -q 'pon-network-guard enable' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-network-guard would not be enabled at install time"; exit 1; }
# postinst is skipped while the rootfs is assembled (IPKG_INSTROOT is set), so
# the boot symlink has to be part of the image or the guard never runs on a
# freshly flashed router.
grep -q 'rc.d/S11pon-network-guard' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-network-guard is not enabled inside the image"; exit 1; }
grep -q 'INSTALL_BIN) ./files/etc/uci-defaults/95-pon-network-guard' package/pon-onu-backup/Makefile \
  || { echo "ERROR: the pon-network-guard enable fallback is not installed"; exit 1; }
[ -f package/pon-onu-backup/files/etc/uci-defaults/95-pon-network-guard ] \
  || { echo "ERROR: the pon-network-guard enable fallback is missing"; exit 1; }
grep -q '^START=11$' package/pon-onu-backup/files/etc/init.d/pon-network-guard \
  || { echo "ERROR: pon-network-guard must run before netifd (START=11)"; exit 1; }
grep -q 'b.disabled = running && healthy' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  && { echo "ERROR: DaeStudio start button is still disabled from status"; exit 1; }
grep -q 'b.disabled = false' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio header buttons can be stuck disabled"; exit 1; }
grep -q 'function withTimeout' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio lost the RPC timeout wrapper"; exit 1; }
grep -q 'var restore = function' package/daed-next/files/www/luci-static/resources/view/daestudio/studio.js \
  || { echo "ERROR: DaeStudio service handler cannot re-enable buttons"; exit 1; }
grep -q 'etc/config/pon-onu-backup' package/pon-onu-backup/Makefile \
  || { echo "ERROR: pon-onu-backup config is not a conffile"; exit 1; }

echo "==> done: IP=$LAN_IP theme=vantage wifi=hanzi dhcp=2 sequential=on"
