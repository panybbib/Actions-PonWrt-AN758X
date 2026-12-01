local sys = require "luci.sys"
local network = require "luci.model.network".init()
local ifaces = sys.net:devices()
local m, s, o

m = Map("pppoe-relay", translate("PPPoE Relay"))
m.description = translate("Opening the PPPoE relay allows devices in the Intranet to create a separate PPPoE connection that can cross NAT.")
s = m:section(TypedSection, "service")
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
	local server = m.uci:get("pppoe-relay", section, "server_interface") or ""
	local client = m.uci:get("pppoe-relay", section, "client_interface") or ""
	local running = (sys.call("pgrep -f " .. luci.util.shellquote("/usr/sbin/pppoe-relay -S " .. server .. " -C " .. client) .. " >/dev/null") == 0)
	o.description = "<script>alert('" .. translate(running and "RUNNING" or "NOT RUNNING") .. "');</script>"
end

return m
