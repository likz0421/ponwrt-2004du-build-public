include $(TOPDIR)/rules.mk

PKG_NAME:=daed-next
PKG_VERSION:=2.0.9
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/daed-next
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=Web Servers/Proxies
  TITLE:=DaeStudio management panel (daed-next)
  URL:=https://github.com/skylink9119/DaeStudio
  DEPENDS:=+dae +jsonfilter
endef

define Package/daed-next/description
  DaeStudio panel compiled into the firmware from source. The procd service
  is disabled by default. The LuCI page shows live service and core state,
  offers start/stop/restart, checks the GitHub Release for a newer panel
  version, tails the panel and core logs, and runs a system doctor. The panel
  itself is never embedded; it opens in its own tab on port 2023.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/daed-next/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d \
		$(1)/etc/uci-defaults $(1)/usr/libexec/rpcd \
		$(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d \
		$(1)/www/luci-static/resources/view/daestudio
	$(INSTALL_BIN) ./files/usr/bin/daed-next $(1)/usr/bin/daed-next
	$(INSTALL_BIN) ./files/etc/init.d/daed-next $(1)/etc/init.d/daed-next
	$(INSTALL_BIN) ./files/usr/libexec/rpcd/luci.daedctl $(1)/usr/libexec/rpcd/luci.daedctl
	$(INSTALL_DATA) ./files/usr/share/luci/menu.d/luci-app-daestudio.json $(1)/usr/share/luci/menu.d/luci-app-daestudio.json
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/luci-app-daedctl.json $(1)/usr/share/rpcd/acl.d/luci-app-daedctl.json
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/daestudio/studio.js $(1)/www/luci-static/resources/view/daestudio/studio.js
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-daed-next-off $(1)/etc/uci-defaults/99-daed-next-off
	$(INSTALL_BIN) ./files/etc/uci-defaults/98-daed-geodata $(1)/etc/uci-defaults/98-daed-geodata
endef

$(eval $(call BuildPackage,daed-next))
