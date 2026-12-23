// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script, console} from "forge-std/Script.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// The standard's identity, computed from the compiled creation code alone:
/// the four logic addresses the public deployer yields under the salts
/// keccak256("chelek/1"), keccak256("chelek/1/wallet"),
/// keccak256("chelek/1/ledger") and keccak256("chelek/1/book"), the four
/// proxy runtime codes that embed them, and those codes' keccak256, which is
/// what a reader compares against the code at a company's, a wallet's, a
/// ledger's and a book's address; and the two contracts that stand without
/// a proxy, the calculator under keccak256("chelek/1/clock") and the copies
/// book under keccak256("chelek/1/copies"), each with its address and the
/// keccak256 of its own runtime code. Prints the lines CODEHASH.md carries;
/// `identity.sh` compares them.
contract Identity is Script {
    address internal constant DEPLOYER = 0x4e59b44847b379578588920cA78FbF26c0B4956C;

    function _proxyRuntime(address impl) internal pure returns (bytes memory) {
        return abi.encodePacked(hex"363d3d373d3d3d363d73", impl, hex"5af43d82803e903d91602b57fd5bf3");
    }

    function _at(bytes32 salt, bytes32 initHash) internal pure returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", DEPLOYER, salt, initHash)))));
    }

    function run() external view {
        bytes32 walletInit = keccak256(type(ChelekWallet).creationCode);
        address walletLogic = _at(keccak256("chelek/1/wallet"), walletInit);
        bytes32 logicInit = keccak256(type(Chelek).creationCode);
        address logic = _at(keccak256("chelek/1"), logicInit);
        console.log("logicInitcodeHash %s", vm.toString(logicInit));
        console.log("logic %s", vm.toString(logic));
        console.log("proxyCodeHash %s", vm.toString(keccak256(_proxyRuntime(logic))));
        console.log("walletInitcodeHash %s", vm.toString(walletInit));
        console.log("walletLogic %s", vm.toString(walletLogic));
        console.log("walletCodeHash %s", vm.toString(keccak256(_proxyRuntime(walletLogic))));
        bytes32 ledgerInit = keccak256(type(ChelekLedger).creationCode);
        address ledgerLogic = _at(keccak256("chelek/1/ledger"), ledgerInit);
        console.log("ledgerInitcodeHash %s", vm.toString(ledgerInit));
        console.log("ledgerLogic %s", vm.toString(ledgerLogic));
        console.log("ledgerCodeHash %s", vm.toString(keccak256(_proxyRuntime(ledgerLogic))));
        bytes32 bookInit = keccak256(type(ChelekBook).creationCode);
        address bookLogic = _at(keccak256("chelek/1/book"), bookInit);
        console.log("bookInitcodeHash %s", vm.toString(bookInit));
        console.log("bookLogic %s", vm.toString(bookLogic));
        console.log("bookCodeHash %s", vm.toString(keccak256(_proxyRuntime(bookLogic))));
        bytes32 clockInit = keccak256(type(ChelekClock).creationCode);
        console.log("clockInitcodeHash %s", vm.toString(clockInit));
        console.log("clock %s", vm.toString(_at(keccak256("chelek/1/clock"), clockInit)));
        console.log("clockCodeHash %s", vm.toString(keccak256(vm.getDeployedCode("ChelekClock.sol:ChelekClock"))));
        bytes32 copiesInit = keccak256(type(ChelekCopies).creationCode);
        console.log("copiesInitcodeHash %s", vm.toString(copiesInit));
        console.log("copies %s", vm.toString(_at(keccak256("chelek/1/copies"), copiesInit)));
        console.log("copiesCodeHash %s", vm.toString(keccak256(vm.getDeployedCode("ChelekCopies.sol:ChelekCopies"))));
    }
}
