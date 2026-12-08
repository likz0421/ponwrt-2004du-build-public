include $(TOPDIR)/rules.mk

# The aarch64_cortex-a53 binary is the one published by this project's own
# Release, not a locally rebuilt one: the Release workflow rewrites
# Cargo.toml's version from the tag before compiling, and that version is what
# the CLI reports in `update check`. Rebuilding the sources here would stamp
# 1.0.0 into the binary and make it try to reinstall itself forever.
#
# Files are unpacked by scripts/diy-part1.sh from the SHA256-pinned package,
# so nothing binary lives in this repository.
PKG_NAME:=pon-onu-backup
PKG_VERSION:=1.0.14
PKG_RELEASE:=2
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=likz0421
PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk

define Package/pon-onu-backup
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=PON
  TITLE:=PON/ONU one-click manager, backup and restore
  URL:=https://github.com/likz0421/openwrt-pon-onu-backup
  DEPENDS:=+uci +jshn +nand-utils
endef

define Package/pon-onu-backup/description
 One-click internet provisioning, full UCI and board-identity backup/restore,
 live link status and self-update for the pbs05 PON and naoki66 ONU plugin
 families. The binary is a static aarch64 musl build taken from the project's
 own GitHub Release.
endef

define Package/pon-onu-backup/conffiles
/etc/config/pon-onu-backup
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/pon-onu-backup/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/usr/libexec $(1)/etc/config \
		$(1)/etc/init.d
	$(INSTALL_BIN) ./files/usr/sbin/pon-onu-backup $(1)/usr/sbin/pon-onu-backup
	$(INSTALL_BIN) ./files/usr/libexec/pon-onu-backup-identity $(1)/usr/libexec/pon-onu-backup-identity
	$(INSTALL_BIN) ./files/usr/libexec/pon-provision $(1)/usr/libexec/pon-provision
	$(INSTALL_BIN) ./files/etc/init.d/pon-network-guard $(1)/etc/init.d/pon-network-guard
	$(INSTALL_DATA) ./files/etc/config/pon-onu-backup $(1)/etc/config/pon-onu-backup
endef

# The guard must run on every boot, including the very first one, and the
# image is built with the init script already present but not enabled.
define Package/pon-onu-backup/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/pon-network-guard enable 2>/dev/null
exit 0
endef

define Package/pon-onu-backup/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/pon-network-guard disable 2>/dev/null
exit 0
endef

$(eval $(call BuildPackage,pon-onu-backup))
