#include "core/crypto.h"

#include <array>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <random>
#include <sstream>

#ifdef _WIN32
#include <windows.h>
#include <wincrypt.h>
#endif

namespace blaze::crypto {

namespace {

inline uint32_t RotL(uint32_t v, unsigned int n) {
    return (v << n) | (v >> (32U - n));
}

inline uint32_t RotR(uint32_t v, unsigned int n) {
    return (v >> n) | (v << (32U - n));
}

inline uint64_t RotR64(uint64_t v, unsigned int n) {
    return (v >> n) | (v << (64U - n));
}

struct Sha512State {
    uint64_t h[8] = {
        0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
        0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL, 0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
    };
    uint64_t total_bytes = 0;
    uint8_t block[128]{};
    size_t block_len = 0;

    void ProcessBlock(const uint8_t b[128]) {
        static constexpr uint64_t kK[80] = {
            0x428a2f98d728ae22ULL, 0x7137449123ef65cdULL, 0xb5c0fbcfec4d3b2fULL, 0xe9b5dba58189dbbcULL,
            0x3956c25bf348b538ULL, 0x59f111f1b605d019ULL, 0x923f82a4af194f9bULL, 0xab1c5ed5da6d8118ULL,
            0xd807aa98a3030242ULL, 0x12835b0145706fbeULL, 0x243185be4ee4b28cULL, 0x550c7dc3d5ffb4e2ULL,
            0x72be5d74f27b896fULL, 0x80deb1fe3b1696b1ULL, 0x9bdc06a725c71235ULL, 0xc19bf174cf692694ULL,
            0xe49b69c19ef14ad2ULL, 0xefbe4786384f25e3ULL, 0x0fc19dc68b8cd5b5ULL, 0x240ca1cc77ac9c65ULL,
            0x2de92c6f592b0275ULL, 0x4a7484aa6ea6e483ULL, 0x5cb0a9dcbd41fbd4ULL, 0x76f988da831153b5ULL,
            0x983e5152ee66dfabULL, 0xa831c66d2db43210ULL, 0xb00327c898fb213fULL, 0xbf597fc7beef0ee4ULL,
            0xc6e00bf33da88fc2ULL, 0xd5a79147930aa725ULL, 0x06ca6351e003826fULL, 0x142929670a0e6e70ULL,
            0x27b70a8546d22ffcULL, 0x2e1b21385c26c926ULL, 0x4d2c6dfc5ac42aedULL, 0x53380d139d95b3dfULL,
            0x650a73548baf63deULL, 0x766a0abb3c77b2a8ULL, 0x81c2c92e47edaee6ULL, 0x92722c851482353bULL,
            0xa2bfe8a14cf10364ULL, 0xa81a664bbc423001ULL, 0xc24b8b70d0f89791ULL, 0xc76c51a30654be30ULL,
            0xd192e819d6ef5218ULL, 0xd69906245565a910ULL, 0xf40e35855771202aULL, 0x106aa07032bbd1b8ULL,
            0x19a4c116b8d2d0c8ULL, 0x1e376c085141ab53ULL, 0x2748774cdf8eeb99ULL, 0x34b0bcb5e19b48a8ULL,
            0x391c0cb3c5c95a63ULL, 0x4ed8aa4ae3418acbULL, 0x5b9cca4f7763e373ULL, 0x682e6ff3d6b2b8a3ULL,
            0x748f82ee5defb2fcULL, 0x78a5636f43172f60ULL, 0x84c87814a1f0ab72ULL, 0x8cc702081a6439ecULL,
            0x90befffa23631e28ULL, 0xa4506cebde82bde9ULL, 0xbef9a3f7b2c67915ULL, 0xc67178f2e372532bULL,
            0xca273eceea26619cULL, 0xd186b8c721c0c207ULL, 0xeada7dd6cde0eb1eULL, 0xf57d4f7fee6ed178ULL,
            0x06f067aa72176fbaULL, 0x0a637dc5a2c898a6ULL, 0x113f9804bef90daeULL, 0x1b710b35131c471bULL,
            0x28db77f523047d84ULL, 0x32caab7b40c72493ULL, 0x3c9ebe0a15c9bebcULL, 0x431d67c49c100d4cULL,
            0x4cc5d4becb3e42b6ULL, 0x597f299cfc657e2aULL, 0x5fcb6fab3ad6faecULL, 0x6c44198c4a475817ULL
        };

        uint64_t w[80]{};
        for (int i = 0; i < 16; ++i) {
            uint64_t val = 0;
            for (int j = 0; j < 8; ++j) val = (val << 8) | static_cast<uint64_t>(b[i * 8 + j]);
            w[i] = val;
        }
        for (int i = 16; i < 80; ++i) {
            uint64_t s0 = RotR64(w[i - 15], 1) ^ RotR64(w[i - 15], 8) ^ (w[i - 15] >> 7);
            uint64_t s1 = RotR64(w[i - 2], 19) ^ RotR64(w[i - 2], 61) ^ (w[i - 2] >> 6);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint64_t a = h[0], bb = h[1], c = h[2], d = h[3];
        uint64_t e = h[4], f = h[5], g = h[6], hh = h[7];
        for (int i = 0; i < 80; ++i) {
            uint64_t S1 = RotR64(e, 14) ^ RotR64(e, 18) ^ RotR64(e, 41);
            uint64_t ch = (e & f) ^ ((~e) & g);
            uint64_t temp1 = hh + S1 + ch + kK[i] + w[i];
            uint64_t S0 = RotR64(a, 28) ^ RotR64(a, 34) ^ RotR64(a, 39);
            uint64_t maj = (a & bb) ^ (a & c) ^ (bb & c);
            uint64_t temp2 = S0 + maj;

            hh = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = bb;
            bb = a;
            a = temp1 + temp2;
        }

        h[0] += a; h[1] += bb; h[2] += c; h[3] += d;
        h[4] += e; h[5] += f;  h[6] += g; h[7] += hh;
    }

    void Update(const uint8_t* data, size_t len) {
        total_bytes += static_cast<uint64_t>(len);
        size_t offset = 0;
        if (block_len > 0) {
            size_t need = 128 - block_len;
            size_t take = (len < need) ? len : need;
            std::memcpy(block + block_len, data, take);
            block_len += take;
            offset += take;
            if (block_len == 128) {
                ProcessBlock(block);
                block_len = 0;
            }
        }
        while (offset + 128 <= len) {
            ProcessBlock(data + offset);
            offset += 128;
        }
        if (offset < len) {
            block_len = len - offset;
            std::memcpy(block, data + offset, block_len);
        }
    }

    std::string FinalHex() {
        uint64_t hi_bits = total_bytes >> 61;
        uint64_t lo_bits = total_bytes << 3;
        block[block_len++] = 0x80;
        if (block_len > 112) {
            while (block_len < 128) block[block_len++] = 0;
            ProcessBlock(block);
            block_len = 0;
        }
        while (block_len < 112) block[block_len++] = 0;
        for (int i = 7; i >= 0; --i) {
            block[block_len++] = static_cast<uint8_t>((hi_bits >> (i * 8)) & 0xFF);
        }
        for (int i = 7; i >= 0; --i) {
            block[block_len++] = static_cast<uint8_t>((lo_bits >> (i * 8)) & 0xFF);
        }
        ProcessBlock(block);

        std::ostringstream oss;
        oss << std::hex << std::setfill('0');
        for (uint64_t word : h) {
            oss << std::setw(16) << word;
        }
        return oss.str();
    }
};

struct Sha1State {
    uint32_t h[5] = {0x67452301U, 0xEFCDAB89U, 0x98BADCFEU, 0x10325476U, 0xC3D2E1F0U};
    uint64_t total_bits = 0;
    uint8_t block[64]{};
    size_t block_len = 0;

    void ProcessBlock(const uint8_t b[64]) {
        uint32_t w[80];
        for (int i = 0; i < 16; ++i) {
            w[i] = (static_cast<uint32_t>(b[i * 4]) << 24) |
                   (static_cast<uint32_t>(b[i * 4 + 1]) << 16) |
                   (static_cast<uint32_t>(b[i * 4 + 2]) << 8) |
                   static_cast<uint32_t>(b[i * 4 + 3]);
        }
        for (int i = 16; i < 80; ++i) {
            w[i] = RotL(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        }

        uint32_t a = h[0], bb = h[1], c = h[2], d = h[3], e = h[4];
        for (int i = 0; i < 80; ++i) {
            uint32_t f = 0, k = 0;
            if (i < 20) {
                f = (bb & c) | ((~bb) & d);
                k = 0x5A827999U;
            } else if (i < 40) {
                f = bb ^ c ^ d;
                k = 0x6ED9EBA1U;
            } else if (i < 60) {
                f = (bb & c) | (bb & d) | (c & d);
                k = 0x8F1BBCDCU;
            } else {
                f = bb ^ c ^ d;
                k = 0xCA62C1D6U;
            }
            uint32_t temp = RotL(a, 5) + f + e + k + w[i];
            e = d;
            d = c;
            c = RotL(bb, 30);
            bb = a;
            a = temp;
        }

        h[0] += a;
        h[1] += bb;
        h[2] += c;
        h[3] += d;
        h[4] += e;
    }

    void Update(const uint8_t* data, size_t len) {
        total_bits += static_cast<uint64_t>(len) * 8ULL;
        size_t offset = 0;
        if (block_len > 0) {
            size_t need = 64 - block_len;
            size_t take = (len < need) ? len : need;
            std::memcpy(block + block_len, data, take);
            block_len += take;
            offset += take;
            if (block_len == 64) {
                ProcessBlock(block);
                block_len = 0;
            }
        }
        while (offset + 64 <= len) {
            ProcessBlock(data + offset);
            offset += 64;
        }
        if (offset < len) {
            block_len = len - offset;
            std::memcpy(block, data + offset, block_len);
        }
    }

    std::string FinalHex() {
        block[block_len++] = 0x80;
        if (block_len > 56) {
            while (block_len < 64) block[block_len++] = 0;
            ProcessBlock(block);
            block_len = 0;
        }
        while (block_len < 56) block[block_len++] = 0;
        for (int i = 7; i >= 0; --i) {
            block[block_len++] = static_cast<uint8_t>((total_bits >> (i * 8)) & 0xFF);
        }
        ProcessBlock(block);

        std::ostringstream oss;
        oss << std::hex << std::setfill('0');
        for (uint32_t word : h) {
            oss << std::setw(8) << word;
        }
        return oss.str();
    }
};

// RFC 1321 MD5 for standard Minecraft offline UUID v3 generation
std::array<uint8_t, 16> Md5Bytes(const std::string& input) {
    static constexpr uint32_t kS[64] = {
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20, 5,  9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
    };
    static constexpr uint32_t kK[64] = {
        0xd76aa478U, 0xe8c7b756U, 0x242070dbU, 0xc1bdceeeU, 0xf57c0fafU, 0x4787c62aU, 0xa8304613U, 0xfd469501U,
        0x698098d8U, 0x8b44f7afU, 0xffff5bb1U, 0x895cd7beU, 0x6b901122U, 0xfd987193U, 0xa679438eU, 0x49b40821U,
        0xf61e2562U, 0xc040b340U, 0x265e5a51U, 0xe9b6c7aaU, 0xd62f105dU, 0x02441453U, 0xd8a1e681U, 0xe7d3fbc8U,
        0x21e1cde6U, 0xc33707d6U, 0xf4d50d87U, 0x455a14edU, 0xa9e3e905U, 0xfcefa3f8U, 0x676f02d9U, 0x8d2a4c8aU,
        0xfffa3942U, 0x8771f681U, 0x6d9d6122U, 0xfde5380cU, 0xa4beea44U, 0x4bdecfa9U, 0xf6bb4b60U, 0xbebfbc70U,
        0x289b7ec6U, 0xeaa127faU, 0xd4ef3085U, 0x04881d05U, 0xd9d4d039U, 0xe6db99e5U, 0x1fa27cf8U, 0xc4ac5665U,
        0xf4292244U, 0x432aff97U, 0xab9423a7U, 0xfc93a039U, 0x655b59c3U, 0x8f0ccc92U, 0xffeff47dU, 0x85845dd1U,
        0x6fa87e4fU, 0xfe2ce6e0U, 0xa3014314U, 0x4e0811a1U, 0xf7537e82U, 0xbd3af235U, 0x2ad7d2bbU, 0xeb86d391U
    };

    std::vector<uint8_t> msg(input.begin(), input.end());
    uint64_t bit_len = static_cast<uint64_t>(msg.size()) * 8ULL;
    msg.push_back(0x80);
    while ((msg.size() % 64) != 56) msg.push_back(0);
    for (int i = 0; i < 8; ++i) {
        msg.push_back(static_cast<uint8_t>((bit_len >> (i * 8)) & 0xFF));
    }

    uint32_t a0 = 0x67452301U;
    uint32_t b0 = 0xefcdab89U;
    uint32_t c0 = 0x98badcfeU;
    uint32_t d0 = 0x10325476U;

    for (size_t offset = 0; offset < msg.size(); offset += 64) {
        uint32_t m[16];
        for (int i = 0; i < 16; ++i) {
            m[i] = static_cast<uint32_t>(msg[offset + i * 4]) |
                   (static_cast<uint32_t>(msg[offset + i * 4 + 1]) << 8) |
                   (static_cast<uint32_t>(msg[offset + i * 4 + 2]) << 16) |
                   (static_cast<uint32_t>(msg[offset + i * 4 + 3]) << 24);
        }
        uint32_t A = a0, B = b0, C = c0, D = d0;
        for (int i = 0; i < 64; ++i) {
            uint32_t F = 0, g = 0;
            if (i < 16) {
                F = (B & C) | ((~B) & D);
                g = static_cast<uint32_t>(i);
            } else if (i < 32) {
                F = (D & B) | ((~D) & C);
                g = static_cast<uint32_t>((5 * i + 1) % 16);
            } else if (i < 48) {
                F = B ^ C ^ D;
                g = static_cast<uint32_t>((3 * i + 5) % 16);
            } else {
                F = C ^ (B | (~D));
                g = static_cast<uint32_t>((7 * i) % 16);
            }
            F = F + A + kK[i] + m[g];
            A = D;
            D = C;
            C = B;
            B = B + RotL(F, kS[i]);
        }
        a0 += A;
        b0 += B;
        c0 += C;
        d0 += D;
    }

    std::array<uint8_t, 16> out{};
    uint32_t words[4] = {a0, b0, c0, d0};
    for (int i = 0; i < 4; ++i) {
        out[i * 4 + 0] = static_cast<uint8_t>(words[i] & 0xFF);
        out[i * 4 + 1] = static_cast<uint8_t>((words[i] >> 8) & 0xFF);
        out[i * 4 + 2] = static_cast<uint8_t>((words[i] >> 16) & 0xFF);
        out[i * 4 + 3] = static_cast<uint8_t>((words[i] >> 24) & 0xFF);
    }
    return out;
}

} // namespace

std::string Sha1Hex(const uint8_t* data, size_t len) {
    Sha1State st;
    if (data && len > 0) st.Update(data, len);
    return st.FinalHex();
}

std::string Sha1Hex(const std::string& data) {
    return Sha1Hex(reinterpret_cast<const uint8_t*>(data.data()), data.size());
}

std::optional<std::string> Sha1FileHex(const std::filesystem::path& path) {
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return std::nullopt;
    Sha1State st;
    std::array<uint8_t, 65536> buf{};
    while (ifs) {
        ifs.read(reinterpret_cast<char*>(buf.data()), static_cast<std::streamsize>(buf.size()));
        std::streamsize n = ifs.gcount();
        if (n > 0) st.Update(buf.data(), static_cast<size_t>(n));
    }
    return st.FinalHex();
}

std::optional<std::string> Sha512FileHex(const std::filesystem::path& path) {
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) return std::nullopt;
    Sha512State st;
    std::array<uint8_t, 65536> buf{};
    while (ifs) {
        ifs.read(reinterpret_cast<char*>(buf.data()), static_cast<std::streamsize>(buf.size()));
        std::streamsize n = ifs.gcount();
        if (n > 0) st.Update(buf.data(), static_cast<size_t>(n));
    }
    return st.FinalHex();
}

std::array<uint8_t, 32> Sha256Bytes(const std::string& data) {
    static constexpr uint32_t kK[64] = {
        0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U, 0x923f82a4U, 0xab1c5ed5U,
        0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U, 0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U,
        0xe49b69c1U, 0xefbe4786U, 0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
        0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U, 0x06ca6351U, 0x14292967U,
        0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U, 0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U,
        0xa2bfe8a1U, 0xa81a664bU, 0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U,
        0x19a4c116U, 0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU, 0x5b9cca4fU, 0x682e6ff3U,
        0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U, 0x90befffaU, 0xa4506cebU, 0xbef9a3f7U, 0xc67178f2U
    };

    uint32_t h[8] = {
        0x6a09e667U, 0xbb67ae85U, 0x3c6ef372U, 0xa54ff53aU,
        0x510e527fU, 0x9b05688cU, 0x1f83d9abU, 0x5be0cd19U
    };

    std::vector<uint8_t> msg(data.begin(), data.end());
    uint64_t bit_len = static_cast<uint64_t>(msg.size()) * 8ULL;
    msg.push_back(0x80);
    while ((msg.size() % 64) != 56) msg.push_back(0x00);
    for (int i = 7; i >= 0; --i) {
        msg.push_back(static_cast<uint8_t>((bit_len >> (i * 8)) & 0xFF));
    }

    for (size_t offset = 0; offset < msg.size(); offset += 64) {
        uint32_t w[64]{};
        for (int i = 0; i < 16; ++i) {
            w[i] = (static_cast<uint32_t>(msg[offset + i * 4]) << 24) |
                   (static_cast<uint32_t>(msg[offset + i * 4 + 1]) << 16) |
                   (static_cast<uint32_t>(msg[offset + i * 4 + 2]) << 8) |
                   static_cast<uint32_t>(msg[offset + i * 4 + 3]);
        }
        for (int i = 16; i < 64; ++i) {
            uint32_t s0 = RotR(w[i - 15], 7) ^ RotR(w[i - 15], 18) ^ (w[i - 15] >> 3);
            uint32_t s1 = RotR(w[i - 2], 17) ^ RotR(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint32_t a = h[0], b = h[1], c = h[2], d = h[3];
        uint32_t e = h[4], f = h[5], g = h[6], hh = h[7];

        for (int i = 0; i < 64; ++i) {
            uint32_t S1 = RotR(e, 6) ^ RotR(e, 11) ^ RotR(e, 25);
            uint32_t ch = (e & f) ^ ((~e) & g);
            uint32_t temp1 = hh + S1 + ch + kK[i] + w[i];
            uint32_t S0 = RotR(a, 2) ^ RotR(a, 13) ^ RotR(a, 22);
            uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t temp2 = S0 + maj;

            hh = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = b;
            b = a;
            a = temp1 + temp2;
        }

        h[0] += a; h[1] += b; h[2] += c; h[3] += d;
        h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
    }

    std::array<uint8_t, 32> out{};
    for (int i = 0; i < 8; ++i) {
        out[i * 4 + 0] = static_cast<uint8_t>((h[i] >> 24) & 0xFF);
        out[i * 4 + 1] = static_cast<uint8_t>((h[i] >> 16) & 0xFF);
        out[i * 4 + 2] = static_cast<uint8_t>((h[i] >> 8) & 0xFF);
        out[i * 4 + 3] = static_cast<uint8_t>(h[i] & 0xFF);
    }
    return out;
}

std::string OfflineMinecraftUuid(const std::string& username) {
    auto hash = Md5Bytes("OfflinePlayer:" + username);
    // RFC 4122 version 3 (MD5) & variant 1
    hash[6] = static_cast<uint8_t>((hash[6] & 0x0F) | 0x30);
    hash[8] = static_cast<uint8_t>((hash[8] & 0x3F) | 0x80);

    std::ostringstream oss;
    oss << std::hex << std::setfill('0');
    for (int i = 0; i < 16; ++i) {
        if (i == 4 || i == 6 || i == 8 || i == 10) oss << '-';
        oss << std::setw(2) << static_cast<int>(hash[i]);
    }
    return oss.str();
}

std::string Base64Encode(const std::vector<uint8_t>& bytes) {
    static constexpr char kTable[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((bytes.size() + 2) / 3) * 4);
    size_t i = 0;
    while (i + 3 <= bytes.size()) {
        uint32_t v = (static_cast<uint32_t>(bytes[i]) << 16) |
                     (static_cast<uint32_t>(bytes[i + 1]) << 8) |
                     static_cast<uint32_t>(bytes[i + 2]);
        out.push_back(kTable[(v >> 18) & 63]);
        out.push_back(kTable[(v >> 12) & 63]);
        out.push_back(kTable[(v >> 6) & 63]);
        out.push_back(kTable[v & 63]);
        i += 3;
    }
    if (i < bytes.size()) {
        uint32_t v = static_cast<uint32_t>(bytes[i]) << 16;
        if (i + 1 < bytes.size()) v |= static_cast<uint32_t>(bytes[i + 1]) << 8;
        out.push_back(kTable[(v >> 18) & 63]);
        out.push_back(kTable[(v >> 12) & 63]);
        out.push_back(i + 1 < bytes.size() ? kTable[(v >> 6) & 63] : '=');
        out.push_back('=');
    }
    return out;
}

std::string Base64UrlEncode(const uint8_t* data, size_t len) {
    std::vector<uint8_t> vec(data, data + len);
    std::string b64 = Base64Encode(vec);
    std::string out;
    out.reserve(b64.size());
    for (char c : b64) {
        if (c == '+') out.push_back('-');
        else if (c == '/') out.push_back('_');
        else if (c != '=') out.push_back(c);
    }
    return out;
}

std::string GeneratePkceVerifier() {
    std::array<uint8_t, 32> rnd{};
    std::random_device rd;
    for (size_t i = 0; i < rnd.size(); i += 4) {
        uint32_t v = rd();
        rnd[i + 0] = static_cast<uint8_t>(v & 0xFF);
        rnd[i + 1] = static_cast<uint8_t>((v >> 8) & 0xFF);
        rnd[i + 2] = static_cast<uint8_t>((v >> 16) & 0xFF);
        rnd[i + 3] = static_cast<uint8_t>((v >> 24) & 0xFF);
    }
    return Base64UrlEncode(rnd.data(), rnd.size());
}

std::string ComputePkceChallenge(const std::string& verifier) {
    auto digest = Sha256Bytes(verifier);
    return Base64UrlEncode(digest.data(), digest.size());
}

std::optional<std::vector<uint8_t>> Base64Decode(const std::string& b64) {
    static const auto decode_char = [](unsigned char c) -> int {
        if (c >= 'A' && c <= 'Z') return c - 'A';
        if (c >= 'a' && c <= 'z') return c - 'a' + 26;
        if (c >= '0' && c <= '9') return c - '0' + 52;
        if (c == '+') return 62;
        if (c == '/') return 63;
        return -1;
    };

    std::vector<uint8_t> out;
    out.reserve((b64.size() * 3) / 4);
    int val = 0;
    int valb = -8;
    for (unsigned char c : b64) {
        if (c == '=') break;
        if (c == '\r' || c == '\n' || c == ' ' || c == '\t') continue;
        int d = decode_char(c);
        if (d < 0) return std::nullopt;
        val = (val << 6) + d;
        valb += 6;
        if (valb >= 0) {
            out.push_back(static_cast<uint8_t>((val >> valb) & 0xFF));
            valb -= 8;
        }
    }
    return out;
}

std::string ProtectSecret(const std::string& plaintext) {
    if (plaintext.empty()) return {};
#ifdef _WIN32
    DATA_BLOB in_blob{};
    in_blob.pbData = reinterpret_cast<BYTE*>(const_cast<char*>(plaintext.data()));
    in_blob.cbData = static_cast<DWORD>(plaintext.size());
    DATA_BLOB out_blob{};
    if (CryptProtectData(&in_blob, L"BlazeLauncherToken", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out_blob)) {
        std::vector<uint8_t> bytes(out_blob.pbData, out_blob.pbData + out_blob.cbData);
        LocalFree(out_blob.pbData);
        return "dpapi:" + Base64Encode(bytes);
    }
#endif
    std::vector<uint8_t> raw(plaintext.begin(), plaintext.end());
    return "b64:" + Base64Encode(raw);
}

std::string UnprotectSecret(const std::string& protected_str) {
    if (protected_str.empty()) return {};
#ifdef _WIN32
    if (protected_str.rfind("dpapi:", 0) == 0) {
        auto decoded = Base64Decode(protected_str.substr(6));
        if (!decoded || decoded->empty()) return {};
        DATA_BLOB in_blob{};
        in_blob.pbData = decoded->data();
        in_blob.cbData = static_cast<DWORD>(decoded->size());
        DATA_BLOB out_blob{};
        if (CryptUnprotectData(&in_blob, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out_blob)) {
            std::string result(reinterpret_cast<const char*>(out_blob.pbData), out_blob.cbData);
            LocalFree(out_blob.pbData);
            return result;
        }
        return {};
    }
#endif
    if (protected_str.rfind("b64:", 0) == 0) {
        auto decoded = Base64Decode(protected_str.substr(4));
        if (!decoded) return {};
        return std::string(decoded->begin(), decoded->end());
    }
    return protected_str;
}

} // namespace blaze::crypto
