import React from "react";
import ReactDOM from "react-dom/client";
import "@fontsource-variable/ibm-plex-sans/wdth.css";
import "@fontsource-variable/jetbrains-mono/wght.css";
import "maplibre-gl/dist/maplibre-gl.css";
import "./lib/theme";
import "./styles.css";
import { App } from "./App";

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
