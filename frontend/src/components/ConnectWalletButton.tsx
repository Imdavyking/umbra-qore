import { useState } from "react";
import { CHAIN, EVM_CHAIN_ID, NETWORK, NETWORK_NAME } from "../qore/config";
import { toast } from "react-toastify";
import { shortenAddress } from "../qore/format";
import { useWallet } from "../qore/wallet";

export default function ConnectWalletButton() {
  const {
    address,
    connect,
    disconnect,
    connecting,
    wallets,
    chainOk,
    ensureChain,
  } = useWallet();
  const [open, setOpen] = useState(false);
  const [manual, setManual] = useState(false);

  const run = async (w?: (typeof wallets)[number]) => {
    setOpen(false);
    try {
      await connect(w);
    } catch (e: any) {
      toast.error(e?.message ?? "Could not connect.");
    }
  };

  if (address) {
    return (
      <div className="flex items-center gap-2">
        {!chainOk && (
          <div className="relative">
            <button
              onClick={() =>
                ensureChain().catch((e) => {
                  toast.error(e?.message);
                  setManual(true);
                })
              }
              className="cursor-pointer px-3 py-2 text-xs font-semibold rounded-lg bg-amber-500 text-black"
            >
              Switch to QoreChain
            </button>
            <button
              onClick={() => setManual((v) => !v)}
              className="ml-2 cursor-pointer text-xs underline text-amber-400"
            >
              Add manually
            </button>
            {manual && (
              <div className="absolute right-0 mt-2 w-80 rounded-lg border border-neutral-700 bg-neutral-900 p-3 z-50 text-xs text-white space-y-2">
                <div className="font-semibold">
                  Add QoreChain {NETWORK_NAME} in your wallet (Settings →
                  Networks → Add network)
                </div>
                {(
                  [
                    ["Network name", CHAIN.name],
                    ["RPC URL", NETWORK.endpoints.evmRpc],
                    ["Chain ID", String(EVM_CHAIN_ID)],
                    ["Currency symbol", CHAIN.nativeCurrency.symbol],
                    ["Explorer", NETWORK.explorerUrl ?? ""],
                  ] as const
                ).map(([k, v]) => (
                  <div
                    key={k}
                    className="flex items-center justify-between gap-2"
                  >
                    <div className="min-w-0">
                      <div className="text-neutral-400">{k}</div>
                      <div className="truncate font-mono">{v}</div>
                    </div>
                    <button
                      onClick={() =>
                        navigator.clipboard
                          .writeText(v)
                          .then(() => toast.success(`${k} copied`))
                      }
                      className="cursor-pointer shrink-0 rounded bg-neutral-800 px-2 py-1 hover:bg-neutral-700"
                    >
                      Copy
                    </button>
                  </div>
                ))}
                <div className="text-neutral-400">
                  This page updates automatically once the wallet is on chain{" "}
                  {EVM_CHAIN_ID}.
                </div>
              </div>
            )}
          </div>
        )}
        <button
          onClick={disconnect}
          className="cursor-pointer px-6 py-2 bg-red-600 hover:bg-red-700 text-white font-semibold rounded-lg transition-all duration-300"
        >
          Disconnect ({shortenAddress(address)})
        </button>
      </div>
    );
  }

  return (
    <div className="relative">
      <button
        disabled={connecting}
        onClick={() =>
          wallets.length > 1 ? setOpen((v) => !v) : run(wallets[0])
        }
        className="cursor-pointer px-6 py-2 bg-blue-600 hover:bg-blue-700 text-white font-semibold rounded-lg transition-all duration-300 disabled:opacity-50"
      >
        {connecting ? "Connecting…" : "Connect Wallet"}
      </button>
      {open && (
        <div className="absolute right-0 mt-2 w-56 rounded-lg border border-neutral-700 bg-neutral-900 p-1 z-50">
          {wallets.map((w) => (
            <button
              key={w.info.uuid}
              onClick={() => run(w)}
              className="flex w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm text-white hover:bg-neutral-800 cursor-pointer"
            >
              {w.info.icon && (
                <img src={w.info.icon} alt="" width={18} height={18} />
              )}
              {w.info.name}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
