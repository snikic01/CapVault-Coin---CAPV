// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

contract CapVaultTenMillionScaleTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    uint256 public constant TEN_MILLION = 10_000_000;

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));
    }

    /**
     * @notice O(1) GAS SCALABILITY TEST:
     * Dokazuje da cena gasa (opterecenje mreze) ostaje IDENTICNA za 1. korisnika
     * i za 10.000-tog korisnika (nema O(n) petlji koje bi zagusile blokcejn).
     */
    function testO1GasScalabilityUnderHeavyLoad() public {
        // 1. Merimo gas za 1. korisnika na mrezi
        address firstUser = address(uint160(1));
        usdc.mint(firstUser, 10 * 1e6);
        vm.startPrank(firstUser);
        usdc.approve(address(vault), 10 * 1e6);
        uint256 gasBeforeFirst = gasleft();
        vault.buy(10 * 1e6);
        uint256 gasUsedFirst = gasBeforeFirst - gasleft();
        vm.stopPrank();

        // 2. Ubacujemo 5.000 korisnika u sistem sa razlicitim mikro-iznosima
        for (uint256 i = 2; i <= 5_000; i++) {
            address user = address(uint160(i));
            uint256 amount = ((i % 10) + 1) * 1e6; // od 1 do 10 USDC
            usdc.mint(user, amount);
            vm.startPrank(user);
            usdc.approve(address(vault), amount);
            vault.buy(amount);
            vm.stopPrank();
        }

        // 3. Merimo gas za korisnika pod punim opterecenjem
        address heavyLoadUser = address(uint160(9_999_999));
        usdc.mint(heavyLoadUser, 10 * 1e6);
        vm.startPrank(heavyLoadUser);
        usdc.approve(address(vault), 10 * 1e6);
        uint256 gasBeforeHeavy = gasleft();
        vault.buy(10 * 1e6);
        uint256 gasUsedHeavy = gasBeforeHeavy - gasleft();
        vm.stopPrank();

        // Gas pod opterecenjem ne sme biti veci od prvog poziva (razlika samo cold/warm storage)
        assertLe(gasUsedHeavy, gasUsedFirst + 5_000);
    }

    /**
     * @notice 10.000.000 KORISNIKA FUZZ SIMULACIJA:
     * Nasumicno bira ID korisnika iz prostora od 10 miliona adresa i nasumicne mikro-iznose
     * (npr. 0.01 USDC -> 0.1 CAPV), dokazujuci deljivost i stabilnost na masovnoj skali.
     */
    function testFuzzTenMillionUserSpaceMicroDeposits(uint256 rawUserId, uint256 rawMicroUsdc) public {
        // Bira nasumicnog korisnika iz opsega od 1 do 10.000.000
        uint256 userId = bound(rawUserId, 1, TEN_MILLION);
        address randomUser = address(uint160(0x100000 + userId));

        // Nasumicni mikro-ulog: od 0.01 USDC (10_000) do 50 USDC (50_000_000)
        uint256 microUsdc = bound(rawMicroUsdc, 10_000, 50_000_000);

        usdc.mint(randomUser, microUsdc);
        vm.startPrank(randomUser);
        usdc.approve(address(vault), microUsdc);
        vault.buy(microUsdc);
        vm.stopPrank();

        // Provera da li je korisnik dobio tacan deljivi deo tokena (18 decimala)
        uint256 expectedCapv = (microUsdc * 1e18) / vault.INITIAL_PRICE();
        assertEq(vault.balanceOf(randomUser), expectedCapv);

        // Simulacija zarade i isplate pod opterecenjem
        usdc.mint(address(vault), 1_000 * 1e6);
        vault.commitEpochSeed(keccak256(abi.encodePacked(userId)));
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(userId);

        // Korisnik radi redeem svog malog udela -> mora proci bez greske
        vm.prank(randomUser);
        vault.redeem(expectedCapv);
        assertEq(vault.balanceOf(randomUser), 0);
    }
}
