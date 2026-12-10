"use client";

import { useState } from "react";
import {
  useAccount,
  useConnect,
  useDisconnect,
  useReadContract,
  useWriteContract,
  useWaitForTransactionReceipt,
} from "wagmi";
import { formatUnits, parseUnits } from "viem";
import {
  CAPVAULT_ADDRESS,
  CAPVAULT_ABI,
  TESTNET_USDC_ADDRESS,
  ERC20_ABI,
} from "@/lib/capvault";

const EXPLORER_BASE_URL = "https://" + "sepolia.basescan.org";

export default function CapVaultDashboard() {
  const { address, isConnected } = useAccount();
  const { connect, connectors } = useConnect();
  const { disconnect } = useDisconnect();

  const [buyInput, setBuyInput] = useState("");
  const [redeemInput, setRedeemInput] = useState("");

  const { data: currentPrice, refetch: refetchPrice } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "getCurrentPrice",
  });

  const { data: totalTreasury, refetch: refetchTreasury } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "totalTreasuryUsdc",
  });

  const { data: liquidBuffer } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "getLiquidBuffer",
  });

  const { data: totalSupply, refetch: refetchSupply } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "totalSupply",
  });

  const { data: currentEpoch } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "currentEpoch",
  });

  const { data: userCapvBalance, refetch: refetchUserCapv } = useReadContract({
    address: CAPVAULT_ADDRESS,
    abi: CAPVAULT_ABI,
    functionName: "balanceOf",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const { data: userUsdcBalance, refetch: refetchUserUsdc } = useReadContract({
    address: TESTNET_USDC_ADDRESS,
    abi: ERC20_ABI,
    functionName: "balanceOf",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const { data: usdcAllowance, refetch: refetchAllowance } = useReadContract({
    address: TESTNET_USDC_ADDRESS,
    abi: ERC20_ABI,
    functionName: "allowance",
    args: address ? [address, CAPVAULT_ADDRESS] : undefined,
    query: { enabled: !!address },
  });

  const { writeContract, data: txHash, isPending } = useWriteContract();
  const { isLoading: isConfirming, isSuccess } = useWaitForTransactionReceipt({
    hash: txHash,
  });

  const refreshAll = () => {
    refetchPrice();
    refetchTreasury();
    refetchSupply();
    refetchUserCapv();
    refetchUserUsdc();
    refetchAllowance();
  };

  const parsedBuyUsdc = buyInput ? parseUnits(buyInput, 6) : 0n;
  const needsApproval =
    parsedBuyUsdc > 0n && (usdcAllowance ?? 0n) < parsedBuyUsdc;

  const handleApprove = () => {
    if (!parsedBuyUsdc) return;
    writeContract({
      address: TESTNET_USDC_ADDRESS,
      abi: ERC20_ABI,
      functionName: "approve",
      args: [CAPVAULT_ADDRESS, parsedBuyUsdc],
    });
  };

  const handleBuy = () => {
    if (!parsedBuyUsdc) return;
    writeContract({
      address: CAPVAULT_ADDRESS,
      abi: CAPVAULT_ABI,
      functionName: "buy",
      args: [parsedBuyUsdc],
    });
  };

  const handleRedeem = () => {
    if (!redeemInput) return;
    const parsedCapv = parseUnits(redeemInput, 18);
    writeContract({
      address: CAPVAULT_ADDRESS,
      abi: CAPVAULT_ABI,
      functionName: "redeem",
      args: [parsedCapv],
    });
  };

  const handleClaimDividend = () => {
    writeContract({
      address: CAPVAULT_ADDRESS,
      abi: CAPVAULT_ABI,
      functionName: "claimUsdcDividend",
    });
  };

  const formattedPrice = currentPrice
    ? Number(formatUnits(currentPrice, 6)).toFixed(4)
    : "0.1000";
  const formattedTreasury = totalTreasury
    ? Number(formatUnits(totalTreasury, 6)).toLocaleString("en-US", {
        minimumFractionDigits: 2,
      })
    : "0.00";
  const formattedBuffer = liquidBuffer
    ? Number(formatUnits(liquidBuffer, 6)).toFixed(2)
    : "0.00";
  const formattedSupply = totalSupply
    ? Number(formatUnits(totalSupply, 18)).toLocaleString("en-US", {
        maximumFractionDigits: 2,
      })
    : "1,000";
  const formattedUserCapv = userCapvBalance
    ? Number(formatUnits(userCapvBalance, 18)).toLocaleString("en-US", {
        maximumFractionDigits: 4,
      })
    : "0";
  const formattedUserUsdc = userUsdcBalance
    ? Number(formatUnits(userUsdcBalance, 6)).toLocaleString("en-US", {
        minimumFractionDigits: 2,
      })
    : "0.00";

  return (
    <main className="min-h-screen bg-slate-950 text-slate-100 px-4 py-8">
      <div className="max-w-5xl mx-auto space-y-8">
        <header className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 border-b border-slate-800 pb-6">
          <div>
            <div className="flex items-center gap-3">
              <h1 className="text-3xl font-bold tracking-tight text-white">
                CapVault <span className="text-blue-400">(CAPV)</span>
              </h1>
              <span className="text-xs font-medium px-2.5 py-1 rounded-full bg-blue-500/10 text-blue-400 border border-blue-500/20">
                Base Sepolia Live
              </span>
            </div>
            <p className="text-slate-400 text-sm mt-1">
              Hard-Capped 1,000,000 Supply • 100% Aave V3 USDC Treasury • A-Vista Redemption
            </p>
          </div>

          <div className="flex items-center gap-3">
            <button
              onClick={refreshAll}
              className="px-3 py-2 text-xs font-medium rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-300 transition"
            >
              Refresh
            </button>
            {isConnected ? (
              <div className="flex items-center gap-2 bg-slate-900 border border-slate-800 px-4 py-2 rounded-xl">
                <span className="w-2 h-2 rounded-full bg-emerald-400" />
                <span className="text-sm font-mono text-slate-200">
                  {address?.slice(0, 6)}...{address?.slice(-4)}
                </span>
                <button
                  onClick={() => disconnect()}
                  className="ml-2 text-xs text-rose-400 hover:text-rose-300"
                >
                  Disconnect
                </button>
              </div>
            ) : (
              <button
                onClick={() => connect({ connector: connectors[0] })}
                className="px-5 py-2.5 rounded-xl bg-blue-600 hover:bg-blue-500 font-semibold text-sm text-white shadow-lg shadow-blue-600/20 transition"
              >
                Connect Wallet
              </button>
            )}
          </div>
        </header>

        <section className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Current Floor Price
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              ${formattedPrice}{" "}
              <span className="text-sm font-normal text-slate-400">USDC</span>
            </p>
            <p className="text-xs text-emerald-400 mt-1">
              Guaranteed on-chain floor
            </p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Total Treasury (Aave V3)
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              ${formattedTreasury}{" "}
              <span className="text-sm font-normal text-slate-400">USDC</span>
            </p>
            <p className="text-xs text-slate-400 mt-1">
              Liquid Buffer: ${formattedBuffer}
            </p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Circulating Supply
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              {formattedSupply}{" "}
              <span className="text-sm font-normal text-slate-400">/ 1M</span>
            </p>
            <p className="text-xs text-blue-400 mt-1">
              {Number(totalSupply ?? 0n) >= 1_000_000 * 1e18
                ? "Phase 2: Pure USDC Dividends"
                : "Phase 1: Compounding Growth"}
            </p>
          </div>

          <div className="bg-slate-900/80 border border-slate-800 rounded-2xl p-5">
            <p className="text-xs uppercase tracking-wider text-slate-400">
              Current Epoch
            </p>
            <p className="text-2xl font-bold text-white mt-2">
              Epoch #{currentEpoch?.toString() ?? "0"}
            </p>
            <p className="text-xs text-slate-400 mt-1">30-day stochastic cycle</p>
          </div>
        </section>

        {isConnected && (
          <section className="bg-slate-900/60 border border-slate-800 rounded-2xl p-5 flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4">
            <div>
              <h2 className="text-sm font-semibold text-slate-300">
                Your Wallet Balances
              </h2>
              <div className="flex flex-wrap gap-6 mt-2">
                <div>
                  <span className="text-xs text-slate-400 block">
                    CAPV Balance
                  </span>
                  <span className="text-xl font-bold text-white">
                    {formattedUserCapv} CAPV
                  </span>
                </div>
                <div>
                  <span className="text-xs text-slate-400 block">
                    Testnet USDC Balance
                  </span>
                  <span className="text-xl font-bold text-emerald-400">
                                      {formattedUserUsdc} USDC
                  </span>
                </div>
              </div>
            </div>
            <button
              onClick={handleClaimDividend}
              disabled={isPending || isConfirming}
              className="px-4 py-2.5 rounded-xl bg-emerald-600/20 hover:bg-emerald-600/30 border border-emerald-500/30 text-emerald-300 text-sm font-medium transition disabled:opacity-50"
            >
              Claim USDC Dividend
            </button>
          </section>
        )}

        <section className="grid grid-cols-1 md:grid-cols-2 gap-6">
          <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 space-y-4">
            <div>
              <h3 className="text-lg font-semibold text-white">Buy CAPV</h3>
              <p className="text-xs text-slate-400 mt-1">
                Deposit USDC into the vault. 100% is supplied automatically to Aave V3.
              </p>
            </div>
            <div>
              <label className="text-xs text-slate-400 block mb-1.5">
                Amount (USDC)
              </label>
              <input
                type="number"
                placeholder="e.g. 100"
                value={buyInput}
                onChange={(e) => setBuyInput(e.target.value)}
                className="w-full bg-slate-950 border border-slate-800 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-blue-500"
              />
            </div>

            {!isConnected ? (
              <button
                onClick={() => connect({ connector: connectors[0] })}
                className="w-full py-3 rounded-xl bg-slate-800 text-slate-300 font-medium text-sm"
              >
                Connect Wallet to Buy
              </button>
            ) : needsApproval ? (
              <button
                onClick={handleApprove}
                disabled={isPending || isConfirming}
                className="w-full py-3 rounded-xl bg-amber-600 hover:bg-amber-500 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {isPending || isConfirming ? "Approving USDC..." : "1. Approve USDC"}
              </button>
            ) : (
              <button
                onClick={handleBuy}
                disabled={!buyInput || isPending || isConfirming}
                className="w-full py-3 rounded-xl bg-blue-600 hover:bg-blue-500 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {isPending || isConfirming ? "Confirming..." : "Buy CAPV"}
              </button>
            )}
          </div>

          <div className="bg-slate-900 border border-slate-800 rounded-2xl p-6 space-y-4">
            <div>
              <h3 className="text-lg font-semibold text-white">
                Redeem CAPV (A-Vista)
              </h3>
              <p className="text-xs text-slate-400 mt-1">
                Burn CAPV at any time to withdraw proportional USDC (1% fee stays in vault).
              </p>
            </div>
            <div>
              <label className="text-xs text-slate-400 block mb-1.5">
                Amount (CAPV)
              </label>
              <input
                type="number"
                placeholder="e.g. 500"
                value={redeemInput}
                onChange={(e) => setRedeemInput(e.target.value)}
                className="w-full bg-slate-950 border border-slate-800 rounded-xl px-4 py-3 text-white focus:outline-none focus:border-blue-500"
              />
            </div>

            {!isConnected ? (
              <button
                onClick={() => connect({ connector: connectors[0] })}
                className="w-full py-3 rounded-xl bg-slate-800 text-slate-300 font-medium text-sm"
              >
                Connect Wallet to Redeem
              </button>
            ) : (
              <button
                onClick={handleRedeem}
                disabled={!redeemInput || isPending || isConfirming}
                className="w-full py-3 rounded-xl bg-slate-800 hover:bg-slate-700 border border-slate-700 text-white font-semibold text-sm transition disabled:opacity-50"
              >
                {isPending || isConfirming ? "Redeeming..." : "Redeem for USDC"}
              </button>
            )}
          </div>
        </section>

        {txHash && (
          <div className="bg-slate-900 border border-blue-500/30 rounded-xl p-4 text-xs flex items-center justify-between">
            <span className="text-slate-300">
              {isConfirming
                ? "Transaction pending on Base Sepolia..."
                : isSuccess
                ? "Transaction confirmed!"
                : "Transaction submitted"}
            </span>
            <a
              href={`${EXPLORER_BASE_URL}/tx/${txHash}`}
              target="_blank"
              rel="noreferrer"
              className="text-blue-400 underline font-mono"
            >
              View on BaseScan
            </a>
          </div>
        )}

        <footer className="border-t border-slate-800 pt-6 text-center text-xs text-slate-500">
          Verified Contract:{" "}
          <a
            href={`${EXPLORER_BASE_URL}/address/${CAPVAULT_ADDRESS}`}
            target="_blank"
            rel="noreferrer"
            className="text-slate-400 hover:text-white font-mono underline"
          >
            {CAPVAULT_ADDRESS}
          </a>
        </footer>
      </div>
    </main>
  );
}
