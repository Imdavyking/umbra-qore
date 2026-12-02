import { StrictMode } from "react";
import { createRoot, type Container } from "react-dom/client";
import "./index.css";
import App from "./App.js";
import { WalletProvider } from "./qore/wallet";
import { PqcProvider } from "./qore/pqc";

createRoot(document.getElementById("root") as Container).render(
  <StrictMode>
    <WalletProvider>
      <PqcProvider>
        <App />
      </PqcProvider>
    </WalletProvider>
  </StrictMode>,
);
