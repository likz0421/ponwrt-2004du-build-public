include $(TOPDIR)/rules.mk

PKG_NAME:=dae
PKG_VERSION:=2.1.3
PKG_RELEASE:=1
PKG_LICENSE:=AGPL-3.0-only

include $(INCLUDE_DIR)/package.mk

define Package/dae
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=Web Servers/Proxies
  TITLE:=dae eBPF transparent proxy core (official static arm64 binary)
  URL:=https://github.com/daeuniverse/dae
  DEPENDS:=+kmod-sched-core +kmod-sched-bpf +kmod-veth +kmod-nft-queue \
           +kmod-nfnetlink-queue +ca-bundle +v2ray-geoip +v2ray-geosite
endef

define Package/dae/description
  Pinned official dae v2.1.3 arm64 static binary. The service ships disabled:
  configure nodes in DaeStudio and enable it explicitly.
endef

define Package/dae/conffiles
/etc/config/dae
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/dae/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d $(1)/etc/config $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/usr/bin/dae $(1)/usr/bin/dae
	$(INSTALL_BIN) ./files/etc/init.d/dae $(1)/etc/init.d/dae
	$(INSTALL_DATA) ./files/etc/config/dae $(1)/etc/config/dae
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-dae-off $(1)/etc/uci-defaults/99-dae-off
endef

$(eval $(call BuildPackage,dae))
