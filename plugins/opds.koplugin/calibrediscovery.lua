local socket = require("socket")

local Discovery = {}
local service = "_calibre._tcp.local"
-- Query PTR from an ephemeral port so responders send unicast replies (RFC 6762 §6.7).
local query = "\0\1\0\0\0\1\0\0\0\0\0\0"
    .. "\8_calibre\4_tcp\5local\0\0\12\0\1"

local function uint16(packet, pos)
    local hi, lo = packet:byte(pos, pos + 1)
    if lo then return hi * 256 + lo end
end

local function readName(packet, pos)
    local labels, next_pos, visited = {}, nil, {}
    while not visited[pos] do
        visited[pos] = true
        local len = packet:byte(pos)
        if not len then return end
        if len == 0 then return table.concat(labels, "."), next_pos or pos + 1 end
        if len >= 192 then
            local pointer = uint16(packet, pos)
            if not pointer then return end
            next_pos = next_pos or pos + 2
            pos = pointer - 49152 + 1
        elseif len <= 63 and pos + len <= #packet then
            labels[#labels + 1] = packet:sub(pos + 1, pos + len)
            pos = pos + len + 1
        else
            return
        end
    end
end

function Discovery.parseReply(packet, address)
    if #packet < 12 or uint16(packet, 1) ~= 1 or packet:byte(3) < 128 then return {} end
    local pos = 13
    for _ = 1, uint16(packet, 5) do
        local _, after_name = readName(packet, pos)
        if not after_name or after_name + 3 > #packet then return {} end
        pos = after_name + 4
    end

    local instances, ports, paths = {}, {}, {}
    local record_count = uint16(packet, 7) + uint16(packet, 9) + uint16(packet, 11)
    for _ = 1, record_count do
        local name, header = readName(packet, pos)
        if not header or header + 9 > #packet then return {} end
        local kind, size = uint16(packet, header), uint16(packet, header + 8)
        local data = header + 10
        pos = data + size
        if pos > #packet + 1 then return {} end
        local key = name:lower()
        if kind == 12 and key == service then
            local instance, end_pos = readName(packet, data)
            if end_pos and end_pos <= pos then
                instances[instance:lower()] = instance
            end
        elseif kind == 33 and size >= 7 then
            ports[key] = uint16(packet, data + 4)
        elseif kind == 16 then
            while data < pos do
                local len = packet:byte(data)
                if data + len >= pos then break end
                local value = packet:sub(data + 1, data + len)
                local path = value:match("^path=(/[^%c%s?#]*)$")
                if path and path:sub(1, 2) ~= "//" then
                    paths[key] = path
                end
                data = data + len + 1
            end
        end
    end

    local catalogs = {}
    for key, instance in pairs(instances) do
        local title = instance:match("^(.*)%._calibre%._tcp%.local$")
        local port = ports[key]
        if title and title ~= "" and not title:find("%c") and port and port > 0 then
            catalogs[#catalogs + 1] = {
                text = title,
                url = ("http://%s:%d%s"):format(address, port, paths[key] or "/opds"),
            }
        end
    end
    return catalogs
end

function Discovery.find()
    local udp = socket.udp4()
    if not udp then return {} end
    local catalogs, seen = {}, {}
    if udp:sendto(query, "224.0.0.251", 5353) then
        local deadline = socket.gettime() + 2
        while socket.gettime() < deadline do
            udp:settimeout(math.max(0, deadline - socket.gettime()))
            local packet, address, port = udp:receivefrom(9000)
            if not packet then break end
            if port == 5353 then
                for _, catalog in ipairs(Discovery.parseReply(packet, address)) do
                    if not seen[catalog.url] then
                        seen[catalog.url] = true
                        catalogs[#catalogs + 1] = catalog
                    end
                end
            end
        end
    end
    udp:close()
    table.sort(catalogs, function(a, b)
        if a.text == b.text then return a.url < b.url end
        return a.text < b.text
    end)
    return catalogs
end

return Discovery
