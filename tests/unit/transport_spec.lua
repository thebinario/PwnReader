local Transport = require("pwnreader/core/transport")

describe("Transport.matchHostname", function()
    it("matches exact names case-insensitively", function()
        truthy(Transport.matchHostname("HackerOne.com", "hackerone.com"))
        falsy(Transport.matchHostname("hackerone.com", "other.com"))
    end)
    it("matches a single-label wildcard only", function()
        truthy(Transport.matchHostname("api.hackerone.com", "*.hackerone.com"))
        falsy(Transport.matchHostname("hackerone.com", "*.hackerone.com"))
        falsy(Transport.matchHostname("a.b.hackerone.com", "*.hackerone.com"))
        falsy(Transport.matchHostname("evil.com", "*.com"), "bare TLD wildcard must be rejected")
    end)
end)

describe("Transport hostname check", function()
    local function sock(cert) return { getpeercertificate = function() return cert end } end
    local function cert(san, cn)
        return {
            extensions = function() return san and { ["2.5.29.17"] = { dNSName = san } } or {} end,
            subject = function() return cn and { { name = "commonName", value = cn } } or {} end,
        }
    end
    it("prefers SAN and ignores CN when SAN is present", function()
        truthy(Transport._checkHostname(sock(cert({ "hackerone.com" }, "other")), "hackerone.com"))
        falsy(Transport._checkHostname(sock(cert({ "other.com" }, "hackerone.com")), "hackerone.com"))
    end)
    it("falls back to CN only when there is no SAN", function()
        truthy(Transport._checkHostname(sock(cert(nil, "hackerone.com")), "hackerone.com"))
        falsy(Transport._checkHostname(sock(cert(nil, "x.com")), "hackerone.com"))
    end)
    it("fails closed without a certificate", function()
        falsy(Transport._checkHostname(sock(nil), "hackerone.com"))
    end)
end)
