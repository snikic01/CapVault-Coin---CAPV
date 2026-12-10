// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {CapVault} from "../src/CapVault.sol";
import {MockUSDC, MockAavePool} from "./CapVault.t.sol";

contract CapVaultAaveV3AdapterTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public investor = address(0xA11CE);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(investor, 100_000 * 1e6);
        vm.prank(investor);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice TEST 1: 100% Kapitalna efikasnost
     * Dokazuje da nijedan USDC ne lezi besposlen na ugovoru - sve odmah ide u Aave V3.
     */
    function testBuyAutoSuppliesToAaveZeroIdleUsdc() public {
        vm.prank(investor);
        vault.buy(25_000 * 1e6);

        // Na samom CapVault ugovoru stoji 0 obicnog USDC-a, a svih 25.000 je u Aave aUSDC!
        assertEq(usdc.balanceOf(address(vault)), 0);
        assertEq(aUsdc.balanceOf(address(vault)), 25_000 * 1e6);
        assertEq(vault.totalTreasuryUsdc(), 25_000 * 1e6);
    }

    /**
     * @notice TEST 2: Zastita Aave aUSDC trezora od vlasnika
     * Dokazuje da rescueERC20 strogo zabranjuje diranje aUSDC priznanica.
     */
    function testRescueBlocksAaveAusdcReceiptTokens() public {
        vm.prank(investor);
        vault.buy(10_000 * 1e6);

        vm.expectRevert("Zabranjeno povlacenje Aave aUSDC trezora");
        vault.rescueERC20(address(aUsdc), 1_000 * 1e6);
    }

    /**
     * @notice TEST 3: Automatski prinos iz Aave-a podize cenu i otkljucava kamatu bez uplate osnivaca
     */
    function testAutonomousAaveYieldGrowsVaultWithoutFounderFunds() public {
        vm.prank(investor);
        vault.buy(10_000 * 1e6);

        // Aave V3 generise 500 USDC kamate direktno u aUSDC balansu ugovora (5% prinosa)
        aUsdc.mint(address(vault), 500 * 1e6);

        // Pronalazimo dobitni seed za epohu 1
        uint256 winSeed = 0;
        for (uint256 s = 1; s < 100; s++) {
            if (uint256(keccak256(abi.encodePacked(s, uint256(1)))) % 100 < 50) {
                winSeed = s;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winSeed)));
        vm.warp(vm.getBlockTimestamp() + 30 days);
        vault.rollEpoch(winSeed);

        assertTrue(vault.isEpochYieldActive());
        assertGt(vault.getCurrentPrice(), 100_000);
    }
}
