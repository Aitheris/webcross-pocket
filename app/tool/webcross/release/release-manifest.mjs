import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { isDeepStrictEqual } from "node:util";

if (typeof import.meta.main !== "boolean") {
  throw new Error("请使用 Node.js 24.2 或更高版本运行归档和发布脚本");
}

export function archiveDirectory(out, region, version) {
  if (!["cn", "global"].includes(region) || !/^(0|[1-9]\d{0,8})(\.(0|[1-9]\d{0,8})){2}$/.test(version)) {
    throw new Error("请指定 cn 或 global 和三段式正式版本号");
  }
  return path.join(out, "releases", region, "android", version);
}

function buildTool(name) {
  const sdk =
    process.env.ANDROID_HOME ||
    process.env.ANDROID_SDK_ROOT ||
    path.join(os.homedir(), "Library/Android/sdk");
  const root = path.join(sdk, "build-tools");
  if (!fs.existsSync(root)) return name;
  const version = fs
    .readdirSync(root)
    .filter((v) => /^\d+\.\d+\.\d+$/.test(v))
    .sort((a, b) => a.localeCompare(b, "en", { numeric: true }))
    .at(-1);
  return version ? path.join(root, version, name) : name;
}

export async function digest(file) {
  const hash = createHash("sha256");
  for await (const chunk of fs.createReadStream(file)) hash.update(chunk);
  return hash.digest("hex");
}

export async function inspectApk(file, region, version, pin) {
  const run = (tool, ...args) =>
    execFileSync(buildTool(tool), [...args, file], { encoding: "utf8", maxBuffer: 8 * 1024 * 1024 });
  const info = run("aapt", "dump", "badging");
  const match = info.match(/^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'/m);
  if (
    !match ||
    match[1] !== "cn.webcrossai.mobile" ||
    match[3] !== version ||
    !Number(match[2]) ||
    !/^native-code: 'arm64-v8a'\s*$/m.test(info)
  )
    throw new Error("安装包标识、版本或架构不符");
  const signature = run("apksigner", "verify", "--print-certs");
  const certificate = signature.match(
    /^(?:Signer #1 |V[0-9.]* Signer: )certificate SHA-256 digest: ([a-f0-9]{64})$/m,
  )?.[1];
  if (!certificate || signature.includes("CN=Android Debug") || (pin && certificate !== pin)) {
    throw new Error("请核对正式发行签名证书");
  }
  return {
    schema: 1,
    product: "webcross-pocket",
    region,
    platform: "android",
    version,
    versionCode: Number(match[2]),
    packageName: match[1],
    abi: "arm64",
    apk: {
      name: "webcross-pocket-" + version + "-" + region + ".apk",
      size: fs.statSync(file).size,
      sha256: await digest(file),
    },
  };
}

export async function readArchive(out, region, version, pin) {
  const dir = archiveDirectory(out, region, version);
  if (!/^[a-f0-9]{64}$/.test(pin ?? "")) throw new Error("请配置 POCKET_ANDROID_SIGNING_CERT_SHA256");
  const file = path.join(dir, "webcross-pocket-" + version + "-" + region + ".apk");
  const manifest = JSON.parse(fs.readFileSync(path.join(dir, "manifest.json"), "utf8"));
  const actual = await inspectApk(file, region, version, pin);
  if (!isDeepStrictEqual(actual, manifest)) throw new Error("安装包与构建归档不一致");
  return { file, manifest };
}

if (import.meta.main) {
  const [out, region, version, file, code] = process.argv.slice(2);
  const dir = archiveDirectory(out, region, version);
  const manifest = await inspectApk(file, region, version);
  if (String(manifest.versionCode) !== code) throw new Error("安装包构建号与本次生成的构建号不符");
  fs.mkdirSync(dir, { recursive: true });
  const dest = path.join(dir, manifest.apk.name);
  fs.renameSync(file, dest);
  fs.writeFileSync(path.join(dir, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n");
  console.log("安卓产物：" + dest);
}
