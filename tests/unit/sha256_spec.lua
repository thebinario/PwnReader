local Sha256 = require("pwnreader/core/sha256")

describe("Sha256", function()
    it("matches the FIPS 180-4 / NIST vectors", function()
        eq(Sha256.hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        eq(Sha256.hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        eq(Sha256.hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        eq(Sha256.hex(string.rep("a", 1000000)), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    end)
    it("handles padding boundaries and binary data (digests from Python hashlib)", function()
        local ref = {
            [55] = "d5e285683cd4efc02d021a5c62014694958901005d6f71e89e0989fac77e4072",
            [56] = "04c26261370ee7541549d16dee320c723e3fd14671e66a099afe0a377c16888e",
            [64] = "7ce100971f64e7001e8fe5a51973ecdfe1ced42befe7ee8d5fd6219506b5393c",
            [65] = "9537c5fdf120482f7d58d25e9ed583f52c02b4e304ea814db1633ad565aed7e9",
            [128] = "24da1b81d0b16df6428eee73c69fcb2a93c76bc6df706f0c6670fe6bfe800464",
        }
        for n, digest in pairs(ref) do eq(Sha256.hex(string.rep("x", n)), digest, "n=" .. n) end
        eq(Sha256.hex("\0\255\128"), "f742b965f156c10374bc23aea96e3a8aff8facd6fc079defeaa30219ad86f211")
    end)
end)
