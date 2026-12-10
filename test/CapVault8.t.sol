// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {MockUSDC, MockAavePool} from "./CapVault.t.sol";
import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "./CapVault.t.sol";

// Lažni strani token za testiranje rescueERC20 zaštite
contract RandomToken is ERC20 {
    constructor() ERC20("Random", "RND") {
        _mint(msg.sender, 1_000_000 * 1e18);
    }
}

contract CapVaultUnstoppableResilienceTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public alice = address(0xA11CE);
    address public randomBystander = address(0x777);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(alice, 200_000 * 1e6);
        vm.prank(alice);
        usdc.approve(address(vault), type(uint256).max);
    }

    /**
     * @notice TEST 1: Zastita grejs perioda vlasnika (30 do 37 dana)
     * Javni fallback NE SME da se aktivira pre isteka punih 37 dana (30d epoha + 7d grejs period).
     */
    function testFallbackBlockedDuringOwnerGracePeriod() public {
        vm.prank(alice);
        vault.buy(10_000 * 1e6);

        // Proslo je 35 dana (epoha je istekla, ali vlasnik ima jos 2 dana grejs perioda)
        vm.warp(block.timestamp + 35 days);

        vm.prank(randomBystander);
        vm.expectRevert("Grejs period vlasnika jos traje");
        vault.fallbackRollEpoch();
    }

    /**
     * @notice TEST 2: "OWNER KEY LOST" SCENARIO (100% autonomni nastavak rada)
     * Simulira situaciju gde je vlasnik zauvek izgubio privatni kljuc (ili se odrekao vlasnistva).
     * Bilo koji korisnik na mrezi preuzima odrzavanje epoha i dividendi kroz narednih 6 meseci!
     */
    function testOwnerKeyLostProtocolContinuesAutonomously() public {
        // Punimo ugovor do 1.000.000 CAPV (Faza 2 - isplata u USDC)
        vm.prank(alice);
        vault.buy(99_900 * 1e6);

        // Vlasnik se odrice kljuca (renounceOwnership -> owner postaje address(0), niko vise ne moze da zove commitEpochSeed)
        vault.renounceOwnership();
        assertEq(vault.owner(), address(0));

        // Kroz narednih 6 meseci trezor zaradjuje prinos, a obicni korisnici pokrecu epohe preko fallbackRollEpoch()
        for (uint256 m = 1; m <= 6; m++) {
            usdc.mint(address(vault), 5_000 * 1e6);

            // Cekamo 37 dana (30d epoha + 7d grejs period) i menjamo broj bloka
            vm.warp(block.timestamp + 37 days);
            vm.roll(block.number + m * 10);

            vm.prank(randomBystander);
            vault.fallbackRollEpoch();
        }

        assertEq(vault.currentEpoch(), 6);
    }

    /**
     * @notice TEST 3: Zastita glavnog USDC trezora od rescueERC20 funkcije
     * Vlasnik moze da spase slucajno poslate strane tokene, ali NIKADA ne moze da povuce USDC korisnika.
     */
    function testRescueBlocksMainUsdcTreasury() public {
        vm.prank(alice);
        vault.buy(10_000 * 1e6);

        // 1. Pokusaj vlasnika da preko rescueERC20 izvuce USDC iz trezora -> MORA DA PADNE!
        vm.expectRevert("Zabranjeno povlacenje glavnog USDC trezora");
        vault.rescueERC20(address(usdc), 1_000 * 1e6);

        // 2. Neko slucajno posalje strani ERC-20 token na adresu ugovora -> vlasnik ga bezbedno spasava
        RandomToken randomToken = new RandomToken();
        randomToken.transfer(address(vault), 500 * 1e18);

        uint256 ownerBalBefore = randomToken.balanceOf(address(this));
        vault.rescueERC20(address(randomToken), 500 * 1e18);
        assertEq(randomToken.balanceOf(address(this)) - ownerBalBefore, 500 * 1e18);
    }
}
