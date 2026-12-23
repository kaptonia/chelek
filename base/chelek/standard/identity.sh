#!/bin/sh
# Recomputes the standard's identity from the pinned compile and compares it
# with CODEHASH.md's current table. Always from a clean build: a script
# compiled before a change of src/ can carry the creation code of before.
set -e
cd "$(dirname "$0")"
forge clean
forge build --silent
out=$(forge script script/Identity.s.sol 2>/dev/null | grep -E "^  (logicInitcodeHash|logic|proxyCodeHash|walletInitcodeHash|walletLogic|walletCodeHash|ledgerInitcodeHash|ledgerLogic|ledgerCodeHash|bookInitcodeHash|bookLogic|bookCodeHash|clockInitcodeHash|clock|clockCodeHash|copiesInitcodeHash|copies|copiesCodeHash) " | sed 's/^  //')
if [ -z "$out" ]; then
  echo "identity: the script printed no identity lines (run forge clean; forge build first)" >&2
  exit 1
fi
echo "$out"
# the book knows a company and its wallet by the two logic addresses just computed
for pair in "logic COMPANY_LOGIC" "walletLogic WALLET_LOGIC"; do
  set -- $pair
  want=$(echo "$out" | awk -v k="$1" '$1==k{print $2}')
  have=$(grep -oE "$2 = 0x[0-9a-fA-F]{40}" src/ChelekBook.sol | grep -oE '0x[0-9a-fA-F]{40}')
  if [ "$want" != "$have" ]; then
    echo "ChelekBook.sol's $2 ($have) is not the $1 ($want)" >&2
    exit 1
  fi
done
# the company and the book read one succession book
if [ "$(grep -oE 'SUCCESSION = 0x[0-9a-fA-F]{40}' src/Chelek.sol)" != "$(grep -oE 'SUCCESSION = 0x[0-9a-fA-F]{40}' src/ChelekBook.sol)" ]; then
  echo "Chelek.sol and ChelekBook.sol name different succession books" >&2
  exit 1
fi
exp=$(echo "$out" | awk '{printf "| `%s` | `%s` |\n", $1, $2}')
blk=$(awk '/^\| key \| value \|$/{h=1; next} h==1{ if ($0=="|---|---|") {h=2; next} else exit } h==2 && !/^\|/{exit} h==2{print}' CODEHASH.md)
if [ "$(echo "$exp" | wc -l | tr -d ' ')" != 18 ] || [ "$blk" != "$exp" ]; then
  echo "CODEHASH.md's table is not the eighteen rows printed, row for row" >&2
  exit 1
fi
echo "CODEHASH.md agrees"
