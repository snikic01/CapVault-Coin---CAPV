// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "forge-std/StdInvariant.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

/**
 * @title CapVaultChaosHandler
 * @notice Haoticni simulator trzista koji izvrsava hiljade nasumicnih sekvenci:
 *         kupovina do 1M limita, redeem usred Faze 2, transferi, zarada trezora,
 *         redovne epohe, javni fallback i preuzimanje dividendi.
 */
contract CapVaultChaosHandler is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address[] public actors;
    uint256 public seedNonce = 1;

    constructor(CapVault _vault, MockUSDC _usdc) {
        vault = _vault;
        usdc = _usdc;

        // 15 razlicitih ucesnika (kreator + 14 trgovaca/investitora)
        actors.push(vault.owner());
        for (uint256 i = 1; i <= 14; i++) {
            address actor = address(uint160(0x2000 + i));
            actors.push(actor);
            usdc.mint(actor, 500_000 * 1e6);
            vm.prank(actor);
            usdc.approve(address(vault), type(uint256).max);
        }
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    // 1. Nasumicna kupovina (ukljucujuci i guranje do samog 1M limita)
    function buy(uint256 actorSeed, uint256 rawUsdc) external {
        address user = _actor(actorSeed);
        uint256 supply = vault.totalSupply();
        if (supply >= vault.MAX_SUPPLY()) return;

        uint256 amount = bound(rawUsdc, 1 * 1e6, 30_000 * 1e6);
        uint256 price = vault.getCurrentPrice();
        uint256 mintable = (amount * 1e18) / price;

        if (mintable == 0 || supply + mintable > vault.MAX_SUPPLY()) return;

        usdc.mint(user, amount);
        vm.prank(user);
        vault.buy(amount);
    }

    // 2. Nasumican otkup (Redeem) u bilo kojoj fazi rada
    function redeem(uint256 actorSeed, uint256 fractionSeed) external {
        address user = _actor(actorSeed);
        uint256 bal = vault.balanceOf(user);
        if (bal == 0) return;

        uint256 amount = bound(fractionSeed, 1, bal);
        vm.prank(user);
        vault.redeem(amount);
    }

    // 3. Nasumican transfer tokena izmedju ucesnika
    function transfer(uint256 fromSeed, uint256 toSeed, uint256 fractionSeed) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        if (from == to) return;

        uint256 bal = vault.balanceOf(from);
        if (bal == 0) return;

        uint256 amount = bound(fractionSeed, 1, bal);
        vm.prank(from);
        vault.transfer(to, amount);
    }

    // 4. Priliv prinosa u trezor + redovna Commit-Reveal epoha
    function yieldAndCommitRevealEpoch(uint256 rawYield) external {
        uint256 profit = bound(rawYield, 0, 5_000 * 1e6);
        if (profit > 0) {
            usdc.mint(address(vault), profit);
        }

        uint256 secret = seedNonce++;
        vm.prank(vault.owner());
        vault.commitEpochSeed(keccak256(abi.encodePacked(secret)));

        vm.warp(vm.getBlockTimestamp() + 30 days + 1);
        vault.rollEpoch(secret);
    }

    // 5. Priliv prinosa + javni Fallback (simulira kasnjenje vlasnika > 37 dana)
    function yieldAndFallbackEpoch(uint256 rawYield) external {
        uint256 profit = bound(rawYield, 0, 5_000 * 1e6);
        if (profit > 0) {
            usdc.mint(address(vault), profit);
        }

        vm.warp(vm.getBlockTimestamp() + 37 days + 1);
        vm.roll(vm.getBlockNumber() + 5);
        vault.fallbackRollEpoch();
    }

    // 6. Nasumicno preuzimanje USDC dividendi
    function claimDividend(uint256 actorSeed) external {
        address user = _actor(actorSeed);
        vm.prank(user);
        try vault.claimUsdcDividend() {} catch {}
    }

    function actorsCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 idx) external view returns (address) {
        return actors[idx];
    }
}

/**
 * @title CapVaultStatefulInvariantTest
 * @notice Izvrsava 12.800+ nasumicnih operacija i proverava 4 nepovrediva zakona sistema.
 */
contract CapVaultStatefulInvariantTest is StdInvariant, Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;
    CapVaultChaosHandler public handler;

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));
        handler = new CapVaultChaosHandler(vault, usdc);

        targetContract(address(handler));
    }

    /// @notice ZAKON 1: Trezor uvek pokriva i glavnicu i sve nepreuzete dividende
    function invariant_TotalTreasuryCoversAllObligations() public view {
        assertGe(vault.totalTreasuryUsdc(), vault.principalVault() + vault.totalUnclaimedDividends());
    }

    /// @notice ZAKON 2: Ukupna ponuda nikada ne moze da predje 1.000.000 CAPV
    function invariant_HardCapNeverExceeded() public view {
        assertLe(vault.totalSupply(), vault.MAX_SUPPLY());
    }

    /// @notice ZAKON 3: Zbir stanja svih ucesnika je uvek jednak totalSupply()
    function invariant_TotalSupplyMatchesSumOfBalances() public view {
        uint256 total = 0;
        uint256 count = handler.actorsCount();
        for (uint256 i = 0; i < count; i++) {
            total += vault.balanceOf(handler.actorAt(i));
        }
        assertEq(total, vault.totalSupply());
    }

    /// @notice ZAKON 4: Knjigovodstvena cena nikada ne pada ispod pocetnih 0.10 USDC
    function invariant_PriceNeverDropsBelowInitial() public view {
        assertGe(vault.getCurrentPrice(), vault.INITIAL_PRICE());
    }
}
