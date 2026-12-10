// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title CapVault (CAPV)
 * @notice Open-source DeFi trezor sa fiksnim limitom ponude (1.000.000 CAPV),
 *         garantovanim otkupom (redeem), commit-reveal stohastikom i termostatom likvidnosti.
 */
contract CapVault is ERC20, ReentrancyGuard, Ownable {
    using SafeERC20 for IERC20;
    using Math for uint256;

    IERC20 public immutable usdc;

    // Konstante protokola
    uint256 public constant MAX_SUPPLY = 1_000_000 * 1e18;      // 1.000.000 CAPV (18 decimala)
    uint256 public constant CREATOR_ALLOCATION = 1_000 * 1e18;  // 1.000 CAPV za kreatora ideje
    uint256 public constant INITIAL_PRICE = 100_000;            // 0.10 USDC (USDC ima 6 decimala)
    uint256 public constant EPOCH_DURATION = 30 days;           // Trajanje jedne epohe (1 mesec)
    uint256 public constant REDEMPTION_FEE_BPS = 100;           // 1% izlazna provizija (ostaje u trezoru)
    uint256 public constant BPS_DENOMINATOR = 10_000;

    // Praćenje trezora i epohe
    uint256 public principalVault;      // Osnovna glavnica koju su uplatili korisnici (u USDC)
    uint256 public currentEpoch;        // Brojač meseci (epoha)
    uint256 public lastEpochTimestamp;  // Vreme poslednjeg izvlačenja epohe
    bool public isEpochYieldActive;     // Da li je kamata uključena u tekućoj epohi
    bytes32 public committedSeedHash;   // Commit-Reveal hes za nepredvidivu nasumicnost

    // Mehanizam za raspodelu USDC dividende (Faza 2: nakon dostizanja MAX_SUPPLY)
    uint256 public accUsdcPerShare;     // Akumulirani USDC po jednom CAPV tokenu (skalirano sa 1e18)
    mapping(address => uint256) public userRewardDebt;
    mapping(address => uint256) public pendingUsdcRewards;

    // Događaji (Events)
    event TokensPurchased(address indexed buyer, uint256 usdcSpent, uint256 capvMinted);
    event TokensRedeemed(address indexed seller, uint256 capvBurned, uint256 usdcReturned);
    event SeedCommitted(uint256 indexed nextEpoch, bytes32 seedHash);
    event EpochRolled(uint256 indexed epoch, bool yieldActive, uint256 yieldDistributed);
    event UsdcDividendClaimed(address indexed user, uint256 amount);

    constructor(address _usdcAddress) ERC20("CapVault", "CAPV") Ownable(msg.sender) {
        require(_usdcAddress != address(0), "Neispravna USDC adresa");
        usdc = IERC20(_usdcAddress);
        lastEpochTimestamp = block.timestamp;

        // Osnivacka alokacija od 1.000 CAPV kreatoru
        _mint(msg.sender, CREATOR_ALLOCATION);
    }

    // =========================================================================
    // 1. PREGLED CENE I STANJA LIKVIDNE REZERVE
    // =========================================================================

    function totalTreasuryUsdc() public view returns (uint256) {
        return usdc.balanceOf(address(this));
    }

    function getCurrentPrice() public view returns (uint256) {
        uint256 supply = totalSupply();
        uint256 treasury = totalTreasuryUsdc();
        if (supply == 0 || treasury == 0) {
            return INITIAL_PRICE;
        }
        uint256 calculatedPrice = treasury.mulDiv(1e18, supply);
        return calculatedPrice > INITIAL_PRICE ? calculatedPrice : INITIAL_PRICE;
    }

    function getLiquidBuffer() public view returns (uint256) {
        uint256 treasury = totalTreasuryUsdc();
        if (treasury <= principalVault) return 0;
        return treasury - principalVault;
    }

    // =========================================================================
    // 2. KUPOVINA (MINT) I GARANTOVANI OTKUP (REDEEM)
    // =========================================================================

    function buy(uint256 usdcAmount) external nonReentrant {
        require(usdcAmount > 0, "Iznos mora biti veci od 0");
        uint256 price = getCurrentPrice();
        uint256 capvToMint = usdcAmount.mulDiv(1e18, price);

        require(capvToMint > 0, "Premali iznos za kupovinu");
        require(totalSupply() + capvToMint <= MAX_SUPPLY, "Dostignut maksimalan broj tokena (1M)");

        usdc.safeTransferFrom(msg.sender, address(this), usdcAmount);
        principalVault += usdcAmount;

        // _update automatski knjizi prethodne nagrade i azurira novi rewardDebt
        _mint(msg.sender, capvToMint);

        emit TokensPurchased(msg.sender, usdcAmount, capvToMint);
    }

    function redeem(uint256 capvAmount) external nonReentrant {
        require(capvAmount > 0, "Iznos mora biti veci od 0");
        require(balanceOf(msg.sender) >= capvAmount, "Nedovoljno CAPV tokena");

        uint256 supply = totalSupply();
        uint256 treasury = totalTreasuryUsdc();

        // Puna 512-bitna preciznost bez gubitka pri deljenju
        uint256 grossUsdc = capvAmount.mulDiv(treasury, supply);
        uint256 fee = grossUsdc.mulDiv(REDEMPTION_FEE_BPS, BPS_DENOMINATOR);
        uint256 netUsdc = grossUsdc - fee;

        uint256 principalReduction = capvAmount.mulDiv(principalVault, supply);
        principalVault = principalVault > principalReduction ? principalVault - principalReduction : 0;

        // _update automatski knjizi prethodne nagrade i azurira novi rewardDebt
        _burn(msg.sender, capvAmount);
        usdc.safeTransfer(msg.sender, netUsdc);

        emit TokensRedeemed(msg.sender, capvAmount, netUsdc);
    }

    // =========================================================================
    // 3. COMMIT-REVEAL STOHASTIČKA EPOHA I TERMOSTAT LIKVIDNE REZERVE
    // =========================================================================

    /**
     * @notice Zakljucava hes tajnog broja unapred (Commit faza) radi sprecavanja manipulacije
     */
    function commitEpochSeed(bytes32 _seedHash) external onlyOwner {
        require(_seedHash != bytes32(0), "Hes ne moze biti prazan");
        committedSeedHash = _seedHash;
        emit SeedCommitted(currentEpoch + 1, _seedHash);
    }

    /**
     * @notice Otkriva tajni broj (Reveal faza), proverava likvidnu rezervu i odlucuje o kamati
     */
    function rollEpoch(uint256 revealedSeed) external {
        // 30-dnevni ciklus je tolerantan na minornu varijaciju vremena bloka od par sekundi
        // forge-lint: disable-next-line(block-timestamp)
        require(block.timestamp >= lastEpochTimestamp + EPOCH_DURATION, "Tekuca epoha jos traje");
        require(committedSeedHash != bytes32(0), "Seed nije unapred zakljucan");
        require(keccak256(abi.encodePacked(revealedSeed)) == committedSeedHash, "Neispravan seed");

        committedSeedHash = bytes32(0);
        currentEpoch++;
        lastEpochTimestamp = block.timestamp;

        // Nepredvidiva nasumicnost izvedena iz unapred zakljucanog seed-a i epohe
        uint256 roll = uint256(keccak256(abi.encodePacked(revealedSeed, currentEpoch))) % 100;
        bool rngPassed = roll < 50;

        // Termostat likvidnosti: proverava da li ima viska USDC-a iznad glavnice (bar 2% rezerve)
        uint256 buffer = getLiquidBuffer();
        uint256 minRequiredBuffer = principalVault.mulDiv(200, BPS_DENOMINATOR);

        if (!rngPassed || buffer <= minRequiredBuffer) {
            isEpochYieldActive = false;
            emit EpochRolled(currentEpoch, false, 0);
            return;
        }

        isEpochYieldActive = true;
        uint256 yieldToDistribute = buffer / 2;

        if (totalSupply() < MAX_SUPPLY) {
            // FAZA 1: Kamata povecava glavnicu/vrednost po tokenu
            principalVault += yieldToDistribute;
            emit EpochRolled(currentEpoch, true, yieldToDistribute);
        } else {
            // FAZA 2: Dostignut limit od 1.000.000 CAPV -> Cista USDC dividenda!
            accUsdcPerShare += yieldToDistribute.mulDiv(1e18, totalSupply());
            emit EpochRolled(currentEpoch, true, yieldToDistribute);
        }
    }

    // =========================================================================
    // 4. PREUZIMANJE USDC DIVIDENDE (FAZA 2)
    // =========================================================================

    function _updateRewards(address user) internal {
        uint256 balance = balanceOf(user);
        uint256 currentAccumulated = balance.mulDiv(accUsdcPerShare, 1e18);
        if (currentAccumulated > userRewardDebt[user]) {
            pendingUsdcRewards[user] += currentAccumulated - userRewardDebt[user];
        }
        userRewardDebt[user] = currentAccumulated;
    }

    function claimUsdcDividend() external nonReentrant {
        _updateRewards(msg.sender);
        uint256 reward = pendingUsdcRewards[msg.sender];
        require(reward > 0, "Nema dostupne USDC dividende za preuzimanje");

        pendingUsdcRewards[msg.sender] = 0;
        usdc.safeTransfer(msg.sender, reward);

        emit UsdcDividendClaimed(msg.sender, reward);
    }

    // Bezbednosni hook: knjizi stare nagrade pre promene balansa i zakljucava novi rewardDebt posle promene
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0)) _updateRewards(from);
        if (to != address(0)) _updateRewards(to);

        super._update(from, to, value);

        if (from != address(0)) {
            userRewardDebt[from] = balanceOf(from).mulDiv(accUsdcPerShare, 1e18);
        }
        if (to != address(0)) {
            userRewardDebt[to] = balanceOf(to).mulDiv(accUsdcPerShare, 1e18);
        }
    }
}
