local Discovery = dofile("plugins/opds.koplugin/calibrediscovery.lua")

local function u16(number)
    return string.char(math.floor(number / 256), number % 256)
end

local function record(name, kind, data)
    return name .. u16(kind) .. u16(1) .. "\0\0\0\120" .. u16(#data) .. data
end

local function reply(path)
    local service = "\8_calibre\4_tcp\5local\0"
    local service_pointer = "\192\12"
    local instance = "\5Books" .. service_pointer
    local txt = "path=" .. path
    return "\0\1\132\0" .. u16(1) .. u16(1) .. u16(0) .. u16(2)
        .. service .. u16(12) .. u16(1)
        .. record(service_pointer, 12, instance)
        .. record(instance, 33, "\0\0\0\0" .. u16(8080) .. "\4host\5local\0")
        .. record(instance, 16, string.char(#txt) .. txt)
end

describe("Calibre OPDS discovery", function()
    it("reads compressed names, the advertised port, and a URL prefix", function()
        assert.same({{ text = "Books", url = "http://192.168.1.20:8080/books/opds" }},
            Discovery.parseReply(reply("/books/opds"), "192.168.1.20"))
    end)

    it("uses the default path when TXT does not contain a usable path", function()
        assert.same({{ text = "Books", url = "http://192.168.1.20:8080/opds" }},
            Discovery.parseReply(reply("//other.host/opds"), "192.168.1.20"))
    end)

    it("rejects truncated replies and cyclic compression pointers", function()
        local packet = reply("/opds")
        for size = 0, #packet - 1 do
            assert.same({}, Discovery.parseReply(packet:sub(1, size), "192.168.1.20"))
        end
        local cycle = packet:sub(1, 12) .. "\192\12" .. packet:sub(15)
        assert.same({}, Discovery.parseReply(cycle, "192.168.1.20"))
    end)
end)
