#!/bin/bash
# Stage 1: third-party feeds and prebuilt/pinned payloads.
# Runs after cloning PonWrt, before ./scripts/feeds update -a.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT/openwrt"

VANTAGE_COMMIT="${VANTAGE_COMMIT:-ad03ef833f2b2c9c449d4aee4c108980fd33bed0}"
DAESTUDIO_COMMIT="${DAESTUDIO_COMMIT:-1769fbc835026c75ba6ed38a0d424357f93cdbce}"
APP_RUN_COMMIT="${APP_RUN_COMMIT:-a114f683c19bcac4b8c378048e94408bed183b2f}"
LUCI_FTTR_COMMIT="${LUCI_FTTR_COMMIT:-d4d547f0b556b4ef2847ae90aac194df7e73f9c5}"
AIROHA_NPU_COMMIT="${AIROHA_NPU_COMMIT:-b83f1f512cac695c8c74d2d31ec6549c611217ed}"
DAE_SHA256="${DAE_SHA256:-6580029b78c7c07a9b3cff5f893701a3a3e46b99a7df68306a93b47a5c976e74}"
DAE_VERSION="${DAE_VERSION:-2.1.3}"
PON_ONU_VERSION="${PON_ONU_VERSION:-1.0.14}"
PON_ONU_CLI_SHA256="${PON_ONU_CLI_SHA256:-a4f9690099ea17779d155b1fef55bfd0589f4133f941e494b44a05605dd80846}"
PON_ONU_LUCI_SHA256="${PON_ONU_LUCI_SHA256:-52c8924893aefa80880957d088471213878952b498b114d777fc05be46bcdee0}"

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

echo "==> DaeStudio panel (source-built, pinned, minimal LuCI)"
rm -rf /tmp/DaeStudio package/daed-next
git clone --depth 1 https://github.com/skylink9119/DaeStudio.git /tmp/DaeStudio
git -C /tmp/DaeStudio fetch --depth 1 origin "$DAESTUDIO_COMMIT" \
  || { echo "ERROR: pinned DaeStudio commit is not fetchable"; exit 1; }
git -C /tmp/DaeStudio checkout --detach "$DAESTUDIO_COMMIT"

# Upstream source is used unmodified. Its own api test suite encodes the
# fail-closed state.json contract (invalid state must never be accepted), so
# patching server.go here would break it. State recovery lives in our init
# script instead, which is the only place allowed to touch the file.
(
  cd /tmp/DaeStudio
  CGO_ENABLED=0 go test ./internal/api
  CGO_ENABLED=0 GOOS=linux GOARCH=arm64 make build
  file dist/daed-next | grep -q 'aarch64' \
    || { echo "ERROR: daed-next is not an arm64 binary"; exit 1; }
)

P="$ROOT/openwrt/package/daed-next"
mkdir -p "$P/files/usr/bin" "$P/files/etc/init.d" \
  "$P/files/etc/uci-defaults" "$P/files/usr/libexec/rpcd" \
  "$P/files/usr/share/luci/menu.d" "$P/files/usr/share/rpcd/acl.d" \
  "$P/files/www/luci-static/resources/view/daestudio"
cp "$ROOT/packages/daed-next/Makefile" "$P/Makefile"
cp /tmp/DaeStudio/dist/daed-next "$P/files/usr/bin/daed-next"
# Ours, not upstream's: identical procd parameters plus the state.json guard.
cp "$ROOT/packages/daed-next/files/etc/init.d/daed-next" "$P/files/etc/init.d/daed-next"
cp "$ROOT/packages/daed-next/files/usr/libexec/rpcd/luci.daedctl" "$P/files/usr/libexec/rpcd/luci.daedctl"
cp "$ROOT/packages/daed-next/files/usr/share/luci/menu.d/luci-app-daestudio.json" "$P/files/usr/share/luci/menu.d/luci-app-daestudio.json"
cp "$ROOT/packages/daed-next/files/usr/share/rpcd/acl.d/luci-app-daedctl.json" "$P/files/usr/share/rpcd/acl.d/luci-app-daedctl.json"
cp "$ROOT/packages/daed-next/files/www/luci-static/resources/view/daestudio/studio.js" "$P/files/www/luci-static/resources/view/daestudio/studio.js"
cp "$ROOT/packages/daed-next/files/etc/uci-defaults/99-daed-next-off" "$P/files/etc/uci-defaults/99-daed-next-off"
cp "$ROOT/packages/daed-next/files/etc/uci-defaults/98-daed-geodata" "$P/files/etc/uci-defaults/98-daed-geodata"
chmod 0755 "$P/files/usr/bin/daed-next" "$P/files/etc/init.d/daed-next" \
  "$P/files/usr/libexec/rpcd/luci.daedctl" \
  "$P/files/etc/uci-defaults/99-daed-next-off" "$P/files/etc/uci-defaults/98-daed-geodata"
[ -s "$P/files/usr/bin/daed-next" ] || { echo "ERROR: daed-next binary missing"; exit 1; }
[ -s "$P/files/www/luci-static/resources/view/daestudio/studio.js" ] \
  || { echo "ERROR: DaeStudio LuCI view missing"; exit 1; }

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

echo "==> pon-onu-backup (prebuilt aarch64 packages, SHA256 pinned)"
PON_ONU_BASE="https://github.com/likz0421/openwrt-pon-onu-backup/releases/download/v${PON_ONU_VERSION}"
PON_ONU_CLI_PKG="pon-onu-backup_${PON_ONU_VERSION}-1_aarch64_cortex-a53.ipk"
PON_ONU_LUCI_PKG="luci-app-pon-onu-backup_${PON_ONU_VERSION}-1_aarch64_cortex-a53.ipk"
rm -rf /tmp/pon-onu-src package/pon-onu-backup package/luci-app-pon-onu-backup
mkdir -p /tmp/pon-onu-src

# The published package is a tar.gz wrapping debian-binary/control.tar.gz/
# data.tar.gz, not an ar archive, so it is unwrapped in two steps. The SHA256
# check above pins the exact bytes, which is also why an unexpected layout is
# a hard failure instead of a silent partial install.
fetch_pononu() { # <package file> <sha256> <output dir>
	local pkg="$1" sha="$2" out="$3"

	curl -fL --retry 3 "$PON_ONU_BASE/$pkg" -o "/tmp/pon-onu-src/$pkg"
	echo "$sha  /tmp/pon-onu-src/$pkg" | sha256sum -c -

	mkdir -p "$out/data"
	tar -xzf "/tmp/pon-onu-src/$pkg" -C "$out" \
		|| { echo "ERROR: $pkg is not the expected tar.gz package layout"; exit 1; }
	[ -f "$out/data.tar.gz" ] || { echo "ERROR: $pkg has no data.tar.gz"; exit 1; }
	tar -xzf "$out/data.tar.gz" -C "$out/data"
}

fetch_pononu "$PON_ONU_CLI_PKG" "$PON_ONU_CLI_SHA256" /tmp/pon-onu-src/cli
fetch_pononu "$PON_ONU_LUCI_PKG" "$PON_ONU_LUCI_SHA256" /tmp/pon-onu-src/luci

P="$ROOT/openwrt/package/pon-onu-backup"
mkdir -p "$P/files/usr/sbin" "$P/files/usr/libexec" "$P/files/etc/config"
cp "$ROOT/packages/pon-onu-backup/Makefile" "$P/Makefile"
cp /tmp/pon-onu-src/cli/data/usr/sbin/pon-onu-backup "$P/files/usr/sbin/pon-onu-backup"
cp /tmp/pon-onu-src/cli/data/usr/libexec/pon-onu-backup-identity "$P/files/usr/libexec/pon-onu-backup-identity"
cp /tmp/pon-onu-src/cli/data/etc/config/pon-onu-backup "$P/files/etc/config/pon-onu-backup"
# The published package ships 0644 for both executables; that is a known
# upstream packaging bug (its install.sh chmods them afterwards). Fixing it
# here means a plain opkg install from the image is already usable.
chmod 0755 "$P/files/usr/sbin/pon-onu-backup" "$P/files/usr/libexec/pon-onu-backup-identity"

P="$ROOT/openwrt/package/luci-app-pon-onu-backup"
mkdir -p "$P/files"
cp "$ROOT/packages/luci-app-pon-onu-backup/Makefile" "$P/Makefile"
cp -a /tmp/pon-onu-src/luci/data/. "$P/files/"

# Patch main.js: add timeout to load() so a hanging CLI never blocks the page.
# The upstream v1.0.14 load() uses Promise.all with fs.exec calls; if the CLI
# hangs (e.g. PON link query timeout), Promise.all never resolves and the
# LuCI page is stuck on "loading" forever. Wrap each call with a timeout.
PON_JS="$P/files/www/luci-static/resources/view/pon-onu-backup/main.js"
python3 - "$PON_JS" <<'PYEOF'
import sys, re
p = sys.argv[1]
src = open(p, encoding='utf-8').read()

# Add withTimeout helper after the optional() function
helper = """
/* Timeout wrapper: if a CLI call hangs, resolve with fallback instead of
 * blocking the page forever. LuCI's fs.exec has no built-in timeout. */
function withTimeout(promise, ms, fallback) {
	function timeout() {
		return new Promise(function(resolve) {
			setTimeout(function() { resolve(fallback); }, ms);
		});
	}
	return Promise.race([promise, timeout()]);
}
"""
anchor = "function ensureStylesheet() {"
if helper.strip() not in src and anchor in src:
    src = src.replace(anchor, helper + "\n" + anchor, 1)

# Wrap run() calls in load() with withTimeout
old_load = """\tload: function() {
\t\t// 只做本地命令：status / link status / list / config show 都是毫秒级。
\t\t// 关键：绝不在页面加载时执行 `update check`——它会联网访问 GitHub API
\t\t// 并逐个尝试镜像，慢网/离线设备上耗时数十秒，触发 LuCI 的
\t\t// "XHR request timed out" 弹窗，整页像坏了一样。改为点按钮才检查。
\t\treturn Promise.all([
\t\t\trun([ 'status' ]),
\t\t\t// link status 依赖设备上的 ponctl/pondctl；它们若卡住不应阻塞整页
\t\t\toptional([ 'link', 'status' ], { detail: null }),
\t\t\trun([ 'list' ]),
\t\t\toptional([ 'config', 'show' ], {})
\t\t]).then(function(results) {"""
new_load = """\tload: function() {
\t\t// 只做本地命令：status / link status / list / config show 都是毫秒级。
\t\t// 关键：绝不在页面加载时执行 `update check`——它会联网访问 GitHub API
\t\t// 并逐个尝试镜像，慢网/离线设备上耗时数十秒，触发 LuCI 的
\t\t// "XHR request timed out" 弹窗，整页像坏了一样。改为点按钮才检查。
\t\t// 每个调用加 12 秒超时：CLI 挂起时不再阻塞整页，用 fallback 数据继续渲染。
\t\treturn Promise.all([
\t\t\twithTimeout(run([ 'status' ]), 12000, { version: '', backups: [] }),
\t\t\twithTimeout(optional([ 'link', 'status' ], { detail: null }), 12000, { detail: null }),
\t\t\twithTimeout(run([ 'list' ]), 12000, { backups: [] }),
\t\t\twithTimeout(optional([ 'config', 'show' ], {}), 12000, {})
\t\t]).then(function(results) {"""
if old_load in src:
    src = src.replace(old_load, new_load, 1)
    print("patched load() with timeout")
else:
    print("ERROR: load() pattern not found in main.js; upstream format changed?")
    sys.exit(1)

open(p, 'w', encoding='utf-8').write(src)
PYEOF

PON_ONU_BIN="$ROOT/openwrt/package/pon-onu-backup/files/usr/sbin/pon-onu-backup"
# e_machine of the ELF header must be 0xb7 (AArch64). Checking the raw header
# avoids depending on `file` and catches a wrong-architecture download that
# somehow still matched the checksum.
[ "$(od -An -tx1 -j18 -N2 "$PON_ONU_BIN" | tr -d ' \n')" = "b700" ] \
	|| { echo "ERROR: pon-onu-backup binary is not AArch64"; exit 1; }
[ -f "$ROOT/openwrt/package/pon-onu-backup/files/usr/libexec/pon-onu-backup-identity" ] \
	|| { echo "ERROR: pon-onu-backup identity helper missing"; exit 1; }
head -n 1 "$ROOT/openwrt/package/pon-onu-backup/files/usr/libexec/pon-onu-backup-identity" \
	| grep -qx '#!/bin/sh' \
	|| { echo "ERROR: pon-onu-backup identity helper has no shell shebang"; exit 1; }
[ -s "$P/files/www/luci-static/resources/view/pon-onu-backup/main.js" ] \
	|| { echo "ERROR: pon-onu-backup LuCI view missing"; exit 1; }
[ -s "$P/files/usr/share/luci/menu.d/luci-app-pon-onu-backup.json" ] \
	|| { echo "ERROR: pon-onu-backup LuCI menu missing"; exit 1; }
[ -s "$P/files/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json" ] \
	|| { echo "ERROR: pon-onu-backup LuCI ACL missing"; exit 1; }

echo "==> pinned source summary"
git -C /tmp/DaeStudio rev-parse --short HEAD
git -C /tmp/luci-app-run-src rev-parse --short HEAD
git -C /tmp/luci-app-fttr-src rev-parse --short HEAD
git -C /tmp/airoha-npu-src rev-parse --short HEAD
sha256sum /tmp/dae-release.tar.xz
