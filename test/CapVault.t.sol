// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/CapVault.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// Lažni USDC sa 6 decimala
contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// Lažni Aave V3 Pool koji prima USDC i izdaje aUSDC (koji raste sa kamatom)
contract MockAavePool is IAaveV3Pool {
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    constructor(address _usdc, address _aUsdc) {
        usdc = MockUSDC(_usdc);
        aUsdc = MockUSDC(_aUsdc);
    }

    function supply(address, uint256 amount, address onBehalfOf, uint16) external override {
        usdc.transferFrom(msg.sender, address(this), amount);
        aUsdc.mint(onBehalfOf, amount);
    }

    function withdraw(address, uint256 amount, address to) external override returns (uint256) {
        // U pravom Aave-u aToken se spaljuje, ovde simuliramo povlacenje USDC-a iz Aave pool-a
        // Ako pool nema dovoljno od uplata (npr. zbog mintovane kamate u testu), domintujemo pokrice kamate
        uint256 poolBal = usdc.balanceOf(address(this));
        if (poolBal < amount) {
            usdc.mint(address(this), amount - poolBal);
        }
        usdc.transfer(to, amount);
        return amount;
    }
}

contract CapVaultTest is Test {
    CapVault public vault;
    MockUSDC public usdc;
    MockUSDC public aUsdc;
    MockAavePool public aavePool;

    address public creator = address(this);
    address public alice = address(0x1);
    address public bob = address(0x2);

    function setUp() public {
        usdc = new MockUSDC();
        aUsdc = new MockUSDC();
        aavePool = new MockAavePool(address(usdc), address(aUsdc));
        vault = new CapVault(address(usdc), address(aavePool), address(aUsdc));

        usdc.mint(alice, 200_000 * 1e6);
        usdc.mint(bob, 200_000 * 1e6);

        vm.prank(alice);
        usdc.approve(address(vault), type(uint256).max);

        vm.prank(bob);
        usdc.approve(address(vault), type(uint256).max);
    }

    function testInitialSetup() public view {
        assertEq(vault.balanceOf(creator), 1_000 * 1e18);
        assertEq(vault.totalSupply(), 1_000 * 1e18);
        assertEq(vault.getCurrentPrice(), 100_000); // 0.10 USDC
        assertEq(vault.totalTreasuryUsdc(), 0);
        assertEq(vault.getLiquidBuffer(), 0);
    }

    function testBuyAndRedeemFloor() public {
        // Alice kupuje CAPV za 1.000 USDC po ceni 0.10 USDC -> dobija 10.000 CAPV
        vm.prank(alice);
        vault.buy(1_000 * 1e6);

        assertEq(vault.balanceOf(alice), 10_000 * 1e18);
        assertEq(vault.principalVault(), 1_000 * 1e6);

        // Alice odmah radi redeem svih 10.000 CAPV -> dobija nazad USDC umanjen za 1% provizije
        uint256 usdcBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        vault.redeem(10_000 * 1e18);
        uint256 usdcAfter = usdc.balanceOf(alice);

        assertGt(usdcAfter, usdcBefore);
        assertEq(vault.balanceOf(alice), 0);
    }

    function testLiquidityThermostatBlocksYieldWhenBufferLow() public {
        vm.prank(alice);
        vault.buy(10_000 * 1e6);

        // Zakljucavamo seed i pomeramo vreme za 30 dana, ali trezor nema viska profita (buffer = 0)
        uint256 seed = 42;
        vault.commitEpochSeed(keccak256(abi.encodePacked(seed)));
        vm.warp(block.timestamp + 30 days);

        vault.rollEpoch(seed);

        // Termostat mora da blokira isplatu jer je likvidna rezerva u crvenoj zoni
        assertFalse(vault.isEpochYieldActive());
    }

    function testPhase2TransitionToPureUsdcDividends() public {
        // Punimo trezor do maksimalnog limita od 1.000.000 CAPV
        // Vec postoji 1.000 CAPV kreatora, ostalo je 999.000 CAPV * 0.10 USDC = 99.900 USDC
        vm.prank(alice);
        vault.buy(99_900 * 1e6);

        assertEq(vault.totalSupply(), vault.MAX_SUPPLY());

        // Pokusaj nove kupovine iznad 1M mora da padne
        vm.prank(bob);
        vm.expectRevert("Dostignut maksimalan broj tokena (1M)");
        vault.buy(100 * 1e6);

        // Simuliramo da je trezor u pozadini zaradio 10.000 USDC kamate
        usdc.mint(address(vault), 10_000 * 1e6);

        // Pronalazimo seed koji daje dobitnu epohu (roll < 50) za epohu 1
        uint256 winningSeed = 0;
        for (uint256 i = 1; i < 100; i++) {
            if (uint256(keccak256(abi.encodePacked(i, uint256(1)))) % 100 < 50) {
                winningSeed = i;
                break;
            }
        }

        vault.commitEpochSeed(keccak256(abi.encodePacked(winningSeed)));
        vm.warp(block.timestamp + 30 days);
        vault.rollEpoch(winningSeed);

        assertTrue(vault.isEpochYieldActive());

        // Alice preuzima cistu USDC dividendu u Fazi 2
        uint256 aliceUsdcBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        vault.claimUsdcDividend();
        uint256 aliceUsdcAfter = usdc.balanceOf(alice);

        // Alice drzi 99.9% tokena, pa dobija 99.9% od 5.000 USDC podeljene kamate (~4.995 USDC)
        assertApproxEqAbs(aliceUsdcAfter - aliceUsdcBefore, 4_995 * 1e6, 1e6);
    }
}
