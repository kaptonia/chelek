// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

/// The schedule's arithmetic (charter/1 s4, s5), standing apart from the
/// company so that the company's code stays under EIP-170: the count of a
/// mask's watched minutes, the walk that finds a proposal's deadline and
/// expiry, and the calendar bound. No storage, no owner, no entry that
/// writes, no value accepted: three pure functions, deployed once per chain
/// by whoever first needs them through the public deployer under
/// keccak256("chelek/1/clock"). A company hands them its own schedule and
/// takes their answers; the answers are those of charter/1 for a mask of
/// which `n` minutes are watched, `n` at least 1, an offset under a week
/// and a window at least 1, and mean nothing for any other arguments.
contract ChelekClock {
    uint256 internal constant WEEK = 10080;
    uint256 internal constant SHIFT = 4320;

    /// charter/1 s4: how many minutes of the week the mask watches.
    function count(uint256[40] calldata m) external pure returns (uint256 n) {
        for (uint256 k = 0; k < 40; k++) {
            n += _popcount(m[k]);
        }
    }

    /// charter/1 s5.2: the least T with A(t, T) = w, walked by minutes, words and weeks.
    function walk(uint256[40] calldata m, uint256 offset, uint256 n, uint256 t, uint256 w)
        external
        pure
        returns (uint256)
    {
        uint256 rem = w;
        uint256 cur = t;
        {
            uint256 i0 = _minute(cur, offset);
            if ((m[i0 >> 8] >> (i0 & 255)) & 1 == 1) {
                uint256 s = 60 - cur % 60;
                if (rem <= s) return cur + rem;
                rem -= s;
                cur += s;
            } else {
                cur += 60 - cur % 60;
            }
        }
        uint256 perWeek = n * 60;
        if (rem > perWeek) {
            uint256 wk = (rem - 1) / perWeek;
            rem -= wk * perWeek;
            cur += wk * WEEK * 60;
        }
        while (true) {
            uint256 i = _minute(cur, offset);
            uint256 k = i >> 8;
            uint256 b = i & 255;
            uint256 span = k == 39 ? 96 : 256;
            uint256 wd = m[k] >> b;
            uint256 cnt = _popcount(wd) * 60;
            if (rem > cnt) {
                rem -= cnt;
                cur += (span - b) * 60;
                continue;
            }
            while (true) {
                if (wd & 1 == 1) {
                    if (rem <= 60) return cur + rem;
                    rem -= 60;
                }
                wd >>= 1;
                cur += 60;
            }
        }
        return 0; // unreachable
    }

    /// For every watched minute p (rank j), the span from the start of the
    /// minute after p is (lead - p - 1) * 60 + r, lead being the (q + 1)-th
    /// watched minute after p, w = 60 q + r with 1 <= r <= 60; the greatest
    /// over all p is the bound, a p followed by a watched minute never
    /// exceeding the gap start after it.
    function bound(uint256[40] calldata m, uint256 n, uint256 w) external pure returns (uint256 best) {
        if (n == WEEK) return w;
        uint256 q = (w - 1) / 60;
        uint256 r = w - 60 * q;
        uint256 pk = 39;
        while (m[pk] == 0) pk--;
        uint256 prevAbs = (pk << 8) + _log2(m[pk]);
        uint256 lk;
        uint256 lx;
        uint256 leadWeek = 1 + q / n;
        {
            uint256 want = q % n;
            uint256 acc;
            for (lk = 0; lk < 40; lk++) {
                uint256 c = _popcount(m[lk]);
                if (acc + c > want) break;
                acc += c;
            }
            lx = m[lk];
            for (uint256 s = acc; s < want; s++) {
                lx &= lx - 1;
            }
        }
        uint256 tk;
        uint256 tx = m[0];
        unchecked {
            for (uint256 j = 0; j < n; j++) {
                while (lx == 0) {
                    lk++;
                    if (lk == 40) {
                        lk = 0;
                        leadWeek++;
                    }
                    lx = m[lk];
                }
                uint256 llow = lx & (~lx + 1);
                uint256 leadAbs = leadWeek * WEEK + (lk << 8) + _log2(llow);
                lx ^= llow;
                uint256 span = (leadAbs - prevAbs - 1) * 60 + r;
                if (span > best) best = span;
                while (tx == 0) {
                    tk++;
                    tx = m[tk];
                }
                uint256 tlow = tx & (~tx + 1);
                prevAbs = WEEK + (tk << 8) + _log2(tlow);
                tx ^= tlow;
            }
        }
    }

    /// charter/1 s4.1
    function _minute(uint256 t, uint256 offset) internal pure returns (uint256) {
        return (t / 60 + offset + SHIFT) % WEEK;
    }

    function _popcount(uint256 x) internal pure returns (uint256) {
        x = x - ((x >> 1) & 0x5555555555555555555555555555555555555555555555555555555555555555);
        x = (x & 0x3333333333333333333333333333333333333333333333333333333333333333)
            + ((x >> 2) & 0x3333333333333333333333333333333333333333333333333333333333333333);
        x = (x + (x >> 4)) & 0x0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f;
        x = (x & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff)
            + ((x >> 8) & 0x00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff00ff);
        x = (x & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff)
            + ((x >> 16) & 0x0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff0000ffff);
        x = (x & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff)
            + ((x >> 32) & 0x00000000ffffffff00000000ffffffff00000000ffffffff00000000ffffffff);
        x = (x & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff)
            + ((x >> 64) & 0x0000000000000000ffffffffffffffff0000000000000000ffffffffffffffff);
        x = (x & 0x00000000000000000000000000000000ffffffffffffffffffffffffffffffff) + (x >> 128);
        return x;
    }

    function _log2(uint256 x) internal pure returns (uint256 r) {
        if (x >> 128 != 0) {
            x >>= 128;
            r += 128;
        }
        if (x >> 64 != 0) {
            x >>= 64;
            r += 64;
        }
        if (x >> 32 != 0) {
            x >>= 32;
            r += 32;
        }
        if (x >> 16 != 0) {
            x >>= 16;
            r += 16;
        }
        if (x >> 8 != 0) {
            x >>= 8;
            r += 8;
        }
        if (x >> 4 != 0) {
            x >>= 4;
            r += 4;
        }
        if (x >> 2 != 0) {
            x >>= 2;
            r += 2;
        }
        if (x >> 1 != 0) r += 1;
    }
}
