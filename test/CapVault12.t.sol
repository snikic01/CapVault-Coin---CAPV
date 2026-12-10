// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import {Test} from "forge-std/Test.sol";
import {CapVault} from "../src/CapVault.sol";
import {MockUSDC} from "./CapVault.t.sol";

contract CapVaultOwnerGovernanceTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public founder = address(this);
    address public multiSigDao = address(0xDA0);
    address public user = address(0xA11CE);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(user, 100_000 * 1e6);
        vm.prank(user);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice TEST 1: Sabotaza / Griefing zastita (Osnivac zakljuca seed i odbije da ga otkrije)
     * Dokazuje da cak i ako osnivac pozove commitEpochSeed() i namerno nikad ne pozove rollEpoch(),
     * korisnici mogu posle 37 dana preko fallbackRollEpoch() da pregaze njegov seed i nastave rad.
     */
    function testFounderCannotFreezeEpochsByWithholdingSeed() public {
        vm.prank(user);
        vault.buy(10_000 * 1e6);
        usdc.mint(address(vault), 2_000 * 1e6);

        // Osnivac zakljucava tajni seed, ali namerno nestaje i odbija da ga otkrije
        vault.commitEpochSeed(keccak256(abi.encodePacked(uint256(999))));

        // Korisnik ceka istek 30d epohe + 7d grejs perioda i poziva fallbackRollEpoch()
        vm.warp(vm.getBlockTimestamp() + 37 days + 1);
        vm.roll(vm.getBlockNumber() + 5);

        vm.prank(user);
        vault.fallbackRollEpoch();

        // Zaglavljeni seed je obrisan, a epoha 1 je uspesno zavrsena!
        assertEq(vault.committedSeedHash(), bytes32(0));
        assertEq(vault.currentEpoch(), 1);
    }

    /**
     * @notice TEST 2: Prenos vlasnistva na Multi-Sig / DAO trezor (transferOwnership)
     * Dokazuje da stari osnivac gubi sva administrativna prava cim prebaci vlasnistvo.
     */
    function testOwnershipTransferToMultiSigRevokesFounderPrivileges() public {
        // Osnivac prebacuje vlasnistvo na Multi-Sig DAO adresu
        vault.transferOwnership(multiSigDao);
        assertEq(vault.owner(), multiSigDao);

        // Stari osnivac vise NE MOZE da zakljucava seed-ove
        bytes32 hash = keccak256(abi.encodePacked(uint256(123)));
        vm.expectRevert();
        vault.commitEpochSeed(hash);

        // Novi vlasnik (Multi-Sig DAO) normalno upravlja epohama
        vm.prank(multiSigDao);
        vault.commitEpochSeed(hash);
        assertEq(vault.committedSeedHash(), hash);
    }

    /**
     * @notice TEST 3: Zabrana povlascene kupovine za osnivaca
     * Dokazuje da ako osnivac zeli jos tokena osim pocetnih 1.000 CAPV, mora da plati
     * identicnu trzisnu cenu kao i svaki drugi gradjanin.
     */
    function testFounderHasNoPrivilegedMintingOrPriceDiscount() public {
        // Prvi korisnik kupuje i ugovor zaradjuje prinos -> cena skace iznad 0.10 USDC
        vm.prank(user);
        vault.buy(10_000 * 1e6);
        usdc.mint(address(vault), 5_000 * 1e6);

        uint256 currentMarketPrice = vault.getCurrentPrice();
        assertGt(currentMarketPrice, 100_000);

        // Osnivac zeli da dokupi tokene -> placa tacno currentMarketPrice, bez ikakvog popusta
        uint256 founderBuyUsdc = 1_000 * 1e6;
        usdc.mint(founder, founderBuyUsdc);
        usdc.approve(address(vault), founderBuyUsdc);

        uint256 founderBalBefore = vault.balanceOf(founder);
        vault.buy(founderBuyUsdc);
        uint256 founderMinted = vault.balanceOf(founder) - founderBalBefore;

        uint256 expectedTokensAtMarketPrice = (founderBuyUsdc * 1e18) / currentMarketPrice;
        assertEq(founderMinted, expectedTokensAtMarketPrice);
    }

    /**
     * @notice TEST 4: Zabrana zakljucavanja praznog hesa (bytes32(0))
     */
    function testFounderCannotCommitZeroHash() public {
        vm.expectRevert("Hes ne moze biti prazan");
        vault.commitEpochSeed(bytes32(0));
    }
}
