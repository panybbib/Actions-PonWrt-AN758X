local sys = require "luci.sys"
local network = require "luci.model.network".init()
local ifaces = sys.net:devices()
local m, s, o

m = Map("pppoe", translate("PPPoE Relay"))
m.description = translate("Opening the PPPoE relay allows devices in the Intranet to create a separate PPPoE connection that can cross NAT.")
s = m:section(TypedSection, "pppoe_relay")
s.addremove = true
s.anonymous = true
s.template = "cbi/tblsection"

o = s:option(Flag, "enabled", translate("Enabled"))
o.rmempty = false

local function add_interfaces(option)
	for _, iface in ipairs(ifaces) do
		if iface ~= "lo" and not iface:match("^ifb.*") and not iface:match("^gre.*") then
			local nets = network:get_interface(iface)
			nets = nets and nets:get_networks() or {}
			for k, v in pairs(nets) do
				nets[k] = v.sid
			end
			nets = table.concat(nets, ",")
			option:value(iface, (#nets > 0) and ("%s (%s)" % { iface, nets }) or iface)
		end
	end
end

o = s:option(ListValue, "server_interface", translate("Server Interface"))
add_interfaces(o)
o.rmempty = true

o = s:option(ListValue, "client_interface", translate("Client Interface"))
add_interfaces(o)
o.rmempty = true

o = s:option(Button, "is_run", translate("Check"))
function o.write(self, section)
	local running = (sys.call("pgrep -x pppoe-relay >/dev/null") == 0)
	o.description = "<script>alert('" .. translate(running and "RUNNING" or "NOT RUNNING") .. "');</script>"
end

return m
