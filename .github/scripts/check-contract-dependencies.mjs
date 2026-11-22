import { readFileSync } from "node:fs";

const lock = JSON.parse(readFileSync(new URL("../../contracts/package-lock.json", import.meta.url), "utf8"));
if (!lock.packages || !lock.packages[""]) {
  throw new Error("Expected an npm lockfile with a packages map for contracts.");
}

for (const [path, entry] of Object.entries(lock.packages)) {
  const name = entry.name ?? path.split("node_modules/").at(-1);
  const isHardhat = name === "hardhat" || name.startsWith("@nomicfoundation/hardhat-");
  const major = Number.parseInt(entry.version, 10);
  const isLegacyZod = name === "zod" && !(major >= 4);
  if (isHardhat || isLegacyZod) {
    throw new Error(`Unsupported contract dependency ${name}@${entry.version} at ${path}.`);
  }
}
