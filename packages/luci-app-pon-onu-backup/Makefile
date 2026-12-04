include $(TOPDIR)/rules.mk

# LuCI frontend for pon-onu-backup. Like the CLI package this is assembled by
# scripts/diy-part1.sh from the SHA256-pinned upstream package, so the menu
# entry, ACL and compiled translations are byte-identical to what the project
# publishes. luci.mk is not used on purpose: its po/ compiler needs the .po
# sources, and the Release only ships the compiled .lmo files.
PKG_NAME:=luci-app-pon-onu-backup
PKG_VERSION:=1.0.14
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only
PKG_MAINTAINER:=likz0421
PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-pon-onu-backup
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI PON/ONU backup, restore and setup
  URL:=https://github.com/likz0421/openwrt-pon-onu-backup
  DEPENDS:=+pon-onu-backup +luci-base +rpcd-mod-file +cgi-io
endef

define Package/luci-app-pon-onu-backup/description
 LuCI page for pon-onu-backup: live PON status, one-click provisioning,
 link control, backup/restore and self-update.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/luci-app-pon-onu-backup/install
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d \
		$(1)/www/luci-static/resources/view/pon-onu-backup \
		$(1)/usr/lib/lua/luci/i18n
	$(INSTALL_DATA) ./files/usr/share/luci/menu.d/luci-app-pon-onu-backup.json $(1)/usr/share/luci/menu.d/luci-app-pon-onu-backup.json
	$(INSTALL_DATA) ./files/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json $(1)/usr/share/rpcd/acl.d/luci-app-pon-onu-backup.json
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/pon-onu-backup/main.js $(1)/www/luci-static/resources/view/pon-onu-backup/main.js
	$(INSTALL_DATA) ./files/www/luci-static/resources/view/pon-onu-backup/style.css $(1)/www/luci-static/resources/view/pon-onu-backup/style.css
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh-cn.lmo
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh_Hans.lmo $(1)/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh_Hans.lmo
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh_cn.lmo $(1)/usr/lib/lua/luci/i18n/luci-app-pon-onu-backup.zh_cn.lmo
endef

$(eval $(call BuildPackage,luci-app-pon-onu-backup))
