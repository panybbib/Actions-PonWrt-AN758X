include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for PPPoE Relay
LUCI_DEPENDS:=+luci-compat +rp-pppoe-common +rp-pppoe-relay

# Use the active LuCI feed's build infrastructure while keeping this package
# source under version control in the firmware repository.
include $(TOPDIR)/feeds/luci/luci.mk
